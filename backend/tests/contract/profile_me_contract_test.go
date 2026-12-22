//go:build contract

package contract

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
)

func TestProfileMeContract_RequiresBearerAndSession(t *testing.T) {
	t.Parallel()

	store := newProfileStoreStub()
	profileHandler := profile.NewHandler(profile.NewService(store))

	verifier := &alwaysOKVerifier{}
	repo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	sessionService := auth.NewSessionService(30 * 24 * time.Hour)
	authMW := middleware.NewAuthMiddleware(verifier, sessionService, repo)

	getRoute := authMW.Require(http.HandlerFunc(profileHandler.GetMe))
	putRoute := authMW.Require(http.HandlerFunc(profileHandler.UpdateMe))

	cases := []struct {
		name       string
		handler    http.Handler
		method     string
		body       string
		authHeader string
		sessionID  string
		wantStatus int
		wantCode   string
	}{
		{
			name:       "GET missing bearer returns 401",
			handler:    getRoute,
			method:     http.MethodGet,
			authHeader: "",
			sessionID:  testSessionID,
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeUnauthorized,
		},
		{
			name:       "GET missing session header returns 401",
			handler:    getRoute,
			method:     http.MethodGet,
			authHeader: bearerValid,
			sessionID:  "",
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeSessionMissing,
		},
		{
			name:       "PUT missing bearer returns 401",
			handler:    putRoute,
			method:     http.MethodPut,
			body:       `{"full_name":"Ali Mahmoud","country":"EG","birth_date":"2000-03-15"}`,
			authHeader: "",
			sessionID:  testSessionID,
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeUnauthorized,
		},
		{
			name:       "PUT missing session header returns 401",
			handler:    putRoute,
			method:     http.MethodPut,
			body:       `{"full_name":"Ali Mahmoud","country":"EG","birth_date":"2000-03-15"}`,
			authHeader: bearerValid,
			sessionID:  "",
			wantStatus: http.StatusUnauthorized,
			wantCode:   httpconst.ErrorCodeSessionMissing,
		},
		{
			name:       "GET with bearer and session returns profile",
			handler:    getRoute,
			method:     http.MethodGet,
			authHeader: bearerValid,
			sessionID:  testSessionID,
			wantStatus: http.StatusOK,
		},
		{
			name:       "PUT with bearer and session updates profile",
			handler:    putRoute,
			method:     http.MethodPut,
			body:       `{"full_name":"Ali Mahmoud","country":"eg","birth_date":"2000-03-15"}`,
			authHeader: bearerValid,
			sessionID:  testSessionID,
			wantStatus: http.StatusOK,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(tc.method, "/auth/me", bytes.NewBufferString(tc.body))
			req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
			if tc.authHeader != "" {
				req.Header.Set(httpconst.HeaderAuthorization, tc.authHeader)
			}
			if tc.sessionID != "" {
				req.Header.Set(httpconst.HeaderSessionID, tc.sessionID)
			}

			rec := httptest.NewRecorder()
			tc.handler.ServeHTTP(rec, req)

			if rec.Code != tc.wantStatus {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, tc.wantStatus, rec.Body.String())
			}

			if tc.wantCode != "" {
				var env phttp.ErrorEnvelope
				if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
					t.Fatalf("decode error envelope: %v", err)
				}
				if env.Error.Code != tc.wantCode {
					t.Fatalf("error code: got %q want %q", env.Error.Code, tc.wantCode)
				}
				return
			}

			var got auth.UserProfile
			if err := json.NewDecoder(rec.Body).Decode(&got); err != nil {
				t.Fatalf("decode profile response: %v", err)
			}
			if got.ID != testLocalUserID {
				t.Fatalf("expected profile id %q got %q", testLocalUserID, got.ID)
			}
		})
	}
}

type profileStoreStub struct {
	record profile.Record
}

func newProfileStoreStub() *profileStoreStub {
	displayName := "Ali"
	return &profileStoreStub{
		record: profile.Record{
			Profile: auth.UserProfile{
				ID:                testLocalUserID,
				FirebaseUID:       testFirebaseUID,
				DisplayName:       &displayName,
				PreferredLanguage: "ar",
				CreatedAt:         time.Now().UTC(),
			},
		},
	}
}

func (s *profileStoreStub) GetByUserID(_ context.Context, _ string) (profile.Record, error) {
	return s.record, nil
}

func (s *profileStoreStub) UpdateByUserID(_ context.Context, in profile.UpdateInput) error {
	if in.FullName != nil {
		s.record.Profile.FullName = strPtrContract(*in.FullName)
	}
	if in.DisplayName != nil {
		s.record.Profile.DisplayName = strPtrContract(*in.DisplayName)
	}
	if in.Bio != nil {
		s.record.Profile.Bio = strPtrContract(*in.Bio)
	}
	if in.Country != nil {
		s.record.Profile.Country = strPtrContract(*in.Country)
	}
	if in.BirthYear != nil {
		s.record.Profile.BirthYear = in.BirthYear
	}
	s.record.CompletedAt = in.CompletedAt
	return nil
}

func strPtrContract(value string) *string {
	return &value
}

// OQ-069: under 13 is refused with its own code and nothing is stored; the
// owner reads the stored birth year, null before sign-up, and never the full
// date of birth.
func TestProfileMeContract_BirthYear(t *testing.T) {
	t.Parallel()

	store := newProfileStoreStub()
	profileHandler := profile.NewHandler(profile.NewService(store))
	repo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), repo)
	getRoute := authMW.Require(http.HandlerFunc(profileHandler.GetMe))
	putRoute := authMW.Require(http.HandlerFunc(profileHandler.UpdateMe))
	call := func(route http.Handler, method, body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(method, "/auth/me", bytes.NewBufferString(body))
		req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
		rec := httptest.NewRecorder()
		route.ServeHTTP(rec, req)
		return rec
	}
	birthYear := func(rec *httptest.ResponseRecorder) any {
		t.Helper()
		var body map[string]any
		if err := json.NewDecoder(rec.Body).Decode(&body); err != nil {
			t.Fatalf("decode profile: %v", err)
		}
		if _, leaked := body["birth_date"]; leaked {
			t.Fatalf("the full date of birth is returned: %v", body)
		}
		value, present := body["birth_year"]
		if !present {
			t.Fatalf("birth_year missing from %v", body)
		}
		return value
	}

	if got := birthYear(call(getRoute, http.MethodGet, "")); got != nil {
		t.Fatalf("birth_year before sign-up = %v, want null", got)
	}

	// One day short of the 13th birthday (exact to the day, ADR-040).
	tooYoung := time.Now().UTC().AddDate(-13, 0, 1).Format("2006-01-02")
	rec := call(putRoute, http.MethodPut, `{"full_name":"Ali Mahmoud","country":"EG","birth_date":"`+tooYoung+`"}`)
	if rec.Code != http.StatusUnprocessableEntity {
		t.Fatalf("under 13: status %d body=%s", rec.Code, rec.Body.String())
	}
	var env phttp.ErrorEnvelope
	if err := json.NewDecoder(rec.Body).Decode(&env); err != nil || env.Error.Code != httpconst.ErrorCodeBelowMinimumAge {
		t.Fatalf("under 13: envelope %+v err %v, want %s", env, err, httpconst.ErrorCodeBelowMinimumAge)
	}
	if store.record.CompletedAt != nil || store.record.Profile.FullName != nil || store.record.Profile.BirthYear != nil {
		t.Fatalf("a refused sign-up stored data: %+v", store.record)
	}

	rec = call(putRoute, http.MethodPut, `{"full_name":"Ali Mahmoud","country":"EG","birth_date":"2000-03-15"}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("sign-up: status %d body=%s", rec.Code, rec.Body.String())
	}
	if got := birthYear(rec); got != float64(2000) {
		t.Fatalf("birth_year after sign-up = %v, want 2000", got)
	}
}

// TestProfileMeContract_RejectsAvatarURL pins T156: the first release shows the
// first letter of the name, so a picture link is a field error and is not
// stored; an empty value is accepted and ignored.
func TestProfileMeContract_RejectsAvatarURL(t *testing.T) {
	t.Parallel()

	store := newProfileStoreStub()
	profileHandler := profile.NewHandler(profile.NewService(store))
	repo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), repo)
	putRoute := authMW.Require(http.HandlerFunc(profileHandler.UpdateMe))
	put := func(body string) *httptest.ResponseRecorder {
		req := httptest.NewRequest(http.MethodPut, "/auth/me", bytes.NewBufferString(body))
		req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
		rec := httptest.NewRecorder()
		putRoute.ServeHTTP(rec, req)
		return rec
	}

	rec := put(`{"full_name":"Ali Mahmoud","country":"EG","birth_date":"2000-03-15","avatar_url":"https://example.com/a.png"}`)
	if rec.Code != http.StatusBadRequest {
		t.Fatalf("avatar_url: status %d body=%s", rec.Code, rec.Body.String())
	}
	var env phttp.ErrorEnvelope
	if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if env.Error.Code != httpconst.ErrorCodeValidationFailed || env.Error.Fields[httpconst.FieldAvatarURL] != httpconst.ErrorMessageAvatarURLNotAccepted {
		t.Fatalf("avatar_url: envelope %+v", env)
	}
	if store.record.CompletedAt != nil {
		t.Fatalf("a refused update stored data: %+v", store.record)
	}

	rec = put(`{"full_name":"Ali Mahmoud","country":"EG","birth_date":"2000-03-15","avatar_url":""}`)
	if rec.Code != http.StatusOK {
		t.Fatalf("empty avatar_url: status %d body=%s", rec.Code, rec.Body.String())
	}
	var body map[string]any
	if err := json.NewDecoder(rec.Body).Decode(&body); err != nil {
		t.Fatalf("decode profile: %v", err)
	}
	if body["avatar_url"] != nil {
		t.Fatalf("avatar_url = %v, want null", body["avatar_url"])
	}
}
