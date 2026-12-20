package queue

import "unicode/utf8"

// maxNoteLength is the teacher-notes / progress-notes character bound
// (varchar(500)).
const maxNoteLength = 500

// maxIdempotencyKeyLength is the client Idempotency-Key character bound
// (varchar(128)).
const maxIdempotencyKeyLength = 128

// validationError builds a validation-class QueueError with a safe message
// that echoes no client input.
func validationError(message string) error {
	return &QueueError{Code: QueueErrorCodeValidation, Message: message}
}

// Validate reports whether s holds one of the five closed entry-status
// values; any other value is a validation error.
func (s EntryStatus) Validate() error {
	switch s {
	case EntryStatusWaiting, EntryStatusReciting, EntryStatusCompleted, EntryStatusSkipped, EntryStatusOptedOut:
		return nil
	default:
		return validationError("invalid entry status")
	}
}

// Validate reports whether l holds one of the three closed round-lifecycle
// values; any other value is a validation error.
func (l RoundLifecycle) Validate() error {
	switch l {
	case RoundLifecyclePrepared, RoundLifecycleActive, RoundLifecycleFinalized:
		return nil
	default:
		return validationError("invalid round lifecycle")
	}
}

// Validate reports whether t holds one of the four closed round-type values;
// any other value is a validation error.
func (t RoundType) Validate() error {
	switch t {
	case RoundTypeNewMemorization, RoundTypeRevision, RoundTypeOldRevision, RoundTypeTest:
		return nil
	default:
		return validationError("invalid round type")
	}
}

// Validate reports whether g holds one of the five closed ADR-013 grade
// values; any other value is a validation error.
func (g Grade) Validate() error {
	switch g {
	case GradeExcellent, GradeGood, GradeAcceptable, GradeNeedsReview, GradeRepeat:
		return nil
	default:
		return validationError("invalid grade")
	}
}

// Validate reports whether p holds one of the two closed population-policy
// values; any other value is a validation error.
func (p PopulationPolicy) Validate() error {
	switch p {
	case PopulationPolicyPresentAtActivation, PopulationPolicyAllActiveStudents:
		return nil
	default:
		return validationError("invalid population policy")
	}
}

// Validate reports whether p holds one of the two closed finalization-policy
// values; any other value is a validation error.
func (p FinalizationPolicy) Validate() error {
	switch p {
	case FinalizationPolicyMarkUnfinishedSkipped, FinalizationPolicyPreserveLastState:
		return nil
	default:
		return validationError("invalid finalization policy")
	}
}

// Validate reports whether p holds one of the two closed opt-out-policy
// values; any other value is a validation error.
func (p OptOutPolicy) Validate() error {
	switch p {
	case OptOutPolicyApprovalRequired, OptOutPolicyAutoApprove:
		return nil
	default:
		return validationError("invalid opt-out policy")
	}
}

// Validate reports whether v holds one of the two closed grade-visibility
// values; any other value is a validation error.
func (v GradeVisibility) Validate() error {
	switch v {
	case GradeVisibilityManagersAndStudent, GradeVisibilityAllParticipants:
		return nil
	default:
		return validationError("invalid grade visibility")
	}
}

// Validate reports whether c holds one of the three closed grade-correction
// values; any other value is a validation error.
func (c GradeCorrection) Validate() error {
	switch c {
	case GradeCorrectionAuditedAnyTime, GradeCorrectionBeforeRoundFinalization, GradeCorrectionImmutable:
		return nil
	default:
		return validationError("invalid grade correction policy")
	}
}

// Validate reports whether s holds one of the three closed opt-out-request
// statuses; any other value is a validation error.
func (s OptOutRequestStatus) Validate() error {
	switch s {
	case OptOutRequestStatusPending, OptOutRequestStatusApproved, OptOutRequestStatusDeclined:
		return nil
	default:
		return validationError("invalid opt-out request status")
	}
}

// Validate reports whether the range starts and ends inside its own Surahs and
// does not end before it starts.
func (r QuranRange) Validate() error {
	r = r.normalized()
	if r.SurahID < 1 || r.SurahID > MaxSurahID {
		return validationError("surah id outside 1..114")
	}
	if r.FromAyah < 1 {
		return validationError("from_ayah below 1")
	}
	if r.ToSurahID == nil {
		if r.FromAyah > r.ToAyah {
			return validationError("from_ayah above to_ayah")
		}
		return validateAyah(r.SurahID, r.ToAyah)
	}
	if *r.ToSurahID < r.SurahID || *r.ToSurahID > MaxSurahID {
		return validationError("to_surah_id before surah_id or above 114")
	}
	if err := validateAyah(r.SurahID, r.FromAyah); err != nil {
		return err
	}
	return validateAyah(*r.ToSurahID, r.ToAyah)
}

func validateAyah(surahID, ayah int) error {
	if ayah < 1 || ayah > ayahCount(surahID) {
		return validationError("ayah outside its surah")
	}
	return nil
}

// ayahCount mirrors quran_surahs.ayah_count; it is 0 for an unknown Surah.
func ayahCount(surahID int) int {
	counts := [...]int{0, 7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128, 111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73, 54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60, 49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52, 44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19, 26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3, 6, 3, 5, 4, 5, 6}
	if surahID < 1 || surahID >= len(counts) {
		return 0
	}
	return counts[surahID]
}

// ValidateNoteLength checks a teacher or progress note against the
// 500-character bound; characters are counted, not bytes, so Arabic notes
// are measured correctly.
func ValidateNoteLength(note string) error {
	if utf8.RuneCountInString(note) > maxNoteLength {
		return validationError("note above 500 characters")
	}
	return nil
}

// ValidateExpectedVersion checks an optimistic-concurrency expected version;
// only positive versions are valid.
func ValidateExpectedVersion(version int64) error {
	if version < 1 {
		return validationError("expected version below 1")
	}
	return nil
}

// ValidateIdempotencyKey checks a client Idempotency-Key against the
// 1..128-character bound.
func ValidateIdempotencyKey(key string) error {
	if n := utf8.RuneCountInString(key); n < 1 || n > maxIdempotencyKeyLength {
		return validationError("idempotency key outside 1..128 characters")
	}
	return nil
}
