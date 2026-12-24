//go:build integration

package rbac_test

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

// newTakeoverFixture is the transfer circle archived, with its owner erased.
func newTakeoverFixture(t *testing.T) *transferFixture {
	t.Helper()
	f := newTransferFixture(t)
	f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
	f.eraseOwner()
	return f
}

func (f *transferFixture) eraseOwner() {
	f.t.Helper()
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day', erased_at = NOW(), email = NULL
		WHERE id = $1::uuid`, f.owner)
}

func (f *transferFixture) canTakeOver(person string) bool {
	f.t.Helper()
	circle, err := f.service.GetCircle(context.Background(), person, f.circle)
	if err != nil {
		f.t.Fatalf("GetCircle: %v", err)
	}
	return circle.CanTakeOver
}

// A supervisor of the archived circle takes it over: they become its owner and
// a teacher, the circle reopens, and every other current member is told
// (OQ-071, Karim 2026-12-23).
func TestTakeOverCircle_SupervisorBecomesOwnerAndCircleReopens(t *testing.T) {
	f := newTakeoverFixture(t)
	if !f.canTakeOver(f.supervisor) || !f.canTakeOver(f.teacher) || f.canTakeOver(f.student) {
		t.Fatal("can_take_over must be true for current staff only")
	}

	circle, err := f.service.TakeOverCircle(context.Background(), f.supervisor, f.circle)
	if err != nil {
		t.Fatalf("TakeOverCircle: %v", err)
	}
	if circle.IsArchived || circle.CanTakeOver {
		t.Fatalf("response = %+v, want an open circle", circle)
	}
	f.expectOwner(f.supervisor)
	f.expectRole(f.supervisor, rbac.RoleTeacher)
	if got := f.text(`SELECT is_archived::text FROM circles WHERE id = $1::uuid`, f.circle); got != "false" {
		t.Fatalf("is_archived = %s", got)
	}
	for person, want := range map[string]string{f.teacher: "1", f.student: "1", f.supervisor: "0", f.owner: "0"} {
		if got := f.text(`SELECT count(*)::text FROM notifications WHERE user_id = $1::uuid AND type = 'circle_reopened'`, person); got != want {
			t.Errorf("circle_reopened notices for %s = %s, want %s", person, got, want)
		}
	}
	if len(f.audit.events) != 1 || f.audit.events[0].Action != "circle.takeover" || f.audit.events[0].ActorUserID != f.supervisor ||
		f.audit.events[0].Metadata["previous_owner_id"] != f.owner {
		t.Fatalf("audit = %+v", f.audit.events)
	}
	if f.canTakeOver(f.teacher) {
		t.Fatal("an open circle still offers a takeover")
	}
}

// Staff closed the owner, so nobody waits for the erasure (OQ-080).
func TestTakeOverCircle_AtOnceWhenStaffClosedTheOwner(t *testing.T) {
	f := newTransferFixture(t)
	f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
	f.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, f.owner)
	if f.canTakeOver(f.teacher) {
		t.Fatal("the circle of an owner who only paused the account was offered")
	}
	f.Exec(`UPDATE users SET closed_by_staff_at = NOW() WHERE id = $1::uuid`, f.owner)
	if _, err := f.service.TakeOverCircle(context.Background(), f.teacher, f.circle); err != nil {
		t.Fatal(err)
	}
	f.expectOwner(f.teacher)
}

// The others who try later are told someone else took it over.
func TestTakeOverCircle_SecondTryIsRefused(t *testing.T) {
	f := newTakeoverFixture(t)
	if _, err := f.service.TakeOverCircle(context.Background(), f.teacher, f.circle); err != nil {
		t.Fatal(err)
	}
	if _, err := f.service.TakeOverCircle(context.Background(), f.supervisor, f.circle); !errors.Is(err, rbac.ErrTakeoverUnavailable) {
		t.Fatalf("second try = %v, want ErrTakeoverUnavailable", err)
	}
	f.expectOwner(f.teacher)
	f.expectRole(f.supervisor, rbac.RoleSupervisor)
}

// Two staff accept at the same moment: exactly one becomes the owner.
func TestTakeOverCircle_OneWinnerWhenTwoAcceptTogether(t *testing.T) {
	f := newTakeoverFixture(t)
	var wg sync.WaitGroup
	errs := make([]error, 2)
	for i, person := range []string{f.teacher, f.supervisor} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, errs[i] = f.service.TakeOverCircle(context.Background(), person, f.circle)
		}()
	}
	wg.Wait()
	won := 0
	for _, err := range errs {
		switch {
		case err == nil:
			won++
		case !errors.Is(err, rbac.ErrTakeoverUnavailable):
			t.Fatalf("unexpected error: %v", err)
		}
	}
	if won != 1 {
		t.Fatalf("winners = %d, errors = %v", won, errs)
	}
	if got := f.text(`SELECT count(*)::text FROM notifications WHERE type = 'circle_reopened'`); got != "2" {
		t.Fatalf("circle_reopened notices = %s, want 2 (one takeover)", got)
	}
}

// Only a current teacher or supervisor member may take over, never a student,
// an outsider or a closed account.
func TestTakeOverCircle_RefusesAnyoneButCurrentStaff(t *testing.T) {
	f := newTakeoverFixture(t)
	closed := f.User("Closed")
	f.Join(f.circle, closed, "teacher")
	f.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closed)
	former := f.User("Former")
	f.FormerStaff(f.circle, former, time.Now())
	for name, person := range map[string]string{"student": f.student, "outsider": f.outsider, "closed teacher": closed, "former teacher": former} {
		if _, err := f.service.TakeOverCircle(context.Background(), person, f.circle); !errors.Is(err, rbac.ErrForbidden) {
			t.Errorf("%s: err = %v, want ErrForbidden", name, err)
		}
	}
	f.expectOwner(f.owner)
}

// Nothing can be taken over while the owner can still return, or while the
// circle is open.
func TestTakeOverCircle_RefusesWhileTheOwnerIsNotErased(t *testing.T) {
	for name, setUp := range map[string]func(*transferFixture){
		"open circle, erased owner": func(f *transferFixture) { f.eraseOwner() },
		"archived, owner waiting for erasure": func(f *transferFixture) {
			f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
			f.Exec(`UPDATE users SET deleted_at = NOW(), erase_after = NOW() + INTERVAL '30 days' WHERE id = $1::uuid`, f.owner)
		},
		"archived by its open owner": func(f *transferFixture) {
			f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
		},
	} {
		t.Run(name, func(t *testing.T) {
			f := newTransferFixture(t)
			setUp(f)
			if f.canTakeOver(f.teacher) {
				t.Fatal("can_take_over is true")
			}
			if _, err := f.service.TakeOverCircle(context.Background(), f.teacher, f.circle); !errors.Is(err, rbac.ErrTakeoverUnavailable) {
				t.Fatalf("err = %v, want ErrTakeoverUnavailable", err)
			}
			f.expectOwner(f.owner)
		})
	}
}

// The circle limit is a guide: a person with 10 active circles may still take
// one over, and reopening it may take them to 11 (Karim, 2026-12-23).
func TestTakeOverCircle_MayGoPastTheCircleLimit(t *testing.T) {
	f := newTakeoverFixture(t)
	for i := range 10 {
		f.Join(f.Circle(fmt.Sprintf("Other %d", i), f.User(fmt.Sprintf("Owner %d", i))), f.teacher, "student")
	}
	if _, err := f.service.TakeOverCircle(context.Background(), f.teacher, f.circle); err != nil {
		t.Fatalf("TakeOverCircle: %v", err)
	}
	f.expectOwner(f.teacher)
}
