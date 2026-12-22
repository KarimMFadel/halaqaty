//go:build integration

package rbac_test

import (
	"context"
	"errors"
	"strings"
	"sync"
	"testing"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// joinFixture is an approval circle with its owner, a supervisor and a student,
// and a person who asks to join.
type joinFixture struct {
	*testsupport.ProgressFixture
	t                                     *testing.T
	repo                                  *rbac.Repository
	service                               *rbac.Service
	owner, supervisor, student, requester string
	circle, invite                        string
}

func newJoinFixture(t *testing.T) *joinFixture {
	t.Helper()
	f := &joinFixture{t: t, ProgressFixture: testsupport.NewProgressFixture(t)}
	f.repo = rbac.NewRepository(f.Pool)
	f.repo.SetNotificationRepository(notifications.NewRepository(f.Pool))
	f.service = rbac.NewService(f.repo, nil)
	f.owner, f.supervisor, f.student, f.requester = f.User("Ali"), f.User("Sara"), f.User("Maryam"), f.User("Huda")
	f.Exec(`UPDATE profiles SET completed_at = NOW(), birth_year = 1990`)
	f.circle = f.Circle("Al-Noor", f.owner)
	f.Join(f.circle, f.supervisor, "supervisor")
	f.Join(f.circle, f.student, "student")
	approval := rbac.JoinPolicyApproval
	if _, err := f.service.UpdateCircle(context.Background(), f.supervisor, f.circle, rbac.UpdateCircleRequest{JoinPolicy: &approval}); err != nil {
		t.Fatalf("supervisor switches to approval: %v", err)
	}
	// Fixture codes use digits the invite alphabet leaves out.
	f.invite = "HLQ-JQNR"
	f.Exec(`UPDATE circles SET invite_code = $2 WHERE id = $1::uuid`, f.circle, f.invite)
	return f
}

func (f *joinFixture) text(sql string, args ...any) string {
	f.t.Helper()
	var value string
	if err := f.Pool.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		f.t.Fatalf("%v\n%s", err, sql)
	}
	return value
}

func (f *joinFixture) ask(person string) rbac.JoinRequest {
	f.t.Helper()
	result, err := f.service.JoinCircle(context.Background(), person, f.invite)
	if err != nil || result.Request == nil {
		f.t.Fatalf("ask to join: %+v %v", result, err)
	}
	return *result.Request
}

func (f *joinFixture) role(person string) string {
	f.t.Helper()
	role, err := f.repo.RoleInCircle(context.Background(), f.circle, person)
	if err != nil {
		f.t.Fatal(err)
	}
	return role
}

func (f *joinFixture) notices(kind notifications.EventType) string {
	f.t.Helper()
	return f.text(`SELECT COALESCE(string_agg(user_id::text || '|' || source_ref_type || '|' || title || '|' || body, E'\n' ORDER BY user_id), '')
		FROM notifications WHERE type = $1`, string(kind))
}

func TestJoinRequest_AskWaitsThenAcceptAddsStudent(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	if request.State != "pending" || request.Source != "link" || request.CircleName != "Al-Noor" || request.RequesterDisplayName != "Huda" {
		t.Fatalf("request: %+v", request)
	}
	if role := f.role(f.requester); role != "" {
		t.Fatalf("asking must not make a member, got role %q", role)
	}
	// Staff get a push each, with generic text; the student gets nothing.
	wantStaff := []string{f.owner, f.supervisor}
	got := f.notices(notifications.EventCircleJoinRequested)
	for _, person := range wantStaff {
		if !strings.Contains(got, person+"|circle|New join request|Someone asked to join your circle. Open the app to answer.") {
			t.Fatalf("staff notice missing for %s:\n%s", person, got)
		}
	}
	if strings.Contains(got, f.student) || strings.Count(got, "\n") != 1 {
		t.Fatalf("only the two staff members are told:\n%s", got)
	}

	mine, err := f.service.ListMyJoinRequests(context.Background(), f.requester)
	if err != nil || len(mine.Data) != 1 || mine.Data[0].ID != request.ID {
		t.Fatalf("my requests: %+v %v", mine, err)
	}
	listed, err := f.service.ListJoinRequests(context.Background(), f.supervisor, f.circle)
	if err != nil || len(listed.Data) != 1 || listed.Data[0].RequesterDisplayName != "Huda" {
		t.Fatalf("staff list: %+v %v", listed, err)
	}
	if _, err := f.service.ListJoinRequests(context.Background(), f.student, f.circle); !errors.Is(err, rbac.ErrForbidden) {
		t.Fatalf("a student must not see requests: %v", err)
	}

	accepted, err := f.service.AcceptJoinRequest(context.Background(), f.supervisor, f.circle, request.ID)
	if err != nil || accepted.State != "accepted" || accepted.ResolvedAt == nil {
		t.Fatalf("accept: %+v %v", accepted, err)
	}
	if role := f.role(f.requester); role != "student" {
		t.Fatalf("accepted requester role = %q, want student", role)
	}
	if by := f.text(`SELECT resolved_by_user_id::text FROM circle_join_requests WHERE id = $1::uuid`, request.ID); by != f.supervisor {
		t.Fatalf("resolved by %s, want the supervisor", by)
	}
	if got := f.notices(notifications.EventCircleJoinResolved); got != f.requester+"|circle|Answer to your join request|Open the app for details." {
		t.Fatalf("answer notice:\n%s", got)
	}
	if _, err := f.service.DeclineJoinRequest(context.Background(), f.owner, f.circle, request.ID); !errors.Is(err, rbac.ErrJoinRequestConflict) {
		t.Fatalf("deciding twice: %v", err)
	}
}

func TestJoinRequest_DiscoveryAsksTooAndRepeatsAreOneRequest(t *testing.T) {
	f := newJoinFixture(t)
	first := f.ask(f.requester)
	second, err := f.service.JoinPublicCircle(context.Background(), f.requester, f.circle)
	if err != nil || second.Request == nil || second.Request.ID != first.ID {
		t.Fatalf("second ask: %+v %v", second.Request, err)
	}
	if count := f.text(`SELECT count(*)::text FROM circle_join_requests`); count != "1" {
		t.Fatalf("requests stored = %s, want 1", count)
	}
	if count := f.text(`SELECT count(*)::text FROM notifications WHERE type = 'circle_join_requested'`); count != "2" {
		t.Fatalf("a repeat must not notify again: %s notices", count)
	}
	other := f.User("Zainab")
	f.Exec(`UPDATE profiles SET completed_at = NOW(), birth_year = 1990 WHERE user_id = $1::uuid`, other)
	viaDiscovery, err := f.service.JoinPublicCircle(context.Background(), other, f.circle)
	if err != nil || viaDiscovery.Request == nil || viaDiscovery.Request.Source != "discovery" {
		t.Fatalf("discovery ask: %+v %v", viaDiscovery.Request, err)
	}
}

func TestJoinRequest_DeclineWaits24HoursBeforeAskingAgain(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	if _, err := f.service.DeclineJoinRequest(context.Background(), f.owner, f.circle, request.ID); err != nil {
		t.Fatalf("decline: %v", err)
	}
	if got := f.notices(notifications.EventCircleJoinResolved); !strings.HasPrefix(got, f.requester+"|") {
		t.Fatalf("declined requester is told: %q", got)
	}
	if _, err := f.service.JoinCircle(context.Background(), f.requester, f.invite); !errors.Is(err, rbac.ErrJoinRequestTooSoon) {
		t.Fatalf("asking again at once: %v", err)
	}
	f.Exec(`UPDATE circle_join_requests SET created_at = NOW() - INTERVAL '25 hours', resolved_at = NOW() - INTERVAL '24 hours 1 minute'`)
	again := f.ask(f.requester)
	if again.ID == request.ID {
		t.Fatal("asking after 24 hours must make a new request")
	}
}

func TestJoinRequest_AcceptRechecksCapacityLimitAndProfile(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)

	f.Exec(`UPDATE circles SET max_capacity = 2 WHERE id = $1::uuid`, f.circle)
	f.Join(f.circle, f.User("Extra"), "student")
	if _, err := f.service.AcceptJoinRequest(context.Background(), f.owner, f.circle, request.ID); !errors.Is(err, rbac.ErrCircleFull) {
		t.Fatalf("accept into a full circle: %v", err)
	}
	f.Exec(`UPDATE circles SET max_capacity = 30 WHERE id = $1::uuid`, f.circle)

	for i := 0; i < 10; i++ {
		other := f.Circle("Other", f.User("Teacher"))
		f.Join(other, f.requester, "student")
	}
	if _, err := f.service.AcceptJoinRequest(context.Background(), f.owner, f.circle, request.ID); !errors.Is(err, rbac.ErrCircleLimit) {
		t.Fatalf("accept over ten circles: %v", err)
	}
	f.Exec(`DELETE FROM circle_members WHERE user_id = $1::uuid AND circle_id <> $2::uuid`, f.requester, f.circle)

	f.Exec(`UPDATE profiles SET completed_at = NULL WHERE user_id = $1::uuid`, f.requester)
	if _, err := f.service.AcceptJoinRequest(context.Background(), f.owner, f.circle, request.ID); !errors.Is(err, rbac.ErrProfileIncomplete) {
		t.Fatalf("accept an incomplete profile: %v", err)
	}
	if state := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, request.ID); state != "pending" {
		t.Fatalf("a refused accept must leave the request pending, got %s", state)
	}
	if f.role(f.requester) != "" {
		t.Fatal("a refused accept must not add the member")
	}
}

func TestJoinRequest_OpenCircleJoinsAtOnceAndKeepsPendingRequests(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	open := rbac.JoinPolicyOpen
	if _, err := f.service.UpdateCircle(context.Background(), f.supervisor, f.circle, rbac.UpdateCircleRequest{JoinPolicy: &open}); err != nil {
		t.Fatalf("switch to open: %v", err)
	}
	if state := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, request.ID); state != "pending" {
		t.Fatalf("switching to open must leave requests for a decision, got %s", state)
	}
	other := f.User("Zainab")
	f.Exec(`UPDATE profiles SET completed_at = NOW(), birth_year = 1990 WHERE user_id = $1::uuid`, other)
	joined, err := f.service.JoinCircle(context.Background(), other, f.invite)
	if err != nil || joined.Request != nil || f.role(other) != "student" {
		t.Fatalf("open join: %+v %v", joined, err)
	}
	name := "Renamed"
	if _, err := f.service.UpdateCircle(context.Background(), f.supervisor, f.circle, rbac.UpdateCircleRequest{Name: &name}); !errors.Is(err, rbac.ErrForbidden) {
		t.Fatalf("a supervisor must not rename the circle: %v", err)
	}
}

func TestJoinRequest_JoiningAnotherWayEndsTheRequest(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	open := rbac.JoinPolicyOpen
	if _, err := f.service.UpdateCircle(context.Background(), f.supervisor, f.circle, rbac.UpdateCircleRequest{JoinPolicy: &open}); err != nil {
		t.Fatalf("switch to open: %v", err)
	}
	if _, err := f.service.JoinCircle(context.Background(), f.requester, f.invite); err != nil {
		t.Fatalf("open join: %v", err)
	}
	if state := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, request.ID); state != "cancelled" {
		t.Fatalf("a member's waiting request must end, got %s", state)
	}
	// Removed later, the person must not come back through the old request.
	if err := f.service.RemoveMember(context.Background(), f.owner, f.circle, f.requester); err != nil {
		t.Fatalf("remove: %v", err)
	}
	if _, err := f.service.AcceptJoinRequest(context.Background(), f.supervisor, f.circle, request.ID); !errors.Is(err, rbac.ErrJoinRequestConflict) {
		t.Fatalf("an ended request must not be accepted: %v", err)
	}
	if role := f.role(f.requester); role != "" {
		t.Fatalf("the removed member came back as %q", role)
	}
}

func TestJoinRequest_ArchiveClosureAndCancelEndRequests(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	if err := f.service.CancelMyJoinRequest(context.Background(), f.student, f.circle); !errors.Is(err, rbac.ErrJoinRequestNotFound) {
		t.Fatalf("cancelling someone else's request: %v", err)
	}
	if err := f.service.CancelMyJoinRequest(context.Background(), f.requester, f.circle); err != nil {
		t.Fatalf("cancel: %v", err)
	}
	if got := f.text(`SELECT state || '|' || COALESCE(resolved_by_user_id::text, 'none') FROM circle_join_requests WHERE id = $1::uuid`, request.ID); got != "cancelled|none" {
		t.Fatalf("cancelled request = %s", got)
	}

	second := f.ask(f.requester)
	if err := f.service.ArchiveCircle(context.Background(), f.owner, f.circle); err != nil {
		t.Fatalf("archive: %v", err)
	}
	if state := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, second.ID); state != "cancelled" {
		t.Fatalf("archiving must cancel waiting requests, got %s", state)
	}
	if got := f.notices(notifications.EventCircleJoinResolved); got != "" {
		t.Fatalf("archiving tells requesters nothing, got:\n%s", got)
	}
	mine, err := f.service.ListMyJoinRequests(context.Background(), f.requester)
	if err != nil || len(mine.Data) != 0 {
		t.Fatalf("my requests after archive: %+v %v", mine, err)
	}
}

func TestJoinRequest_PushOnlyWhileTheRequestWaitsForStaff(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	check := func(person string) bool {
		t.Helper()
		ok, err := f.repo.JoinRequestEligibilityRecheck(context.Background(), notifications.DispatchIntent{
			Type: notifications.EventCircleJoinRequested, UserID: uuid.MustParse(person),
			SourceEventID: "circle_join_requested:" + request.ID,
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: uuid.MustParse(f.circle)},
		})
		if err != nil {
			t.Fatal(err)
		}
		return ok
	}
	if !check(f.supervisor) || check(f.student) || check(f.requester) {
		t.Fatal("only staff may get the push while the request waits")
	}
	stray, err := f.repo.JoinRequestEligibilityRecheck(context.Background(), notifications.DispatchIntent{
		Type: notifications.EventCircleJoinRequested, UserID: uuid.MustParse(f.supervisor),
		SourceEventID: "circle_join_requested:" + request.ID,
		SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: uuid.New()},
	})
	if err != nil || stray {
		t.Fatalf("a notice naming another circle must not be sent: %v %v", stray, err)
	}
	f.Exec(`UPDATE circle_members SET role = 'student' WHERE user_id = $1::uuid`, f.supervisor)
	if check(f.supervisor) {
		t.Fatal("someone who is no longer staff gets no push")
	}
	if _, err := f.service.DeclineJoinRequest(context.Background(), f.owner, f.circle, request.ID); err != nil {
		t.Fatal(err)
	}
	if check(f.owner) {
		t.Fatal("an answered request sends no more pushes")
	}
}

// Two staff members answer at once: exactly one wins and the other is refused.
func TestJoinRequest_ConcurrentDecisionsResolveOnce(t *testing.T) {
	f := newJoinFixture(t)
	request := f.ask(f.requester)
	var wg sync.WaitGroup
	errs := make([]error, 2)
	wg.Add(2)
	go func() {
		defer wg.Done()
		_, errs[0] = f.service.AcceptJoinRequest(context.Background(), f.owner, f.circle, request.ID)
	}()
	go func() {
		defer wg.Done()
		_, errs[1] = f.service.DeclineJoinRequest(context.Background(), f.supervisor, f.circle, request.ID)
	}()
	wg.Wait()
	won := 0
	for _, err := range errs {
		switch {
		case err == nil:
			won++
		case !errors.Is(err, rbac.ErrJoinRequestConflict):
			t.Fatalf("unexpected error: %v", err)
		}
	}
	if won != 1 {
		t.Fatalf("exactly one decision must win, errors = %v", errs)
	}
	if count := f.text(`SELECT count(*)::text FROM notifications WHERE type = 'circle_join_resolved'`); count != "1" {
		t.Fatalf("answer notices = %s, want 1", count)
	}
}
