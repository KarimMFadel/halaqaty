//go:build integration

package auth_test

import (
	"context"
	"errors"
	"reflect"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/google/uuid"
)

type closureAudit struct{ events []logging.AuditEvent }

func (a *closureAudit) Log(_ context.Context, event logging.AuditEvent) {
	a.events = append(a.events, event)
}

// ownerFixture is a teacher who owns two circles. The student and the
// supervisor are in both, and the colleague teaches in the second.
type ownerFixture struct {
	*closureFixture
	t                     *testing.T
	service               *auth.AccountDeletionService
	circles               *rbac.Service
	audit                 *closureAudit
	second                string
	supervisor, colleague string
}

func newOwnerFixture(t *testing.T) *ownerFixture {
	t.Helper()
	f := &ownerFixture{closureFixture: newClosureFixture(t), t: t, audit: &closureAudit{}}
	f.repo.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	circles := rbac.NewRepository(f.Pool)
	f.circles = rbac.NewService(circles, nil)
	f.service = auth.NewAccountDeletionService(f.repo, nil)
	f.service.SetAuditLogger(f.audit)
	f.service.SetOwnedCircleTransfers(circles)
	f.supervisor, f.colleague = f.User("Sara"), f.User("Omar")
	f.second = f.Circle("Second", f.teacher)
	f.Join(f.second, f.student, "student")
	f.Join(f.second, f.colleague, "teacher")
	f.Join(f.circle, f.supervisor, "supervisor")
	f.Join(f.second, f.supervisor, "supervisor")
	return f
}

func (f *ownerFixture) closeAs(person string, kind auth.ClosureKind, archive ...string) error {
	ids := make([]uuid.UUID, len(archive))
	for i, id := range archive {
		ids[i] = uuid.MustParse(id)
	}
	_, err := f.service.Close(context.Background(), person, time.Now(), auth.AccountClosure{Kind: kind, ArchiveCircleIDs: ids})
	return err
}

func (f *ownerFixture) ask(circle, recipient string) rbac.OwnershipTransfer {
	f.t.Helper()
	transfer, err := f.circles.CreateOwnershipTransfer(context.Background(), f.teacher, circle, recipient)
	if err != nil {
		f.t.Fatal(err)
	}
	return transfer
}

func (f *ownerFixture) text(sql string, args ...any) string {
	f.t.Helper()
	var value string
	if err := f.Pool.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		f.t.Fatalf("%v\n%s", err, sql)
	}
	return value
}

// world reads everything that closing an owner may change.
func (f *ownerFixture) world() string {
	f.t.Helper()
	return f.text(`SELECT jsonb_pretty(jsonb_build_array(
		(SELECT jsonb_agg(u ORDER BY id) FROM users u),
		(SELECT jsonb_agg(s ORDER BY session_id) FROM user_sessions s),
		(SELECT jsonb_agg(c ORDER BY id) FROM circles c),
		(SELECT jsonb_agg(m ORDER BY circle_id, user_id) FROM circle_members m),
		(SELECT jsonb_agg(t ORDER BY id) FROM circle_ownership_transfers t),
		(SELECT jsonb_agg(n ORDER BY id) FROM notifications n)))`)
}

func (f *ownerFixture) signIn(person string) {
	f.t.Helper()
	if err := f.repo.CreateSession(context.Background(), auth.Session{ID: uuid.NewString(), UserID: person, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}); err != nil {
		f.t.Fatal(err)
	}
}

// A request must not wait for a person who closes and then restores the account.
func TestStaffClosure_EndsTheRequestsTheyReceived(t *testing.T) {
	ctx := context.Background()
	f := newOwnerFixture(t)
	first, second := f.ask(f.circle, f.supervisor), f.ask(f.second, f.supervisor)
	if err := f.closeAs(f.supervisor, auth.ClosureDeactivation); err != nil {
		t.Fatalf("close: %v", err)
	}
	f.Exec(`UPDATE users SET deleted_at = NULL WHERE id = $1::uuid`, f.supervisor)
	for _, request := range []rbac.OwnershipTransfer{first, second} {
		if _, err := f.circles.AcceptOwnershipTransfer(ctx, f.supervisor, request.ID); !errors.Is(err, rbac.ErrTransferConflict) {
			t.Errorf("accept after the return = %v, want %v", err, rbac.ErrTransferConflict)
		}
	}
	if got := f.text(`SELECT string_agg(DISTINCT state, ',') FROM circle_ownership_transfers`); got != "cancelled" {
		t.Errorf("stored states = %s, want cancelled", got)
	}
}

// CQ15
func TestOwnerClosure_TransfersOneCircleAndArchivesTheOther(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name   string
		kind   auth.ClosureKind
		state  string
		action string
	}{
		{"deactivation", auth.ClosureDeactivation, `deleted_at IS NOT NULL AND erase_after IS NULL`, "account.deactivate"},
		{"deletion", auth.ClosureDeletion, `erase_after - deleted_at = INTERVAL '720 hours'`, "account.delete_request"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newOwnerFixture(t)
			f.signIn(f.teacher)
			accepted := f.ask(f.circle, f.supervisor)
			if _, err := f.circles.AcceptOwnershipTransfer(ctx, f.supervisor, accepted.ID); err != nil {
				t.Fatal(err)
			}
			waiting := f.ask(f.second, f.colleague)
			gone := f.User("Closed member")
			f.Join(f.second, gone, "student")
			f.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, gone)

			if err := f.closeAs(f.teacher, tc.kind, f.second); err != nil {
				t.Fatalf("close: %v", err)
			}

			if !f.holds(t, tc.state, f.teacher) || f.holds(t, `EXISTS (SELECT 1 FROM user_sessions WHERE user_id = users.id)`, f.teacher) {
				t.Error("the account is not closed, or a session survived")
			}
			if got := f.text(`SELECT string_agg(teacher_id::text || ' ' || is_archived, ',' ORDER BY name) FROM circles`); got != f.supervisor+" false,"+f.teacher+" true" {
				t.Errorf("circles = %s", got)
			}
			if got := f.text(`SELECT state FROM circle_ownership_transfers WHERE id = $1::uuid`, waiting.ID); got != "cancelled" {
				t.Errorf("the request that was waiting is %q, want cancelled", got)
			}
			// One notice for each other member with an open account, which no
			// preference turns off, and none about the circle that lives on.
			if got := f.text(`SELECT count(*) || ' ' || count(DISTINCT user_id) || ' ' || bool_and(preference_override AND source_ref_id = $1::uuid AND user_id <> $2::uuid AND user_id <> $3::uuid)
				FROM notifications WHERE type = 'circle_archived'`, f.second, f.teacher, gone); got != "3 3 true" {
				t.Errorf("archive notices = %s, want one for each of 3 members", got)
			}
			want := []logging.AuditEvent{
				{Action: "circle.archive", ActorUserID: f.teacher, CircleID: f.second},
				{Action: tc.action, ActorUserID: f.teacher},
			}
			if !reflect.DeepEqual(f.audit.events, want) {
				t.Errorf("audit = %+v, want %+v", f.audit.events, want)
			}
		})
	}
}

func TestOwnerClosure_StaffWithoutOwnedCirclesHaveNothingToSettle(t *testing.T) {
	for _, role := range []string{"teacher", "supervisor"} {
		t.Run(role, func(t *testing.T) {
			f := newOwnerFixture(t)
			person := map[string]string{"teacher": f.colleague, "supervisor": f.supervisor}[role]
			if err := f.closeAs(person, auth.ClosureDeletion); err != nil {
				t.Fatalf("close: %v", err)
			}
			if got := f.text(`SELECT count(*)::text FROM circles WHERE is_archived OR teacher_id <> $1::uuid`, f.teacher); got != "0" {
				t.Fatalf("%s circles changed", got)
			}
		})
	}
}

// CQ16, CQ17
func TestOwnerClosure_RefusalsChangeNothing(t *testing.T) {
	both := func(f *ownerFixture) []string { return []string{f.circle, f.second} }
	unchanged := func(*ownerFixture) {}
	for _, tc := range []struct {
		name    string
		prepare func(*ownerFixture)
		archive func(*ownerFixture) []string
		want    error
	}{
		{"active session led by someone else", func(f *ownerFixture) {
			live := f.Session(f.second, time.Now())
			f.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL, created_by = $2::uuid WHERE id = $1::uuid`, live, f.colleague)
			f.Exec(`INSERT INTO session_participant_presence (session_id, user_id, is_currently_present) VALUES ($1::uuid, $2::uuid, TRUE)`, live, f.colleague)
		}, both, auth.ErrOwnedCircleActiveSession},
		{"present in a session of a circle they do not own", func(f *ownerFixture) {
			other := f.Circle("Other", f.colleague)
			f.Join(other, f.teacher, "student")
			live := f.Session(other, time.Now())
			f.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, live)
			f.Exec(`INSERT INTO session_participant_presence (session_id, user_id, is_currently_present) VALUES ($1::uuid, $2::uuid, TRUE)`, live, f.teacher)
		}, both, auth.ErrAccountActiveSession},
		{"nothing settled", unchanged, func(*ownerFixture) []string { return nil }, auth.ErrCirclesUnsettled},
		{"one circle missing", unchanged, func(f *ownerFixture) []string { return []string{f.circle} }, auth.ErrCirclesUnsettled},
		{"a circle of someone else", unchanged, func(f *ownerFixture) []string {
			return append(both(f), f.Circle("Other", f.colleague))
		}, auth.ErrCirclesUnsettled},
		{"the same circle twice", unchanged, func(f *ownerFixture) []string { return []string{f.circle, f.circle} }, auth.ErrCirclesUnsettled},
		{"a circle that was archived meanwhile", func(f *ownerFixture) {
			f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
		}, both, auth.ErrCirclesUnsettled},
		{"a circle that was transferred meanwhile", func(f *ownerFixture) {
			f.Exec(`UPDATE circles SET teacher_id = $2::uuid WHERE id = $1::uuid`, f.second, f.colleague)
		}, both, auth.ErrCirclesUnsettled},
		{"a circle that was created meanwhile", func(f *ownerFixture) { f.Circle("Third", f.teacher) }, both, auth.ErrCirclesUnsettled},
		{"name question not answered", func(f *ownerFixture) {
			f.Assess(f.circle, f.student, f.teacher, 78, "memorized", time.Now())
		}, both, auth.ErrNameAnswerRequired},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newOwnerFixture(t)
			f.signIn(f.teacher)
			f.ask(f.circle, f.supervisor)
			tc.prepare(f)
			archive := tc.archive(f)
			before := f.world()
			if err := f.closeAs(f.teacher, auth.ClosureDeletion, archive...); !errors.Is(err, tc.want) {
				t.Fatalf("close = %v, want %v", err, tc.want)
			}
			if after := f.world(); after != before {
				t.Errorf("a refused closure changed something\nbefore: %s\nafter: %s", before, after)
			}
			if len(f.audit.events) != 0 {
				t.Errorf("a refused closure was audited: %+v", f.audit.events)
			}
		})
	}
}

// Every write of the closing transaction fails once; none may leave a trace.
func TestOwnerClosure_RollsBackAtEachStep(t *testing.T) {
	for _, step := range []struct{ name, event string }{
		{"cancel requests", "UPDATE ON circle_ownership_transfers"},
		{"notify members", "INSERT ON notifications"},
		{"archive circles", "UPDATE ON circles"},
		{"close the account", "UPDATE ON users"},
		{"end sessions", "DELETE ON user_sessions"},
	} {
		t.Run(step.name, func(t *testing.T) {
			f := newOwnerFixture(t)
			f.signIn(f.teacher)
			f.ask(f.circle, f.supervisor)
			f.Exec(`CREATE FUNCTION fail_step() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'step failed'; END $$`)
			f.Exec(`CREATE TRIGGER fail_step BEFORE ` + step.event + ` FOR EACH ROW EXECUTE FUNCTION fail_step()`)
			before := f.world()
			if err := f.closeAs(f.teacher, auth.ClosureDeletion, f.circle, f.second); err == nil {
				t.Fatal("the closure succeeded without this step")
			}
			if after := f.world(); after != before {
				t.Errorf("a failed closure left a trace\nbefore: %s\nafter: %s", before, after)
			}
			if len(f.audit.events) != 0 {
				t.Errorf("a failed closure was audited: %+v", f.audit.events)
			}
		})
	}
}

func TestClosureStatus_ShowsEachCircleWithItsRequest(t *testing.T) {
	f := newOwnerFixture(t)
	request := f.ask(f.circle, f.supervisor)
	status, err := f.service.Status(context.Background(), f.teacher)
	if err != nil {
		t.Fatal(err)
	}
	if !status.Available || len(status.OwnedCircles) != 2 {
		t.Fatalf("status = %+v, want an available closure and two circles", status)
	}
	home, second := status.OwnedCircles[0], status.OwnedCircles[1]
	if home.Transfer == nil || home.Transfer.ID != request.ID || home.Transfer.State != "pending" || second.Transfer != nil {
		t.Fatalf("circles = %+v and %+v", home, second)
	}
}
