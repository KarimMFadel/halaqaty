package profile

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// birthDateNow is 1 June 2026 in UTC, late in the day, so a birthday on
// 2013-06-01 is the first one accepted (OQ-069, exact to the day).
var birthDateNow = time.Date(2026, 6, 1, 23, 0, 0, 0, time.UTC)

func birthDateService(record Record, now time.Time) (*Service, *stubStore) {
	store := &stubStore{record: record}
	svc := NewService(store)
	svc.nowFn = func() time.Time { return now }
	return svc, store
}

func newSignUpRecord() Record {
	return Record{Profile: auth.UserProfile{ID: "11111111-1111-1111-1111-111111111111", PreferredLanguage: "ar"}}
}

func TestServiceUpdateMe_SignUpRequiresBirthDate(t *testing.T) {
	t.Parallel()
	svc, store := birthDateService(newSignUpRecord(), birthDateNow)

	_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG")})

	var validationErr *ValidationError
	if !errors.As(err, &validationErr) || validationErr.Fields[httpconst.FieldBirthDate] != httpconst.ErrorMessageBirthDateRequired {
		t.Fatalf("err = %v, want birth_date required", err)
	}
	if store.upsertCalls != 0 {
		t.Fatalf("writes = %d, want none", store.upsertCalls)
	}
}

func TestServiceUpdateMe_BirthDateMustBeARealPastDate(t *testing.T) {
	t.Parallel()
	for _, value := range []string{"", "2000", "2000-1-5", "01/05/2000", "2000-02-30", "2001-02-29", "1899-12-31", "2026-06-02", "2027-01-01"} {
		svc, store := birthDateService(completedRecord(), birthDateNow)
		_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{BirthDate: strPtr(value)})
		var validationErr *ValidationError
		if !errors.As(err, &validationErr) || validationErr.Fields[httpconst.FieldBirthDate] != httpconst.ErrorMessageBirthDateInvalid {
			t.Fatalf("%q: err = %v, want birth_date invalid", value, err)
		}
		if store.upsertCalls != 0 {
			t.Fatalf("%q: writes = %d, want none", value, store.upsertCalls)
		}
	}
}

// The age is exact to the day in UTC: the 13th birthday itself is accepted,
// the day before is not.
func TestServiceUpdateMe_ThirteenIsExactToTheDay(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		born    string
		now     time.Time
		allowed bool
	}{
		{born: "2013-06-01", now: birthDateNow, allowed: true},
		{born: "2013-06-02", now: birthDateNow, allowed: false},
		{born: "2013-06-01", now: time.Date(2026, 5, 31, 23, 59, 0, 0, time.UTC), allowed: false},
		{born: "2013-01-01", now: birthDateNow, allowed: true},
		{born: "2013-12-31", now: birthDateNow, allowed: false},
		// 29 February is reached on 1 March in a year without it.
		{born: "2012-02-29", now: time.Date(2025, 2, 28, 12, 0, 0, 0, time.UTC), allowed: false},
		{born: "2012-02-29", now: time.Date(2025, 3, 1, 0, 0, 0, 0, time.UTC), allowed: true},
		{born: "2000-02-29", now: time.Date(2013, 2, 28, 12, 0, 0, 0, time.UTC), allowed: false},
		// The day is the UTC day, whatever the server's own zone.
		{born: "2013-06-01", now: time.Date(2026, 6, 1, 1, 0, 0, 0, time.FixedZone("UTC+3", 3*3600)), allowed: false},
	} {
		svc, store := birthDateService(completedRecord(), tc.now)
		_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{BirthDate: strPtr(tc.born)})
		if tc.allowed && err != nil {
			t.Fatalf("born %s on %s: err = %v, want accepted", tc.born, tc.now, err)
		}
		if !tc.allowed && !errors.Is(err, ErrBelowMinimumAge) {
			t.Fatalf("born %s on %s: err = %v, want ErrBelowMinimumAge", tc.born, tc.now, err)
		}
	}
}

// Under 13 is refused before anything is stored, at sign-up and when a
// completed account changes its date of birth, even if other fields are also wrong.
func TestServiceUpdateMe_RefusesUnderThirteen(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		name    string
		record  Record
		request UpdateProfileRequest
	}{
		{name: "sign-up", record: newSignUpRecord(), request: UpdateProfileRequest{FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG"), BirthDate: strPtr("2013-06-02")}},
		{name: "sign-up with another error", record: newSignUpRecord(), request: UpdateProfileRequest{FullName: strPtr("A"), BirthDate: strPtr("2020-01-01")}},
		{name: "existing account", record: completedRecord(), request: UpdateProfileRequest{BirthDate: strPtr("2014-01-01")}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			svc, store := birthDateService(tc.record, birthDateNow)
			_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, tc.request)
			if !errors.Is(err, ErrBelowMinimumAge) {
				t.Fatalf("err = %v, want ErrBelowMinimumAge", err)
			}
			if store.upsertCalls != 0 {
				t.Fatalf("writes = %d, want none", store.upsertCalls)
			}
		})
	}
}

// Only the year of the date is stored and returned.
func TestServiceUpdateMe_StoresOnlyTheBirthYear(t *testing.T) {
	t.Parallel()
	svc, store := birthDateService(newSignUpRecord(), birthDateNow)
	updated, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{
		FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG"), BirthDate: strPtr("2013-06-01"),
	})
	if err != nil {
		t.Fatalf("sign-up on the 13th birthday: %v", err)
	}
	if store.lastUpsert.BirthYear == nil || *store.lastUpsert.BirthYear != 2013 || updated.BirthYear == nil || *updated.BirthYear != 2013 {
		t.Fatalf("stored %v, returned %v, want 2013", store.lastUpsert.BirthYear, updated.BirthYear)
	}
	if store.lastUpsert.CompletedAt == nil {
		t.Fatal("sign-up did not complete the profile")
	}
}

// Only sign-up requires the date of birth; a completed account edits other
// fields without it, and may change it under the same rule.
func TestServiceUpdateMe_ExistingAccountNeedsNoBirthDateForOtherEdits(t *testing.T) {
	t.Parallel()
	svc, store := birthDateService(completedRecord(), birthDateNow)
	if _, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{Bio: strPtr("Student")}); err != nil {
		t.Fatalf("edit without date of birth: %v", err)
	}
	if _, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{BirthDate: strPtr("1990-07-15")}); err != nil {
		t.Fatalf("add date of birth: %v", err)
	}
	if store.lastUpsert.BirthYear == nil || *store.lastUpsert.BirthYear != 1990 || store.lastUpsert.FullName != nil {
		t.Fatalf("update = %+v, want only the birth year", store.lastUpsert)
	}
}
