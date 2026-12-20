package attendance

import (
	"errors"
	"fmt"
	"reflect"
	"strings"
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

// The app applies the same rule: see excuse_reason_test.dart.
func TestNormalizeExcuseReason(t *testing.T) {
	for _, tc := range []struct{ name, reason, want string }{
		{"surrounding spaces", " \u00a0Ill\n", "Ill"},
		{"one letter", "ع", "ع"},
		{"digits only", "39", "39"},
		{"punctuation only", "؟", "؟"},
		{"a zero width non-joiner inside a word", "می\u200cروم", "می\u200cروم"},
		{"Arabic marks", "مَرِضْتُ", "مَرِضْتُ"},
		{"a joined emoji", "👨\u200d👩\u200d👧", "👨\u200d👩\u200d👧"},
		{"an emoji with a variation selector", "❤\ufe0f", "❤\ufe0f"},
		{"a direction mark before text", "\u200fعذر", "\u200fعذر"},
		{"500 code points", strings.Repeat("😀", 500), strings.Repeat("😀", 500)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if got, err := normalizeExcuseReason(tc.reason); err != nil || got != tc.want {
				t.Fatalf("normalized = %+q, %v, want %+q", got, err, tc.want)
			}
		})
	}
	for _, tc := range []struct{ name, reason string }{
		{"empty", ""},
		{"spaces", " \t\n\u00a0\u3000"},
		{"zero width space", "\u200b"},
		{"direction mark", "\u200f"},
		{"word joiner", "\u2060"},
		{"byte order mark", "\ufeff"},
		{"joiners between spaces", "\u200d \u200c"},
		{"soft hyphen", "\u00ad"},
		{"variation selector", "\ufe0f"},
		{"Hangul filler", "\u3164"},
		{"blank Braille pattern", "\u2800"},
		{"null character", "a\x00b"},
		{"501 code points", strings.Repeat("😀", 501)},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var invalid *InvalidExcuseError
			if _, err := normalizeExcuseReason(tc.reason); !errors.As(err, &invalid) || invalid.Field != "reason" {
				t.Fatalf("error = %v, want an invalid reason", err)
			}
		})
	}
}
