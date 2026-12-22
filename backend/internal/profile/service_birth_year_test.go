package profile

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// birthYearNow is 2026 in UTC, so 2013 is the last accepted birth year (OQ-069).
var birthYearNow = time.Date(2026, 12, 31, 23, 0, 0, 0, time.UTC)

func intPtr(value int) *int { return &value }

func birthYearService(record Record) (*Service, *stubStore) {
	store := &stubStore{record: record}
	svc := NewService(store)
	svc.nowFn = func() time.Time { return birthYearNow }
	return svc, store
}

func newSignUpRecord() Record {
	return Record{Profile: auth.UserProfile{ID: "11111111-1111-1111-1111-111111111111", PreferredLanguage: "ar"}}
}

func TestServiceUpdateMe_SignUpRequiresBirthYear(t *testing.T) {
	t.Parallel()
	svc, store := birthYearService(newSignUpRecord())

	_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG")})

	var validationErr *ValidationError
	if !errors.As(err, &validationErr) || validationErr.Fields[httpconst.FieldBirthYear] != httpconst.ErrorMessageBirthYearRequired {
		t.Fatalf("err = %v, want birth_year required", err)
	}
	if store.upsertCalls != 0 {
		t.Fatalf("writes = %d, want none", store.upsertCalls)
	}
}

func TestServiceUpdateMe_BirthYearMustBeAPlausibleYear(t *testing.T) {
	t.Parallel()
	for _, year := range []int{0, 1899, 2027} {
		svc, store := birthYearService(completedRecord())
		_, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{BirthYear: intPtr(year)})
		var validationErr *ValidationError
		if !errors.As(err, &validationErr) || validationErr.Fields[httpconst.FieldBirthYear] != httpconst.ErrorMessageBirthYearInvalid {
			t.Fatalf("year %d: err = %v, want birth_year invalid", year, err)
		}
		if store.upsertCalls != 0 {
			t.Fatalf("year %d: writes = %d, want none", year, store.upsertCalls)
		}
	}
}

// Under 13 is refused before anything is stored, at sign-up and when a
// completed account changes its birth year, even if other fields are also wrong.
func TestServiceUpdateMe_RefusesUnderThirteen(t *testing.T) {
	t.Parallel()
	for _, tc := range []struct {
		name    string
		record  Record
		request UpdateProfileRequest
	}{
		{name: "sign-up", record: newSignUpRecord(), request: UpdateProfileRequest{FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG"), BirthYear: intPtr(2014)}},
		{name: "sign-up with another error", record: newSignUpRecord(), request: UpdateProfileRequest{FullName: strPtr("A"), BirthYear: intPtr(2026)}},
		{name: "existing account", record: completedRecord(), request: UpdateProfileRequest{BirthYear: intPtr(2014)}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			svc, store := birthYearService(tc.record)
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

func TestServiceUpdateMe_StoresBirthYearFromThirteen(t *testing.T) {
	t.Parallel()
	svc, store := birthYearService(newSignUpRecord())
	updated, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{
		FullName: strPtr("Ali Mahmoud"), Country: strPtr("EG"), BirthYear: intPtr(2013),
	})
	if err != nil {
		t.Fatalf("sign-up at 13: %v", err)
	}
	if store.lastUpsert.BirthYear == nil || *store.lastUpsert.BirthYear != 2013 || updated.BirthYear == nil || *updated.BirthYear != 2013 {
		t.Fatalf("stored %v, returned %v, want 2013", store.lastUpsert.BirthYear, updated.BirthYear)
	}
	if store.lastUpsert.CompletedAt == nil {
		t.Fatal("sign-up did not complete the profile")
	}
}

// Only sign-up requires the birth year; a completed account edits other
// fields without it, and may change it under the same rule.
func TestServiceUpdateMe_ExistingAccountNeedsNoBirthYearForOtherEdits(t *testing.T) {
	t.Parallel()
	svc, store := birthYearService(completedRecord())
	if _, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{Bio: strPtr("Student")}); err != nil {
		t.Fatalf("edit without birth year: %v", err)
	}
	if _, err := svc.UpdateMe(context.Background(), store.record.Profile.ID, UpdateProfileRequest{BirthYear: intPtr(1990)}); err != nil {
		t.Fatalf("add birth year: %v", err)
	}
	if store.lastUpsert.BirthYear == nil || *store.lastUpsert.BirthYear != 1990 || store.lastUpsert.FullName != nil {
		t.Fatalf("update = %+v, want only the birth year", store.lastUpsert)
	}
}
