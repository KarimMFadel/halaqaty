package queue

import (
	"errors"
	"slices"
	"strings"
	"testing"
)

// assertValidationError fails the test when err is not a validation-class
// QueueError; it is the shared assertion for every invalid-case table row.
func assertValidationError(t *testing.T, err error) {
	t.Helper()
	var qe *QueueError
	if !errors.As(err, &qe) {
		t.Fatalf("got error %v (%T), want *QueueError", err, err)
	}
	if qe.Code != QueueErrorCodeValidation {
		t.Fatalf("got QueueError code %q, want %q", qe.Code, QueueErrorCodeValidation)
	}
}

// TestClosedEnums checks every closed enum: each data-model value is accepted
// and anything else is rejected as a validation-class QueueError.
func TestClosedEnums(t *testing.T) {
	tests := []struct {
		name     string
		validate func(string) error
		valid    []string
		invalid  []string
	}{
		{
			name:     "entry status",
			validate: func(s string) error { return EntryStatus(s).Validate() },
			valid:    []string{"waiting", "reciting", "completed", "skipped", "opted_out"},
			invalid:  []string{"", "Waiting", "waiting ", "done", "paused", "optedout"},
		},
		{
			name:     "round lifecycle",
			validate: func(s string) error { return RoundLifecycle(s).Validate() },
			valid:    []string{"prepared", "active", "finalized"},
			invalid:  []string{"", "Preparing", "closed", "archived", "cancelled"},
		},
		{
			name:     "round type",
			validate: func(s string) error { return RoundType(s).Validate() },
			valid:    []string{"new_memorization", "revision", "old_revision", "test"},
			invalid:  []string{"", "new memorization", "New_Memorization", "quiz", "talaqi"},
		},
		{
			name:     "grade",
			validate: func(s string) error { return Grade(s).Validate() },
			valid:    []string{"excellent", "good", "acceptable", "needs_review", "repeat"},
			invalid:  []string{"", "Excellent", "needs review", "fail", "pass", "meh"},
		},
		{
			name:     "population policy",
			validate: func(s string) error { return PopulationPolicy(s).Validate() },
			valid:    []string{"present_at_activation", "all_active_students"},
			invalid:  []string{"", "present", "all_students", "everyone", "present_at_start"},
		},
		{
			name:     "finalization policy",
			validate: func(s string) error { return FinalizationPolicy(s).Validate() },
			valid:    []string{"mark_unfinished_skipped", "preserve_last_state"},
			invalid:  []string{"", "mark_skipped", "preserve", "skip_unfinished"},
		},
		{
			name:     "opt-out policy",
			validate: func(s string) error { return OptOutPolicy(s).Validate() },
			valid:    []string{"approval_required", "auto_approve"},
			invalid:  []string{"", "approval", "auto", "always_allow", "manual"},
		},
		{
			name:     "grade visibility",
			validate: func(s string) error { return GradeVisibility(s).Validate() },
			valid:    []string{"managers_and_student", "all_participants"},
			invalid:  []string{"", "managers_only", "managers", "everyone", "student_only", "public"},
		},
		{
			name:     "grade correction",
			validate: func(s string) error { return GradeCorrection(s).Validate() },
			valid:    []string{"audited_any_time", "before_round_finalization", "immutable"},
			invalid:  []string{"", "any_time", "frozen", "before_finalization", "locked"},
		},
		{
			name:     "opt-out request status",
			validate: func(s string) error { return OptOutRequestStatus(s).Validate() },
			valid:    []string{"pending", "approved", "declined"},
			invalid:  []string{"", "Pending", "rejected", "cancelled", "withdrawn"},
		},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			for _, v := range tt.valid {
				if err := tt.validate(v); err != nil {
					t.Errorf("valid value %q rejected: %v", v, err)
				}
			}
			for _, v := range tt.invalid {
				err := tt.validate(v)
				if err == nil {
					t.Errorf("invalid value %q accepted", v)
					continue
				}
				assertValidationError(t, err)
			}
		})
	}
}

// TestCanTransitionEntry walks the full 5×5 entry-status matrix: exactly the
// six legal data-model transitions return true; every other pair — including
// all terminal→x and self transitions — returns false.
func TestCanTransitionEntry(t *testing.T) {
	legal := map[EntryStatus][]EntryStatus{
		EntryStatusWaiting:  {EntryStatusReciting, EntryStatusSkipped, EntryStatusOptedOut},
		EntryStatusReciting: {EntryStatusCompleted, EntryStatusSkipped, EntryStatusOptedOut},
	}
	all := []EntryStatus{
		EntryStatusWaiting,
		EntryStatusReciting,
		EntryStatusCompleted,
		EntryStatusSkipped,
		EntryStatusOptedOut,
	}
	for _, from := range all {
		for _, to := range all {
			want := slices.Contains(legal[from], to)
			if got := CanTransitionEntry(from, to); got != want {
				t.Errorf("CanTransitionEntry(%s, %s) = %v, want %v", from, to, got, want)
			}
		}
	}
}

// TestQuranRangeValidate checks each end against its own Surah's Ayah count.
func TestQuranRangeValidate(t *testing.T) {
	end := func(surahID int) *int { return &surahID }
	tests := []struct {
		name    string
		in      QuranRange
		wantErr bool
	}{
		{name: "full surah Al-Fatiha", in: QuranRange{SurahID: 1, FromAyah: 1, ToAyah: 7}},
		{name: "single ayah", in: QuranRange{SurahID: 36, FromAyah: 1, ToAyah: 1}},
		{name: "last surah full", in: QuranRange{SurahID: 114, FromAyah: 1, ToAyah: 6}},
		{name: "mid-range band", in: QuranRange{SurahID: 2, FromAyah: 50, ToAyah: 60}},
		{name: "surah id zero", in: QuranRange{SurahID: 0, FromAyah: 1, ToAyah: 1}, wantErr: true},
		{name: "surah id above 114", in: QuranRange{SurahID: 115, FromAyah: 1, ToAyah: 1}, wantErr: true},
		{name: "negative surah id", in: QuranRange{SurahID: -3, FromAyah: 1, ToAyah: 1}, wantErr: true},
		{name: "from below one", in: QuranRange{SurahID: 1, FromAyah: 0, ToAyah: 3}, wantErr: true},
		{name: "negative from", in: QuranRange{SurahID: 1, FromAyah: -2, ToAyah: 3}, wantErr: true},
		{name: "from above to", in: QuranRange{SurahID: 1, FromAyah: 5, ToAyah: 4}, wantErr: true},
		{name: "to above count", in: QuranRange{SurahID: 1, FromAyah: 1, ToAyah: 8}, wantErr: true},

		{name: "whole Quran", in: QuranRange{SurahID: 1, FromAyah: 1, ToSurahID: end(114), ToAyah: 6}},
		{name: "end ayah below start ayah", in: QuranRange{SurahID: 78, FromAyah: 30, ToSurahID: end(79), ToAyah: 20}},
		{name: "last ayah to first ayah", in: QuranRange{SurahID: 78, FromAyah: 40, ToSurahID: end(79), ToAyah: 1}},
		{name: "same surah twice", in: QuranRange{SurahID: 1, FromAyah: 1, ToSurahID: end(1), ToAyah: 7}},
		{name: "same surah twice, from above to", in: QuranRange{SurahID: 1, FromAyah: 5, ToSurahID: end(1), ToAyah: 4}, wantErr: true},
		{name: "start beyond its surah", in: QuranRange{SurahID: 78, FromAyah: 41, ToSurahID: end(79), ToAyah: 5}, wantErr: true},
		{name: "end beyond its surah", in: QuranRange{SurahID: 2, FromAyah: 1, ToSurahID: end(3), ToAyah: 286}, wantErr: true},
		{name: "end ayah zero", in: QuranRange{SurahID: 78, FromAyah: 1, ToSurahID: end(79), ToAyah: 0}, wantErr: true},
		{name: "end surah before start", in: QuranRange{SurahID: 79, FromAyah: 1, ToSurahID: end(78), ToAyah: 5}, wantErr: true},
		{name: "end surah zero", in: QuranRange{SurahID: 79, FromAyah: 1, ToSurahID: end(0), ToAyah: 5}, wantErr: true},
		{name: "end surah above 114", in: QuranRange{SurahID: 79, FromAyah: 1, ToSurahID: end(115), ToAyah: 1}, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := tt.in.Validate()
			if !tt.wantErr {
				if err != nil {
					t.Fatalf("valid range rejected: %v", err)
				}
				return
			}
			if err == nil {
				t.Fatal("invalid range accepted")
			}
			assertValidationError(t, err)
		})
	}
}

// TestValidateNoteLength covers the ≤ 500-character note bound; characters
// are counted, not bytes, so 500 Arabic characters (1500 bytes) stay valid.
func TestValidateNoteLength(t *testing.T) {
	tests := []struct {
		name    string
		note    string
		wantErr bool
	}{
		{name: "empty note", note: ""},
		{name: "500 ascii characters", note: strings.Repeat("a", 500)},
		{name: "500 arabic characters", note: strings.Repeat("م", 500)},
		{name: "501 ascii characters", note: strings.Repeat("a", 501), wantErr: true},
		{name: "501 arabic characters", note: strings.Repeat("م", 501), wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := ValidateNoteLength(tt.note)
			if !tt.wantErr {
				if err != nil {
					t.Fatalf("valid note rejected: %v", err)
				}
				return
			}
			if err == nil {
				t.Fatal("invalid note accepted")
			}
			assertValidationError(t, err)
		})
	}
}

// TestValidateExpectedVersion covers the optimistic-concurrency guard: only
// positive expected versions are valid; zero and negative are rejected.
func TestValidateExpectedVersion(t *testing.T) {
	tests := []struct {
		name    string
		version int64
		wantErr bool
	}{
		{name: "first version", version: 1},
		{name: "later version", version: 42},
		{name: "zero version", version: 0, wantErr: true},
		{name: "negative version", version: -1, wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := ValidateExpectedVersion(tt.version)
			if !tt.wantErr {
				if err != nil {
					t.Fatalf("valid version rejected: %v", err)
				}
				return
			}
			if err == nil {
				t.Fatal("invalid version accepted")
			}
			assertValidationError(t, err)
		})
	}
}

// TestValidateIdempotencyKey covers the client Idempotency-Key bound of
// 1..128 characters: empty and 129-character keys are rejected.
func TestValidateIdempotencyKey(t *testing.T) {
	tests := []struct {
		name    string
		key     string
		wantErr bool
	}{
		{name: "single character", key: "k"},
		{name: "128 characters", key: strings.Repeat("k", 128)},
		{name: "empty key", key: "", wantErr: true},
		{name: "129 characters", key: strings.Repeat("k", 129), wantErr: true},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			err := ValidateIdempotencyKey(tt.key)
			if !tt.wantErr {
				if err != nil {
					t.Fatalf("valid key rejected: %v", err)
				}
				return
			}
			if err == nil {
				t.Fatal("invalid key accepted")
			}
			assertValidationError(t, err)
		})
	}
}
