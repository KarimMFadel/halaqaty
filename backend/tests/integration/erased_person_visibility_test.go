//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"net/http"
	"slices"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

// departedWorld is an ended session whose every record names the student or a
// second teacher. Both then leave.
type departedWorld struct {
	*excuseAPI
	colleague, session string
}

const (
	departedStudent   = "Maryam"
	departedColleague = "Colleague"
)

func newDepartedWorld(t *testing.T) *departedWorld {
	t.Helper()
	ctx := context.Background()
	a := newExcuseAPI(t)
	w := &departedWorld{excuseAPI: a, colleague: a.User(departedColleague)}
	a.Join(a.circle, w.colleague, "teacher")
	a.Exec(`UPDATE circle_members SET joined_at = NOW() - INTERVAL '30 days'`)

	w.session = a.Session(a.circle, a.daysBefore(3))
	a.Exec(`UPDATE sessions SET created_by = $2::uuid WHERE id = $1::uuid`, w.session, w.colleague)
	for _, student := range []string{a.classmate, a.student} {
		a.Recite(testsupport.Recitation{SessionID: w.session, StudentID: student, Surah: 1, From: 1, To: 7, Grade: "good", CompletedAt: a.daysBefore(3)})
		a.Attend(w.session, student, "absent")
		a.CorrectAttendance(w.session, student, "present", a.daysBefore(2))
		a.Assess(a.circle, student, w.colleague, 1, "memorized", a.daysBefore(2))
		a.Exec(`INSERT INTO session_participant_presence (session_id, user_id, first_joined_at, last_joined_at, is_currently_present)
			VALUES ($1::uuid, $2::uuid, NOW(), NOW(), FALSE)`, w.session, student)
	}
	// The name question is asked only of a person who is on others' records.
	a.Assess(a.circle, a.classmate, a.student, 2, "deferred", a.daysBefore(2))
	a.Exec(`UPDATE attendance_corrections SET actor_id = $1::uuid`, w.colleague)
	a.Exec(`WITH request AS (
			INSERT INTO attendance_excuse_requests (circle_id, student_id, session_id, reason, status, version)
			VALUES ($1::uuid, $2::uuid, $3::uuid, 'Ill', 'approved', 2) RETURNING id)
		INSERT INTO attendance_excuse_decisions (request_id, decision, decided_by) SELECT id, 'approved', $4::uuid FROM request`,
		a.circle, a.student, w.session, w.colleague)

	teacher, student, circle := uuid.MustParse(a.teacher), uuid.MustParse(a.student), uuid.MustParse(a.circle)
	repo, members := chat.NewRepository(a.Pool), rbac.NewRepository(a.Pool)
	group, presence := chat.NewGroupService(repo, members, nil, nil), chat.NewPresenceService(repo, members)
	post, err := group.SendText(ctx, teacher, circle, "Read Al-Mulk", "post")
	if err != nil {
		t.Fatal(err)
	}
	if err := presence.MarkGroupMessagesRead(ctx, student, circle, post.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := group.Pin(ctx, uuid.MustParse(w.colleague), circle, post.ID); err != nil {
		t.Fatal(err)
	}
	direct, err := chat.NewDirectService(repo, nil).SendText(ctx, teacher, student, "Read Al-Mulk", "direct")
	if err != nil {
		t.Fatal(err)
	}
	if err := presence.MarkDirectMessagesRead(ctx, student, teacher, direct.ID); err != nil {
		t.Fatal(err)
	}
	return w
}

// depart closes both accounts, and erases them when asked.
func (w *departedWorld) depart(keepName, erase bool) {
	w.t.Helper()
	ctx := context.Background()
	accounts := auth.NewSessionRepository(w.Pool)
	accounts.SetChatErasure(chat.EraseMessagesAndUploads)
	accounts.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	for _, person := range []string{w.student, w.colleague} {
		if _, err := accounts.CloseAccount(ctx, person, auth.AccountClosure{Kind: auth.ClosureDeletion, KeepName: &keepName}); err != nil {
			w.t.Fatalf("close account: %v", err)
		}
		if !erase {
			continue
		}
		w.Exec(`UPDATE users SET erase_after = NOW() - INTERVAL '1 minute' WHERE id = $1::uuid`, person)
		if erased, err := accounts.EraseAccount(ctx, person); err != nil || !erased {
			w.t.Fatalf("erase account = %t, %v", erased, err)
		}
	}
}

// fieldValues collects a field's values at any depth.
func fieldValues(value any, field string) (values []any) {
	switch node := value.(type) {
	case map[string]any:
		for key, child := range node {
			if key == field {
				values = append(values, child)
			}
			values = append(values, fieldValues(child, field)...)
		}
	case []any:
		for _, child := range node {
			values = append(values, fieldValues(child, field)...)
		}
	}
	return values
}

// historyRead is one staff read, with the person fields it must show.
type historyRead struct {
	path   string
	fields map[string]string
}

func (w *departedWorld) historyReads() []historyRead {
	circle, session := "/circles/"+w.circle, "/sessions/"+w.session
	return []historyRead{
		{circle + "/sessions", map[string]string{"created_by": w.colleague}},
		{session + "/participants", map[string]string{"user_id": w.student, "display_name": departedStudent}},
		{session + "/queue", map[string]string{"student_id": w.student, "student_name": departedStudent}},
		{session + "/attendance", map[string]string{"user_id": w.student, "display_name": departedStudent, "actor_id": w.colleague}},
		{circle + "/excuse-requests", map[string]string{"student_id": w.student, "student_name": departedStudent, "decided_by_name": departedColleague}},
		{circle + "/progress/" + w.classmate + "/surahs/1", map[string]string{"teacher_name": departedColleague}},
		{circle + "/messages", map[string]string{"pinned_by": w.colleague, "reader_id": w.student}},
		{circle + "/messages/pinned", map[string]string{"pinned_by": w.colleague}},
		{circle + "/messages/search?q=Mulk", map[string]string{"pinned_by": w.colleague}},
		{"/dm/" + w.student, map[string]string{"dm_recipient_id": w.student}},
	}
}

// CQ30, FR-055, FR-056. A closed account keeps its identity until erasure.
func TestDepartedPerson_InHistory(t *testing.T) {
	for name, tc := range map[string]struct{ keepName, erase, hidden bool }{
		"closed, not erased":    {},
		"erased, name kept":     {keepName: true, erase: true},
		"erased without a name": {erase: true, hidden: true},
	} {
		t.Run(name, func(t *testing.T) {
			w := newDepartedWorld(t)
			w.depart(tc.keepName, tc.erase)
			for _, read := range w.historyReads() {
				rec := w.get(w.teacher, read.path)
				var body any
				if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || rec.Code != http.StatusOK {
					t.Errorf("GET %s = %d %s (%v)", read.path, rec.Code, rec.Body.String(), err)
					continue
				}
				for field, identity := range read.fields {
					want := any(identity)
					if tc.hidden {
						want = nil
					}
					if got := fieldValues(body, field); !slices.Contains(got, want) {
						t.Errorf("GET %s: %s = %v, want %v among them", read.path, field, got, want)
					}
				}
				if tc.hidden {
					w.expectNoIdentity(read.path, rec.Body.String())
				}
			}
		})
	}
}

func (w *departedWorld) expectNoIdentity(path, body string) {
	w.t.Helper()
	for _, identity := range []string{w.student, w.colleague, departedStudent, departedColleague} {
		if strings.Contains(body, identity) {
			w.t.Errorf("GET %s still identifies an erased person: %s", path, body)
		}
	}
}

// FR-056: a staff list or a student page cannot show somebody without an
// identity. The circle's totals still count their work.
func TestErasedPerson_IsLeftOutOfStaffListsAndStudentPages(t *testing.T) {
	w := newDepartedWorld(t)
	former := w.User("Former")
	w.FormerStaff(w.circle, former, w.now)
	circle := "/circles/" + w.circle
	w.Exec(`UPDATE memorization_progress SET grade = 'repeat'`)
	pages := []string{"", "/surahs/1", "/sessions", "/stats", "/divisions"}
	for _, page := range pages {
		w.expect(w.get(w.teacher, circle+"/progress/"+w.student+page), http.StatusOK)
	}

	w.depart(false, true)

	for caller, want := range map[string]int{w.teacher: http.StatusNotFound, former: http.StatusForbidden} {
		list := w.get(caller, circle+"/progress")
		w.expect(list, http.StatusOK)
		w.expectNoIdentity(circle+"/progress", list.Body.String())
		if !strings.Contains(list.Body.String(), w.classmate) {
			t.Errorf("the circle list lost the classmate: %s", list.Body.String())
		}
		for _, page := range pages {
			if rec := w.get(caller, circle+"/progress/"+w.student+page); rec.Code != want {
				t.Errorf("student page %q = %d, want %d", page, rec.Code, want)
			}
		}
	}
	insights := w.get(w.teacher, circle+"/surah-insights")
	if !strings.Contains(insights.Body.String(), `"student_count":2`) {
		t.Errorf("circle totals changed: %s", insights.Body.String())
	}
}

// A person who never filled in a name is not an erased person.
func TestOpenAccountWithoutAProfile_IsNotErased(t *testing.T) {
	w := newDepartedWorld(t)
	w.Exec(`DELETE FROM profiles WHERE user_id = $1::uuid`, w.student)
	body := w.get(w.teacher, "/sessions/"+w.session+"/attendance").Body.String()
	if !strings.Contains(body, w.student) || !strings.Contains(body, `"display_name":"Member"`) {
		t.Fatalf("attendance = %s, want the ID and the fallback name", body)
	}
	queued := w.get(w.teacher, "/sessions/"+w.session+"/queue").Body.String()
	if !strings.Contains(queued, w.student) || !strings.Contains(queued, `"student_name":""`) {
		t.Fatalf("queue = %s, want the ID and an empty name", queued)
	}
}
