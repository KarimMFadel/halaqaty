package attendance

import (
	"errors"
	"fmt"
	"reflect"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestDecideExcuse(t *testing.T) {
	finalized := func(effective Status) *excuseAttendance {
		return &excuseAttendance{effective: effective, beforeExcused: StatusLate}
	}
	for _, tc := range []struct {
		name              string
		current, decision ExcuseStatus
		attendance        *excuseAttendance
		effect            *excuseEffect
		settled           bool
	}{
		{name: "approve before finalization", current: ExcusePending, decision: ExcuseApproved},
		{name: "approve an absence", current: ExcusePending, decision: ExcuseApproved, attendance: finalized(StatusAbsent), effect: &excuseEffect{from: StatusAbsent, to: StatusExcused, reason: "excuse_approved"}},
		{name: "approve a late arrival", current: ExcusePending, decision: ExcuseApproved, attendance: finalized(StatusLate)},
		{name: "reject a pending request", current: ExcusePending, decision: ExcuseRejected, attendance: finalized(StatusAbsent)},
		{name: "reject a pending request already marked excused", current: ExcusePending, decision: ExcuseRejected, attendance: finalized(StatusExcused)},
		{name: "withdraw an approval", current: ExcuseApproved, decision: ExcuseRejected, attendance: finalized(StatusExcused), effect: &excuseEffect{from: StatusExcused, to: StatusLate, reason: "excuse_withdrawn"}},
		{name: "withdraw after a direct correction", current: ExcuseApproved, decision: ExcuseRejected, attendance: finalized(StatusPresent)},
		{name: "repeat an approval", current: ExcuseApproved, decision: ExcuseApproved, attendance: finalized(StatusExcused), settled: true},
		{name: "repeat an approval before finalization", current: ExcuseApproved, decision: ExcuseApproved, settled: true},
		{name: "approve again after a correction to absent", current: ExcuseApproved, decision: ExcuseApproved, attendance: finalized(StatusAbsent), effect: &excuseEffect{from: StatusAbsent, to: StatusExcused, reason: "excuse_approved"}},
		{name: "repeat a rejection", current: ExcuseRejected, decision: ExcuseRejected, attendance: finalized(StatusExcused), settled: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			effect, settled := decideExcuse(tc.current, tc.decision, tc.attendance)
			if !reflect.DeepEqual(effect, tc.effect) || settled != tc.settled {
				t.Fatalf("decision = %+v, settled %t, want %+v, %t", effect, settled, tc.effect, tc.settled)
			}
		})
	}
}

func TestRetryDeadlock_RunsAgainOnlyOnceAndOnlyForDeadlocks(t *testing.T) {
	deadlock := fmt.Errorf("lock session: %w", &pgconn.PgError{Code: "40P01"})
	other := &pgconn.PgError{Code: "23505"}
	for _, tc := range []struct {
		name     string
		failures []error
		runs     int
		err      error
	}{
		{"success", nil, 1, nil},
		{"one deadlock", []error{deadlock}, 2, nil},
		{"two deadlocks", []error{deadlock, deadlock}, 2, deadlock},
		{"another failure", []error{other}, 1, other},
	} {
		t.Run(tc.name, func(t *testing.T) {
			runs := 0
			_, err := retryDeadlock(func() (int, error) {
				runs++
				if runs <= len(tc.failures) {
					return 0, tc.failures[runs-1]
				}
				return 0, nil
			})
			if runs != tc.runs || !errors.Is(err, tc.err) {
				t.Fatalf("ran %d times with %v, want %d with %v", runs, err, tc.runs, tc.err)
			}
		})
	}
}

func TestExcuseCursor(t *testing.T) {
	want := ExcuseCursor{SubmittedAt: time.Date(2035, 1, 1, 8, 30, 0, 123456000, time.UTC), ID: "00000000-0000-0000-0000-0000000000a1"}
	if got, err := ParseExcuseCursor(want.String()); err != nil || got != want {
		t.Fatalf("cursor round trip = %+v, %v", got, err)
	}
	// "!", "no separator", "x|<uuid>", and an instant with a bad ID.
	for _, token := range []string{"!", "bm8gc2VwYXJhdG9y", "eHwwMDAwMDAwMC0wMDAwLTAwMDAtMDAwMC0wMDAwMDAwMDAwYTE", "MjAzNS0wMS0wMVQwMDowMDowMFp8eA"} {
		if _, err := ParseExcuseCursor(token); err == nil {
			t.Errorf("cursor %q was accepted", token)
		}
	}
}
