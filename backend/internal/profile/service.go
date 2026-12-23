package profile

import (
	"context"
	"errors"
	"fmt"
	"regexp"
	"slices"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

const (
	fullNameMinLen    = 2
	fullNameMaxLen    = 150
	displayNameMinLen = 2
	displayNameMaxLen = 100
	bioMaxLen         = 500
	phoneMaxLen       = 50
	// minimumAge is 13 for now (OQ-069, ADR-040).
	minimumAge   = 13
	birthYearMin = 1900
	// birthDateLayout is the only accepted birth_date format (YYYY-MM-DD).
	birthDateLayout = "2006-01-02"
)

// ErrBelowMinimumAge refuses a date of birth that makes the person younger
// than 13 on the current UTC day. Nothing of the request is stored.
var ErrBelowMinimumAge = errors.New("below the minimum age")

var countryCodePattern = regexp.MustCompile(`^[A-Za-z]{2}$`)
var profileLanguages = map[string]struct{}{"ar": {}, "en": {}}

// Store is the profile persistence contract.
type Store interface {
	GetByUserID(ctx context.Context, userID string) (Record, error)
	UpdateByUserID(ctx context.Context, in UpdateInput) error
}

// UpdateProfileRequest is the payload for PUT /auth/me.
type UpdateProfileRequest struct {
	FullName          *string `json:"full_name"`
	DisplayName       *string `json:"display_name"`
	Bio               *string `json:"bio"`
	Country           *string `json:"country"`
	PreferredLanguage *string `json:"preferred_language"`
	AvatarURL         *string `json:"avatar_url"`
	Phone             *string `json:"phone"`
	Timezone          *string `json:"timezone"`
	// BirthDate is checked for the minimum age and then dropped: only its year
	// is stored (ADR-040).
	BirthDate *string `json:"birth_date"`
}

// isLanguageOnly reports whether the request changes nothing but the language.
// That is a preference, not a profile completion (FR-012).
func (r UpdateProfileRequest) isLanguageOnly() bool {
	return r.PreferredLanguage != nil && r == UpdateProfileRequest{PreferredLanguage: r.PreferredLanguage}
}

// ValidationError carries field-level profile validation failures.
type ValidationError struct {
	Fields map[string]string
}

// Error returns a stable top-level validation message.
func (e *ValidationError) Error() string {
	return httpconst.ErrorMessageValidationFailed
}

// Service groups profile use cases.
type Service struct {
	store Store
	terms TermsStore
	audit auth.AuditLogger
	nowFn func() time.Time
}

// noopAuditLogger discards events when no audit logger is configured.
type noopAuditLogger struct{}

func (noopAuditLogger) Log(context.Context, logging.AuditEvent) {}

// NewService constructs a profile service.
func NewService(store Store) *Service {
	return &Service{
		store: store,
		audit: noopAuditLogger{},
		nowFn: time.Now,
	}
}

// SetAuditLogger records each successful profile update (G-21).
func (s *Service) SetAuditLogger(audit auth.AuditLogger) {
	if audit == nil {
		audit = noopAuditLogger{}
	}
	s.audit = audit
}

// GetMe reads the authenticated caller's profile.
func (s *Service) GetMe(ctx context.Context, userID string) (auth.UserProfile, error) {
	record, err := s.store.GetByUserID(ctx, userID)
	if err != nil {
		return auth.UserProfile{}, fmt.Errorf("get profile: %w", err)
	}
	return record.Profile, nil
}

// UpdateMe updates editable profile fields for the authenticated caller.
func (s *Service) UpdateMe(ctx context.Context, userID string, req UpdateProfileRequest) (auth.UserProfile, error) {
	current, err := s.store.GetByUserID(ctx, userID)
	if err != nil {
		return auth.UserProfile{}, fmt.Errorf("load profile before update: %w", err)
	}

	next := UpdateInput{
		UserID:      userID,
		CompletedAt: current.CompletedAt,
	}

	fields := make(map[string]string)

	if req.FullName != nil {
		fullName := strings.TrimSpace(*req.FullName)
		if length := utf8.RuneCountInString(fullName); length < fullNameMinLen || length > fullNameMaxLen {
			fields[httpconst.FieldFullName] = httpconst.ErrorMessageFullNameInvalid
		} else {
			next.FullName = &fullName
		}
	}

	if req.DisplayName != nil {
		displayName := strings.TrimSpace(*req.DisplayName)
		if length := utf8.RuneCountInString(displayName); length < displayNameMinLen || length > displayNameMaxLen {
			fields[httpconst.FieldDisplayName] = httpconst.ErrorMessageDisplayNameInvalid
		} else {
			next.DisplayName = &displayName
		}
	}

	if req.Bio != nil {
		bio := strings.TrimSpace(*req.Bio)
		if utf8.RuneCountInString(bio) > bioMaxLen {
			fields[httpconst.FieldBio] = httpconst.ErrorMessageBioTooLong
		} else {
			next.Bio = &bio
		}
	}

	if req.Country != nil {
		country := strings.ToUpper(strings.TrimSpace(*req.Country))
		if !countryCodePattern.MatchString(country) {
			fields[httpconst.FieldCountry] = httpconst.ErrorMessageCountryInvalid
		} else {
			next.Country = &country
		}
	}

	if req.PreferredLanguage != nil {
		language := strings.TrimSpace(*req.PreferredLanguage)
		if _, ok := profileLanguages[language]; !ok {
			fields[httpconst.FieldPreferredLanguage] = httpconst.ErrorMessagePreferredLanguageInvalid
		} else {
			next.PreferredLanguage = &language
		}
	}

	// The first release shows the first letter of the name instead of a
	// picture (T156). An empty value is ignored so older clients still work.
	if req.AvatarURL != nil && strings.TrimSpace(*req.AvatarURL) != "" {
		fields[httpconst.FieldAvatarURL] = httpconst.ErrorMessageAvatarURLNotAccepted
	}

	if req.Phone != nil {
		phone := strings.TrimSpace(*req.Phone)
		if utf8.RuneCountInString(phone) > phoneMaxLen {
			fields[httpconst.FieldPhone] = httpconst.ErrorMessagePhoneTooLong
		} else {
			next.Phone = &phone
		}
	}
	if req.Timezone != nil {
		if *req.Timezone == "" || *req.Timezone == "Local" || strings.TrimSpace(*req.Timezone) != *req.Timezone {
			fields[httpconst.FieldTimezone] = httpconst.ErrorMessageTimezoneInvalid
		} else if _, err := time.LoadLocation(*req.Timezone); err != nil {
			fields[httpconst.FieldTimezone] = httpconst.ErrorMessageTimezoneInvalid
		} else {
			next.Timezone = req.Timezone
		}
	}

	if req.BirthDate != nil {
		year, err := s.checkBirthDate(*req.BirthDate)
		switch {
		case errors.Is(err, ErrBelowMinimumAge):
			return auth.UserProfile{}, ErrBelowMinimumAge
		case err != nil:
			fields[httpconst.FieldBirthDate] = httpconst.ErrorMessageBirthDateInvalid
		default:
			next.BirthYear = &year
		}
	}

	firstCompletion := current.CompletedAt == nil && !req.isLanguageOnly()
	if firstCompletion {
		if _, hasError := fields[httpconst.FieldBirthDate]; !hasError && next.BirthYear == nil {
			fields[httpconst.FieldBirthDate] = httpconst.ErrorMessageBirthDateRequired
		}
		if _, hasError := fields[httpconst.FieldFullName]; !hasError && (next.FullName == nil || strings.TrimSpace(*next.FullName) == "") {
			fields[httpconst.FieldFullName] = httpconst.ErrorMessageFullNameRequired
		}
		if _, hasError := fields[httpconst.FieldCountry]; !hasError && (next.Country == nil || strings.TrimSpace(*next.Country) == "") {
			fields[httpconst.FieldCountry] = httpconst.ErrorMessageCountryRequired
		}
	}

	if len(fields) > 0 {
		return auth.UserProfile{}, &ValidationError{Fields: fields}
	}

	if firstCompletion {
		completedAt := s.nowFn().UTC().Truncate(time.Second)
		next.CompletedAt = &completedAt
	}

	if err := s.store.UpdateByUserID(ctx, next); err != nil {
		return auth.UserProfile{}, fmt.Errorf("update profile: %w", err)
	}
	s.audit.Log(ctx, logging.ProfileUpdateEvent(userID, changedFields(current.Profile, next)))
	return s.GetMe(ctx, userID)
}

// changedFields names the fields whose stored value the update replaced, in
// sorted order. It never returns values: the audit log outlives the profile,
// and the birth date is never kept (ADR-040).
func changedFields(current auth.UserProfile, next UpdateInput) []string {
	changed := make([]string, 0)
	add := func(name string, differs bool) {
		if differs {
			changed = append(changed, name)
		}
	}
	add(httpconst.FieldFullName, stringChanged(current.FullName, next.FullName))
	add(httpconst.FieldDisplayName, stringChanged(current.DisplayName, next.DisplayName))
	add(httpconst.FieldBio, stringChanged(current.Bio, next.Bio))
	add(httpconst.FieldCountry, stringChanged(current.Country, next.Country))
	add(httpconst.FieldPhone, stringChanged(current.Phone, next.Phone))
	add(httpconst.FieldPreferredLanguage, next.PreferredLanguage != nil && *next.PreferredLanguage != current.PreferredLanguage)
	add(httpconst.FieldTimezone, next.Timezone != nil && *next.Timezone != current.Timezone)
	add(httpconst.FieldBirthDate, next.BirthYear != nil && (current.BirthYear == nil || *current.BirthYear != *next.BirthYear))
	slices.Sort(changed)
	return changed
}

// stringChanged reports whether a submitted optional value differs from the
// stored one.
func stringChanged(stored, submitted *string) bool {
	return submitted != nil && (stored == nil || *stored != *submitted)
}

// errBirthDateInvalid marks a birth_date that is not a real, past date from
// 1900 on.
var errBirthDateInvalid = errors.New("invalid birth date")

// checkBirthDate returns the birth year when the person has completed 13
// years on the current UTC day. A 29 February birthday is reached on 1 March
// in years without 29 February (ADR-040). The date itself is never kept.
func (s *Service) checkBirthDate(value string) (int, error) {
	born, err := time.Parse(birthDateLayout, strings.TrimSpace(value))
	if err != nil {
		return 0, errBirthDateInvalid
	}
	now := s.nowFn().UTC()
	today := time.Date(now.Year(), now.Month(), now.Day(), 0, 0, 0, 0, time.UTC)
	if born.Year() < birthYearMin || born.After(today) {
		return 0, errBirthDateInvalid
	}
	// time.Date moves 29 February to 1 March in a year without it.
	thirteenth := time.Date(born.Year()+minimumAge, born.Month(), born.Day(), 0, 0, 0, 0, time.UTC)
	if today.Before(thirteenth) {
		return 0, ErrBelowMinimumAge
	}
	return born.Year(), nil
}
