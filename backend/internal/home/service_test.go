package home

import (
	"context"
	"errors"
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/google/uuid"
)

const (
	learnedCircle = "learned"
	staffedCircle = "staffed"
	otherCircle   = "other"
)

var testNow = time.Date(2027, 1, 7, 21, 30, 0, 0, time.UTC)

// fakeSources answers from its fields and counts the reads. The read named by
// fails returns an error.
type fakeSources struct {
	memberships   []rbac.ActiveMembership
	joinRequests  map[string]int
	window        scheduling.CalendarWindow
	live          []sessions.ActiveSession
	assignments   []progress.MyAssignment
	readiness     progress.Readiness
	student       progress.StudentHome
	staff         progress.StaffHome
	reviews       []attendance.ExcuseRequest
	excuse        attendance.ExcuseRequest
	recitation    progress.Recitation
	notices       []notifications.Notice
	conversations []chat.UnreadConversation

	fails           string
	refusals        int
	missing         error
	parts           []progress.AssignmentPart
	sessionCircleID string
	leftOut         []notifications.EventType
}

var errSource = errors.New("source is down")

func (f *fakeSources) check(read string) error {
	if f.fails == read {
		return errSource
	}
	return nil
}

func (f *fakeSources) ListActiveMemberships(context.Context, string) ([]rbac.ActiveMembership, error) {
	return f.memberships, f.check("memberships")
}
func (f *fakeSources) CountStaffJoinRequests(context.Context, string) (map[string]int, error) {
	return f.joinRequests, f.check("join requests")
}
func (f *fakeSources) ListPendingUserInvitations(context.Context, string) ([]rbac.CircleInvitation, error) {
	return make([]rbac.CircleInvitation, 2), f.check("invitations")
}
func (f *fakeSources) ListMyPendingJoinRequests(context.Context, string) ([]rbac.JoinRequest, error) {
	return make([]rbac.JoinRequest, 1), f.check("own join requests")
}
func (f *fakeSources) Upcoming(context.Context, string, time.Time, int) (scheduling.CalendarWindow, error) {
	return f.window, f.check("calendar")
}
func (f *fakeSources) ListActive(context.Context, []string) ([]sessions.ActiveSession, error) {
	return f.live, f.check("live sessions")
}
func (f *fakeSources) ListMine(context.Context, string) (progress.MyAssignmentList, error) {
	return progress.MyAssignmentList{Data: f.assignments}, f.check("assignments")
}
func (f *fakeSources) Readiness(context.Context, string, string) (progress.Readiness, error) {
	if f.refusals > 0 {
		f.refusals--
		return progress.Readiness{}, progress.ErrForbidden
	}
	return f.readiness, f.check("readiness")
}
func (f *fakeSources) ResolveStaffCircles(context.Context, string) (progress.StaffScope, error) {
	return progress.StaffScope{}, f.check("staff access")
}
func (f *fakeSources) StudentHome(_ context.Context, _ string, parts []progress.AssignmentPart) (progress.StudentHome, error) {
	f.parts = parts
	return f.student, f.check("student records")
}
func (f *fakeSources) StaffHome(_ context.Context, _ progress.StaffScope, _ *time.Location, sessionCircleID string) (progress.StaffHome, error) {
	f.sessionCircleID = sessionCircleID
	return f.staff, f.check("staff records")
}
func (f *fakeSources) Recitation(context.Context, progress.Scope, string) (progress.Recitation, error) {
	return f.recitation, errors.Join(f.missing, f.check("recitation"))
}
func (f *fakeSources) ListPendingReviews(context.Context, string, []string) ([]attendance.ExcuseRequest, error) {
	return f.reviews, f.check("excuses")
}
func (f *fakeSources) Get(context.Context, string, string) (attendance.ExcuseRequest, error) {
	return f.excuse, f.check("excuse")
}
func (f *fakeSources) ListUnread(_ context.Context, _ string, leftOut []notifications.EventType, _ int) ([]notifications.Notice, error) {
	f.leftOut = leftOut
	return f.notices, f.check("notices")
}
func (f *fakeSources) ListUnreadConversations(context.Context, string, int) ([]chat.UnreadConversation, error) {
	return f.conversations, f.check("conversations")
}

func (f *fakeSources) service() *Service {
	service := NewService(Sources{
		Memberships: f, Calendar: f, LiveSessions: f, Assignments: f, StaffAccess: f,
		Records: f, Excuses: f, Notices: f, Conversations: f,
	})
	service.now = func() time.Time { return testNow }
	return service
}

func (f *fakeSources) home(t *testing.T) Home {
	t.Helper()
	home, err := f.service().Get(context.Background(), "user")
	if err != nil {
		t.Fatal(err)
	}
	return home
}

// bothSides is a student of one circle and a teacher of another.
func bothSides() *fakeSources {
	return &fakeSources{
		memberships: []rbac.ActiveMembership{
			{CircleID: learnedCircle, CircleName: "Learned", Role: rbac.RoleStudent},
			{CircleID: staffedCircle, CircleName: "Staffed", Role: rbac.RoleTeacher},
		},
		window: scheduling.CalendarWindow{Zone: time.FixedZone("Cairo", 2*60*60)},
	}
}

func planned(circle string, startsIn time.Duration, state string) scheduling.CalendarItem {
	starts := testNow.Add(startsIn)
	return scheduling.CalendarItem{CircleID: circle, StartsAt: starts, EndsAt: starts.Add(time.Hour), State: state}
}

func TestHome_SidesFollowTheRoles(t *testing.T) {
	cases := []struct {
		name                     string
		roles                    []string
		learning, circles, start bool
	}{
		{"student", []string{rbac.RoleStudent}, true, false, false},
		{"teacher", []string{rbac.RoleTeacher}, false, true, false},
		{"supervisor", []string{rbac.RoleSupervisor}, false, true, false},
		{"both", []string{rbac.RoleStudent, rbac.RoleSupervisor}, true, true, false},
		{"no circle", nil, false, false, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			f := bothSides()
			f.memberships = nil
			for _, role := range tc.roles {
				f.memberships = append(f.memberships, rbac.ActiveMembership{CircleID: role, CircleName: role, Role: role})
			}
			home := f.home(t)
			if (home.Learning != nil) != tc.learning || (home.Circles != nil) != tc.circles || (home.Start != nil) != tc.start {
				t.Fatalf("home = %+v", home)
			}
			if home.News == nil || !home.GeneratedAt.Equal(testNow) {
				t.Errorf("news = %v, generated at %v, want an empty list and now", home.News, home.GeneratedAt)
			}
			leavesOut := slices.Contains(f.leftOut, notifications.EventCircleJoinRequested) && slices.Contains(f.leftOut, notifications.EventExcuseRequested)
			if leavesOut != tc.circles {
				t.Errorf("left out of the news: %v, want requests only while the circles side shows them", f.leftOut)
			}
			if tc.start && (home.Start.Invitations != 2 || home.Start.JoinRequests != 1) {
				t.Errorf("start = %+v, want 2 invitations and 1 request", home.Start)
			}
		})
	}
}

func TestHome_OneFailedSourceFailsAllOfIt(t *testing.T) {
	full := func() *fakeSources {
		f := bothSides()
		f.window.Items = []scheduling.CalendarItem{planned(staffedCircle, time.Hour, scheduling.CalendarStateScheduled)}
		f.notices = []notifications.Notice{
			{Type: notifications.EventGradePosted, SourceRef: notifications.SourceRef{Type: notifications.SourceRecitation}},
			{Type: notifications.EventExcuseDecided, SourceRef: notifications.SourceRef{Type: notifications.SourceExcuseRequest}},
		}
		return f
	}
	alone := func() *fakeSources { return &fakeSources{} }
	for read, sources := range map[string]func() *fakeSources{
		"memberships": full, "join requests": full, "calendar": full, "live sessions": full, "assignments": full,
		"readiness": full, "staff access": full, "student records": full, "staff records": full, "excuses": full,
		"recitation": full, "excuse": full, "notices": full, "conversations": full,
		"invitations": alone, "own join requests": alone,
	} {
		t.Run(read, func(t *testing.T) {
			f := sources()
			f.fails = read
			home, err := f.service().Get(context.Background(), "user")
			if !errors.Is(err, errSource) || !reflect.DeepEqual(home, Home{}) {
				t.Fatalf("home = %+v, %v, want nothing but the error", home, err)
			}
		})
	}
}

func TestHome_ReadsAgainOnceWhenARoleEndsMeanwhile(t *testing.T) {
	f := bothSides()
	f.window.Items = []scheduling.CalendarItem{planned(staffedCircle, time.Hour, scheduling.CalendarStateScheduled)}
	f.refusals = 1
	if home := f.home(t); home.Circles == nil {
		t.Fatalf("home = %+v, want the second try's answer", home)
	}
	f.refusals = 2
	if _, err := f.service().Get(context.Background(), "user"); !errors.Is(err, progress.ErrForbidden) {
		t.Fatalf("two refusals: %v, want %v", err, progress.ErrForbidden)
	}
}

func TestHome_SessionsAtTheSameTimeGoByCircleName(t *testing.T) {
	f := bothSides()
	f.memberships = append(f.memberships, rbac.ActiveMembership{CircleID: otherCircle, CircleName: "A first circle", Role: rbac.RoleTeacher})
	second, first := planned(staffedCircle, time.Hour, scheduling.CalendarStateScheduled), planned(otherCircle, time.Hour, scheduling.CalendarStateScheduled)
	second.CircleName, first.CircleName = "Staffed", "A first circle"
	f.window.Items = []scheduling.CalendarItem{second, first}
	if got := f.home(t).Circles.Session; got.CircleID != otherCircle {
		t.Errorf("planned = %+v, want the first name", got)
	}
	f.live = []sessions.ActiveSession{{ID: "s", CircleID: staffedCircle, StartedAt: testNow}, {ID: "o", CircleID: otherCircle, StartedAt: testNow}}
	if got := f.home(t).Circles.Session; got.CircleID != otherCircle {
		t.Errorf("live = %+v, want the first name", got)
	}
}

func TestHome_SessionPrefersLiveThenDueThenFirst(t *testing.T) {
	const scheduled, cancelled, completed = scheduling.CalendarStateScheduled, scheduling.CalendarStateCancelled, scheduling.CalendarStateCompleted
	upcoming, due := planned(learnedCircle, time.Hour, scheduled), planned(learnedCircle, 0, scheduled)
	cases := []struct {
		name  string
		items []scheduling.CalendarItem
		live  []sessions.ActiveSession
		want  SessionState
		at    time.Duration
	}{
		{"none", nil, nil, "", 0},
		{"first planned", []scheduling.CalendarItem{upcoming, planned(learnedCircle, 2*time.Hour, scheduled)}, nil, StateUpcoming, time.Hour},
		{"starts now", []scheduling.CalendarItem{due, upcoming}, nil, StateDue, 0},
		{"over but never started", []scheduling.CalendarItem{planned(learnedCircle, -time.Hour, scheduled), upcoming}, nil, StateUpcoming, time.Hour},
		{"cancelled and completed", []scheduling.CalendarItem{planned(learnedCircle, 0, completed), planned(learnedCircle, time.Minute, cancelled)}, nil, "", 0},
		{"another side's circle", []scheduling.CalendarItem{planned(staffedCircle, time.Minute, scheduled), planned(otherCircle, time.Minute, scheduled)}, nil, "", 0},
		{"live", []scheduling.CalendarItem{due}, []sessions.ActiveSession{
			{ID: "s", CircleID: staffedCircle, StartedAt: testNow.Add(-3 * time.Hour)},
			{ID: "l", CircleID: learnedCircle, StartedAt: testNow.Add(-time.Hour)},
		}, StateLive, -time.Hour},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			f := bothSides()
			f.window.Items, f.live = tc.items, tc.live
			got := f.home(t).Learning.Session
			if tc.want == "" {
				if got != nil {
					t.Fatalf("session = %+v, want none", got)
				}
				return
			}
			if got == nil || got.State != tc.want || !got.StartsAt.Equal(testNow.Add(tc.at)) || got.CircleName != "Learned" {
				t.Fatalf("session = %+v, want %s in %v", got, tc.want, tc.at)
			}
			if isLive := tc.want == StateLive; (got.SessionID != nil) != isLive || (got.EndsAt == nil) != isLive {
				t.Errorf("session = %+v, want an ID only when live and an end only when not", got)
			}
		})
	}
}

func TestHome_SessionShowsTheStudentsOwnExcuse(t *testing.T) {
	excused, other := planned(learnedCircle, time.Hour, scheduling.CalendarStateScheduled), planned(learnedCircle, 2*time.Hour, scheduling.CalendarStateScheduled)
	id := "live"
	excused.SessionID, excused.ExcuseRequest = &id, &scheduling.CalendarExcuse{Status: "pending"}
	other.ExcuseRequest = &scheduling.CalendarExcuse{Status: "rejected"}
	f := bothSides()
	f.window.Items = []scheduling.CalendarItem{excused, other}
	if got := f.home(t).Learning.Session.ExcuseStatus; got == nil || *got != "pending" {
		t.Fatalf("planned session's excuse = %v, want pending", got)
	}
	f.live = []sessions.ActiveSession{{ID: id, CircleID: learnedCircle, StartedAt: testNow}}
	if got := f.home(t).Learning.Session.ExcuseStatus; got == nil || *got != "pending" {
		t.Fatalf("live session's excuse = %v, want pending", got)
	}
	f.live[0].ID = "unplanned"
	if got := f.home(t).Learning.Session.ExcuseStatus; got != nil {
		t.Fatalf("unplanned session's excuse = %v, want none", *got)
	}
}

// Now is 23:30 in the person's zone.
func TestHome_SessionDaysAreThePersonsOwn(t *testing.T) {
	f := bothSides()
	f.window.Items = []scheduling.CalendarItem{
		planned(learnedCircle, -24*time.Hour, scheduling.CalendarStateCompleted),
		planned(learnedCircle, -5*time.Hour, scheduling.CalendarStateCompleted),
		planned(learnedCircle, 29*time.Minute, scheduling.CalendarStateScheduled),
		planned(learnedCircle, 30*time.Minute, scheduling.CalendarStateScheduled),
		planned(learnedCircle, 48*time.Hour, scheduling.CalendarStateCancelled),
		planned(learnedCircle, 6*24*time.Hour, scheduling.CalendarStateScheduled),
		planned(learnedCircle, 7*24*time.Hour, scheduling.CalendarStateScheduled),
	}
	f.live = []sessions.ActiveSession{{ID: "l", CircleID: staffedCircle, StartedAt: testNow.Add(-time.Hour)}}
	home := f.home(t)
	if want := []string{"2027-01-07", "2027-01-08", "2027-01-13"}; !slices.Equal(home.Learning.SessionDays, want) {
		t.Errorf("learning days = %v, want %v", home.Learning.SessionDays, want)
	}
	if want := []string{"2027-01-07"}; !slices.Equal(home.Circles.SessionDays, want) {
		t.Errorf("circle days = %v, want %v from the live session", home.Circles.SessionDays, want)
	}
}

func TestHome_AssignmentBelongsToTheNextSession(t *testing.T) {
	assigned := func(circle string, setAt time.Duration) progress.MyAssignment {
		return progress.MyAssignment{CircleID: circle, Parts: []progress.AssignmentPart{{SetAt: testNow.Add(setAt)}}}
	}
	f := bothSides()
	f.student.CompletesSurahID = 67
	f.assignments = []progress.MyAssignment{assigned(learnedCircle, -2*time.Hour), assigned(otherCircle, -time.Hour)}
	got := f.home(t).Learning.Assignment
	if got == nil || got.CircleID != otherCircle || got.CompletesSurahID == nil || *got.CompletesSurahID != 67 {
		t.Fatalf("without a session: %+v, want the one set last, completing Surah 67", got)
	}
	f.window.Items = []scheduling.CalendarItem{planned(learnedCircle, time.Hour, scheduling.CalendarStateScheduled)}
	if got := f.home(t).Learning.Assignment; got == nil || got.CircleID != learnedCircle || !reflect.DeepEqual(f.parts, got.Parts) {
		t.Fatalf("with a session: %+v and parts %+v, want its circle's", got, f.parts)
	}
	f.assignments = f.assignments[1:]
	if got := f.home(t).Learning.Assignment; got != nil {
		t.Fatalf("assignment = %+v, want none for this session", got)
	}
}

func TestHome_WaitingCountsByCircle(t *testing.T) {
	f := bothSides()
	f.memberships = append(f.memberships, rbac.ActiveMembership{CircleID: otherCircle, CircleName: "A first circle", Role: rbac.RoleSupervisor})
	f.joinRequests = map[string]int{staffedCircle: 2, otherCircle: 1, "left since": 9}
	f.reviews = []attendance.ExcuseRequest{{ID: "one", CircleID: otherCircle}, {ID: "two", CircleID: staffedCircle}, {ID: "three", CircleID: staffedCircle}}
	f.staff.Complete = []progress.CompleteSurah{{SurahID: 1, WaitsForDecision: true}, {SurahID: 2}}
	waiting := f.home(t).Circles.Waiting
	if want := []CircleCount{{CircleID: otherCircle, CircleName: "A first circle", Count: 1}, {CircleID: staffedCircle, CircleName: "Staffed", Count: 2}}; !reflect.DeepEqual(waiting.JoinRequests, want) {
		t.Errorf("join requests = %+v, want %+v", waiting.JoinRequests, want)
	}
	excuses := waiting.Excuses
	if len(excuses) != 2 || excuses[0].RequestID == nil || *excuses[0].RequestID != "one" || excuses[1].Count != 2 || excuses[1].RequestID != nil {
		t.Errorf("excuses = %+v, want one to open and a count of two", excuses)
	}
	if len(waiting.Assessments) != 1 || waiting.Assessments[0].SurahID != 1 {
		t.Errorf("assessments = %+v, want only the one that waits", waiting.Assessments)
	}
}

func TestHome_CirclesSideNamesEachStudentOnce(t *testing.T) {
	quiet := func(id, circle string, days int) progress.QuietStudent {
		return progress.QuietStudent{HomeStudent: progress.HomeStudent{ID: id}, CircleID: circle, Since: testNow.AddDate(0, 0, -days), HasRecited: true}
	}
	surah := func(student string, id int, isGoodNews bool) progress.CompleteSurah {
		return progress.CompleteSurah{HomeStudent: progress.HomeStudent{ID: student}, SurahID: id, IsGoodNews: isGoodNews}
	}
	f := bothSides()
	f.staff.Quiet = []progress.QuietStudent{quiet("a", staffedCircle, 40), quiet("a", otherCircle, 30), quiet("b", staffedCircle, 20), quiet("c", staffedCircle, 16), quiet("d", staffedCircle, 15)}
	f.staff.Complete = []progress.CompleteSurah{surah("old", 9, false), surah("a", 1, true), surah("a", 2, true), surah("b", 3, true), surah("c", 4, true), surah("d", 5, true)}
	circles := f.home(t).Circles
	needs := circles.NeedsYou
	if len(needs) != 3 || needs[0].Student.ID != "a" || needs[0].CircleID != staffedCircle || needs[0].DaysSince != 40 || needs[1].Student.ID != "b" || needs[2].Student.ID != "c" {
		t.Errorf("needs you = %+v, want a for 40 days, b and c", needs)
	}
	news := circles.GoodNews
	if news == nil || news.StudentCount != 4 || len(news.Students) != 3 || news.Students[0].SurahID != 1 || news.Students[1].Student.ID != "b" {
		t.Errorf("good news = %+v, want four students and the latest Surah of three", news)
	}
}

func TestHome_CirclesSideLeavesOutWhatHasNothingToSay(t *testing.T) {
	f := bothSides()
	f.window.Items = []scheduling.CalendarItem{planned(staffedCircle, time.Hour, scheduling.CalendarStateScheduled)}
	f.staff.LastSessions = progress.CircleSessions{CircleID: staffedCircle, Sessions: make([]progress.SessionTotals, 1)}
	circles := f.home(t).Circles
	if circles.Readiness != nil || circles.LastSessions != nil || circles.GoodNews != nil || circles.SurahToWatch != nil {
		t.Errorf("circles = %+v, want no readiness without students and no chart of one session", circles)
	}
	if circles.NeedsYou == nil || circles.Waiting.JoinRequests == nil || circles.Waiting.Excuses == nil || circles.Waiting.Assessments == nil {
		t.Errorf("circles = %+v, want empty lists and not null", circles)
	}
	if f.sessionCircleID != staffedCircle {
		t.Errorf("last sessions of %q, want the session's circle", f.sessionCircleID)
	}
	f.readiness = progress.Readiness{StudentCount: 1, WithoutAssignment: []progress.HomeStudent{}}
	f.staff.LastSessions.Sessions = make([]progress.SessionTotals, 2)
	if circles := f.home(t).Circles; circles.Readiness == nil || circles.LastSessions == nil {
		t.Errorf("circles = %+v, want readiness and two sessions", circles)
	}
}

func TestHome_NewsMergesNoticesAndConversations(t *testing.T) {
	ago := func(hours int) time.Time { return testNow.Add(-time.Duration(hours) * time.Hour) }
	learned, sender, name := learnedCircle, "writer", "Writer"
	status, starts := attendance.ExcuseApproved, ago(20)
	f := bothSides()
	f.conversations = []chat.UnreadConversation{
		{Type: notifications.EventGroupMessage, Count: 4, LatestAt: ago(1), CircleID: &learned},
		{Type: notifications.EventPrivateMessage, Count: 1, LatestAt: ago(5), SenderID: &sender, SenderName: &name},
	}
	f.notices = []notifications.Notice{
		{ID: uuid.New(), Type: notifications.EventGradePosted, SourceRef: notifications.SourceRef{Type: notifications.SourceRecitation}, CreatedAt: ago(3)},
		{ID: uuid.New(), Type: notifications.EventExcuseDecided, SourceRef: notifications.SourceRef{Type: notifications.SourceExcuseRequest}, CreatedAt: ago(4)},
	}
	f.recitation = progress.Recitation{CircleID: otherCircle, CircleName: "Left since", SurahID: 67, FromAyah: 1, ToAyah: 5}
	f.excuse = attendance.ExcuseRequest{CircleID: learnedCircle, Status: status, StartsAt: &starts}

	news := f.home(t).News
	if len(news) != 3 {
		t.Fatalf("news = %+v, want three lines", news)
	}
	group, grade, excuse := news[0], news[1], news[2]
	if group.Count != 4 || group.NotificationID != nil || group.CircleName == nil || *group.CircleName != "Learned" {
		t.Errorf("group = %+v, want four messages of the circle and no notice to mark", group)
	}
	if grade.NotificationID == nil || grade.Range == nil || grade.Range.SurahID != 67 || grade.CircleName != nil {
		t.Errorf("grade = %+v, want its range, and no name of a circle that the person left", grade)
	}
	if excuse.ExcuseStatus == nil || *excuse.ExcuseStatus != status || excuse.SessionStartsAt == nil || excuse.CircleName == nil {
		t.Errorf("excuse = %+v, want the decision, the session and the circle", excuse)
	}

	f.conversations = f.conversations[1:]
	f.notices, f.missing = f.notices[:1], progress.ErrNotFound
	news = f.home(t).News
	if len(news) != 2 || news[0].Range != nil || news[1].Person == nil || *news[1].Person != (Person{UserID: sender, DisplayName: name}) {
		t.Errorf("news = %+v, want a plain line for a record that is gone, and who wrote", news)
	}
}
