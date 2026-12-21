//go:build integration

package rbac_test

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/google/uuid"
)

type auditTrail struct{ events []logging.AuditEvent }

func (a *auditTrail) Log(_ context.Context, event logging.AuditEvent) {
	a.events = append(a.events, event)
}

// ownershipChanges leaves out the other events, such as a role change.
func (a *auditTrail) ownershipChanges() []logging.AuditEvent {
	return slices.DeleteFunc(slices.Clone(a.events), func(event logging.AuditEvent) bool {
		return event.Action != "circle.ownership_change"
	})
}

// transferFixture is a circle with its owner, one more teacher, one supervisor,
// one student, and a person outside it.
type transferFixture struct {
	*testsupport.ProgressFixture
	t                                             *testing.T
	repo                                          *rbac.Repository
	service                                       *rbac.Service
	audit                                         *auditTrail
	owner, teacher, supervisor, student, outsider string
	circle                                        string
}

func newTransferFixture(t *testing.T) *transferFixture {
	t.Helper()
	f := &transferFixture{t: t, ProgressFixture: testsupport.NewProgressFixture(t), audit: &auditTrail{}}
	f.repo = rbac.NewRepository(f.Pool)
	f.repo.SetNotificationRepository(notifications.NewRepository(f.Pool))
	f.service = rbac.NewService(f.repo, f.audit)
	f.owner, f.teacher, f.supervisor = f.User("Ali"), f.User("Omar"), f.User("Sara")
	f.student, f.outsider = f.User("Maryam"), f.User("Huda")
	f.circle = f.Circle("Al-Noor", f.owner)
	f.Join(f.circle, f.teacher, "teacher")
	f.Join(f.circle, f.supervisor, "supervisor")
	f.Join(f.circle, f.student, "student")
	return f
}

func (f *transferFixture) ask(recipient string) rbac.OwnershipTransfer {
	f.t.Helper()
	transfer, err := f.service.CreateOwnershipTransfer(context.Background(), f.owner, f.circle, recipient)
	if err != nil {
		f.t.Fatalf("ask for a transfer: %v", err)
	}
	return transfer
}

func (f *transferFixture) text(sql string, args ...any) string {
	f.t.Helper()
	var value string
	if err := f.Pool.QueryRow(context.Background(), sql, args...).Scan(&value); err != nil {
		f.t.Fatalf("%v\n%s", err, sql)
	}
	return value
}

func (f *transferFixture) expectOwner(want string) {
	f.t.Helper()
	if got := f.text(`SELECT teacher_id::text FROM circles WHERE id=$1::uuid`, f.circle); got != want {
		f.t.Fatalf("owner = %s, want %s", got, want)
	}
}

func (f *transferFixture) expectRole(person, want string) {
	f.t.Helper()
	if got := f.text(`SELECT role FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, f.circle, person); got != want {
		f.t.Fatalf("role = %s, want %s", got, want)
	}
}

// shownToOwner is the state the closure screen gives the owner.
func (f *transferFixture) shownToOwner() string {
	f.t.Helper()
	sent, err := f.repo.OwnedCircleTransfers(context.Background(), f.owner)
	if err != nil {
		f.t.Fatal(err)
	}
	return sent[uuid.MustParse(f.circle)].State
}

func (f *transferFixture) inbox(person string) []string {
	f.t.Helper()
	received, err := f.service.ListMyOwnershipTransfers(context.Background(), person)
	if err != nil {
		f.t.Fatal(err)
	}
	ids := make([]string, len(received))
	for i, transfer := range received {
		ids[i] = transfer.ID
	}
	return ids
}

func (f *transferFixture) expire(id string) {
	f.t.Helper()
	f.Exec(`UPDATE circle_ownership_transfers SET created_at = NOW() - INTERVAL '7 days', expires_at = NOW() WHERE id=$1::uuid`, id)
}

func (f *transferFixture) close(person string) {
	f.t.Helper()
	f.Exec(`UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, person)
}

// world reads everything that a transfer may change.
func (f *transferFixture) world() string {
	f.t.Helper()
	return f.text(`SELECT jsonb_pretty(jsonb_build_array(
		(SELECT jsonb_agg(c ORDER BY id) FROM circles c),
		(SELECT jsonb_agg(m ORDER BY user_id) FROM circle_members m),
		(SELECT jsonb_agg(t ORDER BY id) FROM circle_ownership_transfers t),
		(SELECT jsonb_agg(n ORDER BY id) FROM notifications n)))`)
}

// CQ11
func TestOwnershipTransfer_AcceptanceMovesOwnershipAtOnce(t *testing.T) {
	for _, previousRole := range []string{"teacher", "supervisor"} {
		t.Run("to a "+previousRole, func(t *testing.T) {
			ctx := context.Background()
			f := newTransferFixture(t)
			recipient := map[string]string{"teacher": f.teacher, "supervisor": f.supervisor}[previousRole]
			sent := f.ask(recipient)
			if sent.State != "pending" || sent.CircleName != "Al-Noor" || sent.FromDisplayName != "Ali" || sent.ToUserID != recipient ||
				sent.ExpiresAt.Sub(sent.CreatedAt) != 7*24*time.Hour {
				t.Fatalf("sent = %+v", sent)
			}
			f.expectOwner(f.owner)
			if got := f.inbox(recipient); !slices.Equal(got, []string{sent.ID}) {
				t.Fatalf("inbox = %v, want the request", got)
			}

			accepted, err := f.service.AcceptOwnershipTransfer(ctx, recipient, sent.ID)
			if err != nil {
				t.Fatalf("accept: %v", err)
			}
			if accepted.State != "accepted" || accepted.ID != sent.ID {
				t.Errorf("accepted = %+v", accepted)
			}
			f.expectOwner(recipient)
			f.expectRole(recipient, "teacher")
			f.expectRole(f.owner, "teacher")
			if got := f.inbox(recipient); len(got) != 0 {
				t.Errorf("an answered request is still listed: %v", got)
			}
			want := []logging.AuditEvent{{Action: "circle.ownership_change", ActorUserID: recipient, TargetUser: recipient, CircleID: f.circle,
				Metadata: map[string]any{"previous_owner_id": f.owner}}}
			if !reflect.DeepEqual(f.audit.events, want) {
				t.Errorf("audit = %+v, want %+v", f.audit.events, want)
			}

			// The former owner has no say over the circle any more.
			if _, err := f.service.CreateOwnershipTransfer(ctx, f.owner, f.circle, recipient); !errors.Is(err, rbac.ErrForbidden) {
				t.Errorf("request by the former owner = %v, want %v", err, rbac.ErrForbidden)
			}
		})
	}
}

// CQ12
func TestOwnershipTransfer_OwnerCanAskAgainAfterEveryEnding(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name  string
		end   func(*transferFixture, rbac.OwnershipTransfer) error
		shown string
		// stored is the state after the next request replaced the row.
		stored string
	}{
		{"refused", func(f *transferFixture, r rbac.OwnershipTransfer) error {
			return f.service.RefuseOwnershipTransfer(ctx, f.supervisor, r.ID)
		}, "refused", "refused"},
		{"cancelled", func(f *transferFixture, _ rbac.OwnershipTransfer) error {
			return f.service.CancelOwnershipTransfer(ctx, f.owner, f.circle)
		}, "cancelled", "cancelled"},
		{"expired at exactly 7 days", func(f *transferFixture, r rbac.OwnershipTransfer) error {
			f.expire(r.ID)
			return nil
		}, "expired", "expired"},
		{"recipient removed", func(f *transferFixture, _ rbac.OwnershipTransfer) error {
			return f.service.RemoveMember(ctx, f.teacher, f.circle, f.supervisor)
		}, "unavailable", "cancelled"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newTransferFixture(t)
			first := f.ask(f.supervisor)
			if _, err := f.service.CreateOwnershipTransfer(ctx, f.owner, f.circle, f.teacher); !errors.Is(err, rbac.ErrTransferPending) {
				t.Fatalf("second request while one waits = %v, want %v", err, rbac.ErrTransferPending)
			}
			if err := tc.end(f, first); err != nil {
				t.Fatal(err)
			}
			if got := f.shownToOwner(); got != tc.shown {
				t.Fatalf("the owner sees %q, want %q", got, tc.shown)
			}
			if got := f.inbox(f.supervisor); len(got) != 0 {
				t.Fatalf("the recipient still sees %v", got)
			}
			if err := f.service.CancelOwnershipTransfer(ctx, f.owner, f.circle); !errors.Is(err, rbac.ErrTransferNotFound) {
				t.Fatalf("cancel with nothing pending = %v, want %v", err, rbac.ErrTransferNotFound)
			}
			f.expectOwner(f.owner)

			second := f.ask(f.teacher)
			if got := f.text(`SELECT state FROM circle_ownership_transfers WHERE id=$1::uuid`, first.ID); got != tc.stored {
				t.Fatalf("the replaced request is %q, want %q", got, tc.stored)
			}
			if got := f.inbox(f.teacher); !slices.Equal(got, []string{second.ID}) {
				t.Fatalf("inbox = %v, want the new request", got)
			}
		})
	}
}

// CQ13
func TestOwnershipTransfer_AnswersThatComeTooLateChangeNothing(t *testing.T) {
	ctx := context.Background()
	supervisor := func(f *transferFixture) string { return f.supervisor }
	for _, tc := range []struct {
		name   string
		change func(*transferFixture, rbac.OwnershipTransfer)
		by     func(*transferFixture) string
		want   error
	}{
		{"recipient left", func(f *transferFixture, _ rbac.OwnershipTransfer) { f.Leave(f.circle, f.supervisor) }, supervisor, rbac.ErrTransferConflict},
		{"recipient was demoted", func(f *transferFixture, _ rbac.OwnershipTransfer) {
			f.Exec(`UPDATE circle_members SET role='student' WHERE user_id=$1::uuid`, f.supervisor)
		}, supervisor, rbac.ErrTransferConflict},
		{"recipient closed the account", func(f *transferFixture, _ rbac.OwnershipTransfer) { f.close(f.supervisor) }, supervisor, rbac.ErrTransferConflict},
		{"sender closed the account", func(f *transferFixture, _ rbac.OwnershipTransfer) { f.close(f.owner) }, supervisor, rbac.ErrTransferConflict},
		{"circle was archived", func(f *transferFixture, _ rbac.OwnershipTransfer) {
			f.Exec(`UPDATE circles SET is_archived=TRUE`)
		}, supervisor, rbac.ErrTransferConflict},
		{"owner changed", func(f *transferFixture, _ rbac.OwnershipTransfer) {
			f.Exec(`UPDATE circles SET teacher_id=$1::uuid`, f.teacher)
		}, supervisor, rbac.ErrTransferConflict},
		{"expired", func(f *transferFixture, r rbac.OwnershipTransfer) { f.expire(r.ID) }, supervisor, rbac.ErrTransferConflict},
		{"cancelled", func(f *transferFixture, _ rbac.OwnershipTransfer) {
			if err := f.service.CancelOwnershipTransfer(ctx, f.owner, f.circle); err != nil {
				f.t.Fatal(err)
			}
		}, supervisor, rbac.ErrTransferConflict},
		{"already accepted", func(f *transferFixture, r rbac.OwnershipTransfer) {
			if _, err := f.service.AcceptOwnershipTransfer(ctx, f.supervisor, r.ID); err != nil {
				f.t.Fatal(err)
			}
		}, supervisor, rbac.ErrTransferConflict},
		{"answered by another teacher", func(*transferFixture, rbac.OwnershipTransfer) {}, func(f *transferFixture) string { return f.teacher }, rbac.ErrTransferNotFound},
		{"answered by the sender", func(*transferFixture, rbac.OwnershipTransfer) {}, func(f *transferFixture) string { return f.owner }, rbac.ErrTransferNotFound},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newTransferFixture(t)
			request := f.ask(f.supervisor)
			tc.change(f, request)
			person, before := tc.by(f), f.world()
			if _, err := f.service.AcceptOwnershipTransfer(ctx, person, request.ID); !errors.Is(err, tc.want) {
				t.Errorf("accept = %v, want %v", err, tc.want)
			}
			if err := f.service.RefuseOwnershipTransfer(ctx, person, request.ID); !errors.Is(err, tc.want) {
				t.Errorf("refuse = %v, want %v", err, tc.want)
			}
			if after := f.world(); after != before {
				t.Errorf("a late answer changed something\nbefore: %s\nafter: %s", before, after)
			}
		})
	}
}

// CQ14
func TestOwnershipTransfer_RefusesIneligibleRequests(t *testing.T) {
	ctx := context.Background()
	owner := func(f *transferFixture) string { return f.owner }
	teacher := func(f *transferFixture) string { return f.teacher }
	supervisor := func(f *transferFixture) string { return f.supervisor }
	outsider := func(f *transferFixture) string { return f.outsider }
	unchanged := func(*transferFixture) {}
	for _, tc := range []struct {
		name     string
		prepare  func(*transferFixture)
		from, to func(*transferFixture) string
		want     error
	}{
		{"to a student", unchanged, owner, func(f *transferFixture) string { return f.student }, rbac.ErrTransferRecipientIneligible},
		{"to someone outside", unchanged, owner, outsider, rbac.ErrTransferRecipientIneligible},
		{"to an unknown person", unchanged, owner, func(*transferFixture) string { return uuid.NewString() }, rbac.ErrTransferRecipientIneligible},
		{"to oneself", unchanged, owner, owner, rbac.ErrTransferRecipientIneligible},
		{"to a closed account", func(f *transferFixture) { f.close(f.teacher) }, owner, teacher, rbac.ErrTransferRecipientIneligible},
		{"by another teacher", unchanged, teacher, supervisor, rbac.ErrForbidden},
		{"by a supervisor", unchanged, supervisor, teacher, rbac.ErrForbidden},
		{"by someone outside", unchanged, outsider, teacher, rbac.ErrForbidden},
		{"by an owner who closed the account", func(f *transferFixture) { f.close(f.owner) }, owner, teacher, rbac.ErrForbidden},
		{"for an archived circle", func(f *transferFixture) { f.Exec(`UPDATE circles SET is_archived=TRUE`) }, owner, teacher, rbac.ErrCircleArchived},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newTransferFixture(t)
			tc.prepare(f)
			before := f.world()
			if _, err := f.service.CreateOwnershipTransfer(ctx, tc.from(f), f.circle, tc.to(f)); !errors.Is(err, tc.want) {
				t.Fatalf("request = %v, want %v", err, tc.want)
			}
			if after := f.world(); after != before {
				t.Fatalf("a refused request changed something\nbefore: %s\nafter: %s", before, after)
			}
		})
	}
}

// Found by the security review of 2026-12-21: a request that had become invalid
// stayed stored as pending, and moved the circle once its conditions returned.
func TestOwnershipTransfer_AnInvalidRequestNeverBecomesValidAgain(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		name        string
		end, revive func(*transferFixture) error
	}{
		{"recipient demoted and promoted", func(f *transferFixture) error {
			_, err := f.service.AssignRole(ctx, f.owner, f.circle, f.supervisor, "student")
			return err
		}, func(f *transferFixture) error {
			_, err := f.service.AssignRole(ctx, f.owner, f.circle, f.supervisor, "supervisor")
			return err
		}},
		{"recipient removed and back", func(f *transferFixture) error {
			return f.service.RemoveMember(ctx, f.owner, f.circle, f.supervisor)
		}, func(f *transferFixture) error {
			f.Join(f.circle, f.supervisor, "supervisor")
			return nil
		}},
		{"sender lost the circle and owns it again", func(f *transferFixture) error {
			_, err := f.service.AssignRole(ctx, f.teacher, f.circle, f.owner, "supervisor")
			return err
		}, func(f *transferFixture) error {
			back, err := f.service.CreateOwnershipTransfer(ctx, f.teacher, f.circle, f.owner)
			if err != nil {
				return err
			}
			_, err = f.service.AcceptOwnershipTransfer(ctx, f.owner, back.ID)
			return err
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newTransferFixture(t)
			old := f.ask(f.supervisor)
			if err := tc.end(f); err != nil {
				t.Fatalf("end the request: %v", err)
			}
			if got := f.text(`SELECT state FROM circle_ownership_transfers WHERE id=$1::uuid`, old.ID); got != "cancelled" {
				t.Errorf("stored state = %q, want cancelled", got)
			}
			if err := tc.revive(f); err != nil {
				t.Fatalf("bring the conditions back: %v", err)
			}
			if got := f.inbox(f.supervisor); len(got) != 0 {
				t.Errorf("the old request is listed again: %v", got)
			}
			if _, err := f.service.AcceptOwnershipTransfer(ctx, f.supervisor, old.ID); !errors.Is(err, rbac.ErrTransferConflict) {
				t.Errorf("accept the old request = %v, want %v", err, rbac.ErrTransferConflict)
			}
			f.expectOwner(f.owner)
		})
	}
}

func TestOwnershipTransfer_StaysValidWhenAnotherMemberChanges(t *testing.T) {
	ctx := context.Background()
	f := newTransferFixture(t)
	f.ask(f.supervisor)
	if _, err := f.service.AssignRole(ctx, f.owner, f.circle, f.student, "supervisor"); err != nil {
		t.Fatal(err)
	}
	if err := f.service.RemoveMember(ctx, f.owner, f.circle, f.teacher); err != nil {
		t.Fatal(err)
	}
	if got := f.shownToOwner(); got != "pending" {
		t.Fatalf("state = %q, want pending", got)
	}
}

// A stored pending request can be withdrawn even if it is not valid now.
func TestOwnershipTransfer_OwnerCancelsAnUnavailableRequest(t *testing.T) {
	f := newTransferFixture(t)
	request := f.ask(f.supervisor)
	f.Leave(f.circle, f.supervisor)
	if got := f.shownToOwner(); got != "unavailable" {
		t.Fatalf("state = %q, want unavailable", got)
	}
	if err := f.service.CancelOwnershipTransfer(context.Background(), f.owner, f.circle); err != nil {
		t.Fatalf("cancel: %v", err)
	}
	if got := f.text(`SELECT state FROM circle_ownership_transfers WHERE id=$1::uuid`, request.ID); got != "cancelled" {
		t.Fatalf("stored state = %q, want cancelled", got)
	}
}

func TestOwnershipTransfer_OnlyTheOwnerCancels(t *testing.T) {
	f := newTransferFixture(t)
	f.ask(f.supervisor)
	for _, person := range []string{f.teacher, f.supervisor} {
		if err := f.service.CancelOwnershipTransfer(context.Background(), person, f.circle); !errors.Is(err, rbac.ErrForbidden) {
			t.Fatalf("cancel = %v, want %v", err, rbac.ErrForbidden)
		}
	}
	if got := f.shownToOwner(); got != "pending" {
		t.Fatalf("state = %q, want pending", got)
	}
}

func TestOwnershipTransfer_ListsNewestFirstAndOnlyMine(t *testing.T) {
	f := newTransferFixture(t)
	older := f.ask(f.supervisor)
	f.Exec(`UPDATE circle_ownership_transfers SET created_at = created_at - INTERVAL '1 day'`)
	second := f.Circle("Al-Fajr", f.teacher)
	f.Join(second, f.supervisor, "supervisor")
	newer, err := f.service.CreateOwnershipTransfer(context.Background(), f.teacher, second, f.supervisor)
	if err != nil {
		t.Fatal(err)
	}
	if got := f.inbox(f.supervisor); !slices.Equal(got, []string{newer.ID, older.ID}) {
		t.Fatalf("inbox = %v, want %v", got, []string{newer.ID, older.ID})
	}
	for _, person := range []string{f.owner, f.teacher, f.student} {
		if got := f.inbox(person); len(got) != 0 {
			t.Fatalf("someone else sees %v", got)
		}
	}
}

// Only the current owner's latest request describes a circle to settle.
func TestOwnedCircleTransfers_LeavesOutFinishedHistory(t *testing.T) {
	ctx := context.Background()
	f := newTransferFixture(t)
	request := f.ask(f.teacher)
	if _, err := f.service.AcceptOwnershipTransfer(ctx, f.teacher, request.ID); err != nil {
		t.Fatal(err)
	}
	expectNone := func(owner string) {
		t.Helper()
		if sent, err := f.repo.OwnedCircleTransfers(ctx, owner); err != nil || len(sent) != 0 {
			t.Fatalf("requests to settle = %+v, %v, want none", sent, err)
		}
	}
	expectNone(f.owner)
	expectNone(f.teacher)
	// The circle returns to its first owner, who has asked nobody since.
	f.Exec(`UPDATE circles SET teacher_id=$1::uuid`, f.owner)
	expectNone(f.owner)
	// An erased person must not be named again (FR-056).
	refused := f.ask(f.supervisor)
	if err := f.service.RefuseOwnershipTransfer(ctx, f.supervisor, refused.ID); err != nil {
		t.Fatal(err)
	}
	f.Exec(`UPDATE users SET deleted_at=NOW(), erase_after=NOW(), erased_at=NOW() WHERE id=$1::uuid`, f.supervisor)
	expectNone(f.owner)
}

func TestOwnershipTransfer_NoticesAreGeneric(t *testing.T) {
	ctx := context.Background()
	f := newTransferFixture(t)
	refused := f.ask(f.supervisor)
	if err := f.service.RefuseOwnershipTransfer(ctx, f.supervisor, refused.ID); err != nil {
		t.Fatal(err)
	}
	accepted := f.ask(f.teacher)
	if _, err := f.service.AcceptOwnershipTransfer(ctx, f.teacher, accepted.ID); err != nil {
		t.Fatal(err)
	}
	// The same words for both answers, and no circle, person, or closure.
	want := strings.Join([]string{
		"ownership_transfer_requested|" + f.supervisor + "|ownership_transfer|" + refused.ID + "|New circle request|Open it to read and answer.",
		"ownership_transfer_decided|" + f.owner + "|ownership_transfer|" + refused.ID + "|Answer to your request|Open it for details.",
		"ownership_transfer_requested|" + f.teacher + "|ownership_transfer|" + accepted.ID + "|New circle request|Open it to read and answer.",
		"ownership_transfer_decided|" + f.owner + "|ownership_transfer|" + accepted.ID + "|Answer to your request|Open it for details.",
	}, "\n")
	if got := f.text(`SELECT string_agg(concat_ws('|', type, user_id, source_ref_type, source_ref_id, title, body), E'\n' ORDER BY created_at) FROM notifications`); got != want {
		t.Fatalf("notices:\n%s\nwant:\n%s", got, want)
	}
}

// pushProbe counts pushes. Every device keeps its token.
type pushProbe struct{ sent int }

func (p *pushProbe) Send(context.Context, notifications.PushMessage) error { p.sent++; return nil }

func (*pushProbe) DeleteDeviceToken(context.Context, string, string) error { return nil }

// The notices ignore preferences, but not quiet hours (FR-039).
func TestOwnershipTransfer_NoticesRespectQuietHours(t *testing.T) {
	ctx := context.Background()
	for _, tc := range []struct {
		notice    notifications.EventType
		recipient func(*transferFixture) string
		answer    bool
	}{
		{notifications.EventOwnershipTransferRequested, func(f *transferFixture) string { return f.supervisor }, false},
		{notifications.EventOwnershipTransferDecided, func(f *transferFixture) string { return f.owner }, true},
	} {
		for _, quiet := range []bool{true, false} {
			t.Run(fmt.Sprintf("%s quiet=%t", tc.notice, quiet), func(t *testing.T) {
				f := newTransferFixture(t)
				recipient, now := tc.recipient(f), time.Now().UTC()
				f.Exec(`INSERT INTO device_tokens (user_id, token, platform) VALUES ($1::uuid, 'phone', 'android')`, recipient)
				request := f.ask(f.supervisor)
				if tc.answer {
					if err := f.service.RefuseOwnershipTransfer(ctx, f.supervisor, request.ID); err != nil {
						t.Fatal(err)
					}
				}
				f.Exec(`DELETE FROM notifications WHERE type <> $1`, tc.notice)
				f.Exec(`UPDATE profiles SET timezone = 'UTC' WHERE user_id = $1::uuid`, recipient)
				notices := notifications.NewRepository(f.Pool)
				if err := notices.UpdatePreferences(ctx, recipient, nil, &notifications.QuietHoursUpdate{
					Enabled: quiet, StartLocal: now.Add(-time.Hour).Format("15:04"), EndLocal: now.Add(time.Hour).Format("15:04"),
				}); err != nil {
					t.Fatal(err)
				}
				probe := &pushProbe{}
				dispatcher := notifications.NewDispatcher(notices, probe, probe, nil, nil, nil)
				if err := dispatcher.DispatchDue(ctx, 10); err != nil {
					t.Fatal(err)
				}
				wantSent, wantState := 1, "accepted_by_provider"
				if quiet {
					wantSent, wantState = 0, "suppressed_quiet_hours"
				}
				if state := f.text(`SELECT delivery_state FROM notifications`); probe.sent != wantSent || state != wantState {
					t.Fatalf("pushes = %d, state = %s, want %d and %s", probe.sent, state, wantSent, wantState)
				}
			})
		}
	}
}

func TestOwnershipTransfer_NothingHappensWithoutItsNotice(t *testing.T) {
	ctx := context.Background()
	f := newTransferFixture(t)
	waiting := f.ask(f.teacher)
	f.Exec(`CREATE FUNCTION fail_notice() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'fail'; END $$`)
	f.Exec(`CREATE TRIGGER fail_notice BEFORE INSERT ON notifications FOR EACH ROW EXECUTE FUNCTION fail_notice()`)
	second := f.Circle("Al-Fajr", f.owner)
	f.Join(second, f.teacher, "teacher")
	before := f.world()
	if _, err := f.service.AcceptOwnershipTransfer(ctx, f.teacher, waiting.ID); err == nil {
		t.Error("accepted without a notice")
	}
	if err := f.service.RefuseOwnershipTransfer(ctx, f.teacher, waiting.ID); err == nil {
		t.Error("refused without a notice")
	}
	if _, err := f.service.CreateOwnershipTransfer(ctx, f.owner, second, f.teacher); err == nil {
		t.Error("asked without a notice")
	}
	if after := f.world(); after != before || len(f.audit.events) != 0 {
		t.Errorf("a failed step changed something\nbefore: %s\nafter: %s\naudit: %+v", before, after, f.audit.events)
	}
}

func TestOwnershipTransfer_PushOnlyWhileTheRequestIsValid(t *testing.T) {
	ctx := context.Background()
	f := newTransferFixture(t)
	request := f.ask(f.supervisor)
	check := func(person string, want bool) {
		t.Helper()
		got, err := f.repo.OwnershipTransferEligibilityRecheck(ctx, notifications.DispatchIntent{
			Type: notifications.EventOwnershipTransferRequested, UserID: uuid.MustParse(person),
			SourceRef: notifications.SourceRef{Type: notifications.SourceOwnershipTransfer, ID: uuid.MustParse(request.ID)},
		})
		if err != nil || got != want {
			t.Fatalf("eligible = %v, %v, want %v", got, err, want)
		}
	}
	check(f.supervisor, true)
	check(f.teacher, false)
	if err := f.service.CancelOwnershipTransfer(ctx, f.owner, f.circle); err != nil {
		t.Fatal(err)
	}
	check(f.supervisor, false)
}

// Demoting or removing the owner hands the circle to another teacher, which is
// an ownership change too (FR-043).
func TestOwnershipChange_BySuccessionIsAudited(t *testing.T) {
	ctx := context.Background()
	for name, change := range map[string]func(*transferFixture) error{
		"demoted": func(f *transferFixture) error {
			_, err := f.service.AssignRole(ctx, f.supervisor, f.circle, f.owner, "supervisor")
			return err
		},
		"removed": func(f *transferFixture) error { return f.service.RemoveMember(ctx, f.teacher, f.circle, f.owner) },
	} {
		t.Run(name, func(t *testing.T) {
			f := newTransferFixture(t)
			if err := change(f); err != nil {
				t.Fatal(err)
			}
			f.expectOwner(f.teacher)
			changes := f.audit.ownershipChanges()
			if len(changes) != 1 || changes[0].TargetUser != f.teacher || changes[0].Metadata["previous_owner_id"] != f.owner {
				t.Fatalf("ownership changes = %+v", changes)
			}
		})
	}
	f := newTransferFixture(t)
	if err := f.service.RemoveMember(ctx, f.owner, f.circle, f.teacher); err != nil {
		t.Fatal(err)
	}
	if changes := f.audit.ownershipChanges(); len(changes) != 0 {
		t.Fatalf("removing another teacher reported %+v", changes)
	}
}
