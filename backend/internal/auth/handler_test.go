package auth

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"testing"
	"time"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/google/uuid"
)

// stubAuthStore satisfies auth.Store for handler unit tests.
type stubAuthStore struct {
	profile    UserProfile
	upsertErr  error
	createErr  error
	revokeErr  error
	revokedIDs []string
}

type stubDeviceTokenStore struct {
	userID, token, platform     string
	label                       *string
	deletedUserID, deletedToken string
	upsertErr, deleteErr        error
}

func (s *stubDeviceTokenStore) UpsertDeviceToken(_ context.Context, userID, token, platform string, label *string) error {
	s.userID, s.token, s.platform, s.label = userID, token, platform, label
	return s.upsertErr
}

func (s *stubDeviceTokenStore) DeleteDeviceToken(_ context.Context, userID, token string) error {
	s.deletedUserID, s.deletedToken = userID, token
	return s.deleteErr
}

func (s *stubAuthStore) UpsertUserByFirebaseUID(context.Context, string, string) (User, bool, error) {
	return User{}, false, s.upsertErr
}

func (s *stubAuthStore) UpsertProfileOnRegister(context.Context, string, string, string) error {
	return nil
}

func (s *stubAuthStore) GetUserProfileByUserID(_ context.Context, userID string) (UserProfile, error) {
	if s.profile.ID == "" {
		return UserProfile{ID: userID, PreferredLanguage: "ar"}, nil
	}
	return s.profile, nil
}

func (s *stubAuthStore) CreateSession(context.Context, Session) error {
	return s.createErr
}

func (s *stubAuthStore) Revoke(_ context.Context, sessionID string, _ time.Time) error {
	if s.revokeErr != nil {
		return s.revokeErr
	}
	s.revokedIDs = append(s.revokedIDs, sessionID)
	return nil
}

func newAuthHandlerRequest(method, target, body string) *http.Request {
	if body == "" {
		return httptest.NewRequest(method, target, nil)
	}
	req := httptest.NewRequest(method, target, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	return req
}

func withLocalUser(req *http.Request, userID string) *http.Request {
	return req.WithContext(WithPrincipal(req.Context(), AuthPrincipal{UserID: userID}))
}

func decodeAuthErrorEnvelope(t *testing.T, rec *httptest.ResponseRecorder) phttp.ErrorEnvelope {
	t.Helper()
	var env phttp.ErrorEnvelope
	if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	return env
}

func TestCreateSessionHandler_Rejections_MapToStatus(t *testing.T) {
	t.Parallel()

	configured := NewHandler(NewService(&stubAuthStore{}, nil, time.Hour))
	var unconfigured *Handler

	cases := []struct {
		name        string
		handler     *Handler
		principal   bool
		body        string
		wantCode    int
		wantErrCode string
		wantField   string
	}{
		{
			name:        "missing principal returns 401",
			handler:     configured,
			body:        `{}`,
			wantCode:    http.StatusUnauthorized,
			wantErrCode: httpconst.ErrorCodeUnauthorized,
		},
		{
			name:        "unconfigured handler returns 500",
			handler:     unconfigured,
			principal:   true,
			body:        `{}`,
			wantCode:    http.StatusInternalServerError,
			wantErrCode: httpconst.ErrorCodeInternalServerError,
		},
		{
			name:        "malformed body returns 400",
			handler:     configured,
			principal:   true,
			body:        `{bad json`,
			wantCode:    http.StatusBadRequest,
			wantErrCode: httpconst.ErrorCodeValidationFailed,
		},
		{
			name:        "over-length device name returns 400",
			handler:     configured,
			principal:   true,
			body:        `{"device_name":"` + strings.Repeat("d", 101) + `"}`,
			wantCode:    http.StatusBadRequest,
			wantErrCode: httpconst.ErrorCodeValidationFailed,
			wantField:   httpconst.FieldDeviceName,
		},
		{
			name:        "session store failure returns 500",
			handler:     NewHandler(NewService(&stubAuthStore{createErr: errors.New("db down")}, nil, time.Hour)),
			principal:   true,
			body:        `{}`,
			wantCode:    http.StatusInternalServerError,
			wantErrCode: httpconst.ErrorCodeInternalServerError,
		},
		{
			name:        "deleted account returns 401",
			handler:     NewHandler(NewService(&stubAuthStore{createErr: ErrAccountDeleted}, nil, time.Hour)),
			principal:   true,
			body:        `{}`,
			wantCode:    http.StatusUnauthorized,
			wantErrCode: httpconst.ErrorCodeUnauthorized,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			req := newAuthHandlerRequest(http.MethodPost, "/auth/sessions", tc.body)
			if tc.principal {
				req = withLocalUser(req, "11111111-1111-1111-1111-111111111111")
			}
			rec := httptest.NewRecorder()
			tc.handler.CreateSession(rec, req)

			if rec.Code != tc.wantCode {
				t.Fatalf("status: got %d want %d — body: %s", rec.Code, tc.wantCode, rec.Body.String())
			}
			env := decodeAuthErrorEnvelope(t, rec)
			if env.Error.Code != tc.wantErrCode {
				t.Fatalf("error code: got %q want %q", env.Error.Code, tc.wantErrCode)
			}
			if tc.wantField != "" {
				if _, ok := env.Error.Fields[tc.wantField]; !ok {
					t.Fatalf("expected %q field error, got %v", tc.wantField, env.Error.Fields)
				}
			}
		})
	}
}

func TestRegisterDeletedAccountReturnsUnauthorized(t *testing.T) {
	h := NewHandler(NewService(&stubAuthStore{upsertErr: ErrAccountDeleted}, nil, time.Hour))
	r := newAuthHandlerRequest(http.MethodPost, "/auth/register", `{"display_name":"Student"}`)
	r = r.WithContext(WithPrincipal(r.Context(), AuthPrincipal{FirebaseUID: "deleted-firebase"}))
	w := httptest.NewRecorder()
	h.Register(w, r)
	if w.Code != http.StatusUnauthorized || decodeAuthErrorEnvelope(t, w).Error.Code != httpconst.ErrorCodeUnauthorized {
		t.Fatalf("deleted registration: status=%d body=%s", w.Code, w.Body.String())
	}
}

func TestCreateSessionHandler_ValidRequest_ReturnsSessionWithProfile(t *testing.T) {
	t.Parallel()

	displayName := "Test User"
	store := &stubAuthStore{profile: UserProfile{
		ID: "11111111-1111-1111-1111-111111111111", DisplayName: &displayName, PreferredLanguage: "ar",
	}}
	handler := NewHandler(NewService(store, nil, time.Hour))

	req := withLocalUser(newAuthHandlerRequest(http.MethodPost, "/auth/sessions", `{"device_name":"Pixel 9"}`), store.profile.ID)
	rec := httptest.NewRecorder()
	handler.CreateSession(rec, req)

	if rec.Code != http.StatusOK {
		t.Fatalf("status: got %d want 200 — body: %s", rec.Code, rec.Body.String())
	}
	var response BackendSessionResponse
	if err := json.NewDecoder(rec.Body).Decode(&response); err != nil {
		t.Fatalf("decode session response: %v", err)
	}
	if response.SessionID == "" || response.ExpiresAt.IsZero() {
		t.Fatalf("incomplete session payload: %+v", response)
	}
	if response.User.ID != store.profile.ID || response.User.DisplayName == nil || *response.User.DisplayName != displayName {
		t.Fatalf("profile projection: %+v", response.User)
	}
}

func TestDeleteMeRequiresConfirmationAndRecentAuthentication(t *testing.T) {
	store := &accountDeletionStoreStub{uid: "firebase-user"}
	admin := &accountAdminStub{}
	deletion := NewAccountDeletionService(store, admin)
	now := time.Now().UTC()
	deletion.nowFn = func() time.Time { return now }
	h := NewHandler(nil)
	h.SetAccountDeletionService(deletion)

	request := func(body string, authTime time.Time) *httptest.ResponseRecorder {
		r := httptest.NewRequest(http.MethodDelete, "/auth/me", strings.NewReader(body))
		r.Header.Set("Content-Type", "application/json")
		r = r.WithContext(WithPrincipal(r.Context(), AuthPrincipal{UserID: "local-user", AuthTime: authTime}))
		w := httptest.NewRecorder()
		h.DeleteMe(w, r)
		return w
	}
	if w := request(`{"confirm":false}`, now); w.Code != http.StatusBadRequest {
		t.Fatalf("missing confirmation: got %d want 400", w.Code)
	}
	if w := request(`{"confirm":true}`, now.Add(-6*time.Minute)); w.Code != http.StatusUnauthorized {
		t.Fatalf("stale authentication: got %d want 401", w.Code)
	}
	if len(store.closed) != 0 {
		t.Fatalf("rejected requests closed account: %v", store.closed)
	}
	if w := request(`{"confirm":true}`, now); w.Code != http.StatusNoContent {
		t.Fatalf("confirmed deletion: got %d want 204", w.Code)
	}
}

func TestDeleteMeReturnsServiceUnavailableBeforeClosure(t *testing.T) {
	store := &accountDeletionStoreStub{closeErr: errors.New("database unavailable")}
	deletion := NewAccountDeletionService(store, &accountAdminStub{})
	h := NewHandler(nil)
	h.SetAccountDeletionService(deletion)
	r := httptest.NewRequest(http.MethodDelete, "/auth/me", strings.NewReader(`{"confirm":true}`))
	r.Header.Set("Content-Type", "application/json")
	r = r.WithContext(WithPrincipal(r.Context(), AuthPrincipal{UserID: "local-user", AuthTime: time.Now().UTC()}))
	w := httptest.NewRecorder()
	h.DeleteMe(w, r)
	if w.Code != http.StatusServiceUnavailable {
		t.Fatalf("pre-closure store failure: got %d want 503", w.Code)
	}
	if decodeAuthErrorEnvelope(t, w).Error.Code != httpconst.ErrorCodeServiceUnavailable {
		t.Fatalf("pre-closure failure used wrong error code: %s", w.Body.String())
	}
}

func TestDeleteManagerMeRequiresExplicitHandoffRequest(t *testing.T) {
	now := time.Now().UTC()
	circleID := uuid.MustParse("11111111-1111-4111-8111-111111111111")
	supervisorID := uuid.MustParse("22222222-2222-4222-8222-222222222222")
	for _, tc := range []struct {
		name         string
		body         string
		noPrincipal  bool
		authTime     time.Time
		wantStatus   int
		wantHandoffs []SupervisorHandoff
	}{
		{name: "missing identity", body: `{"confirm":true,"supervisor_handoffs":[]}`, noPrincipal: true, wantStatus: http.StatusUnauthorized},
		{name: "stale authentication", body: `{"confirm":true,"supervisor_handoffs":[]}`, authTime: now.Add(-6 * time.Minute), wantStatus: http.StatusUnauthorized},
		{name: "missing confirmation", body: `{"supervisor_handoffs":[]}`, wantStatus: http.StatusBadRequest},
		{name: "missing array", body: `{"confirm":true}`, wantStatus: http.StatusConflict},
		{name: "null array", body: `{"confirm":true,"supervisor_handoffs":null}`, wantStatus: http.StatusConflict},
		{name: "object instead of array", body: `{"confirm":true,"supervisor_handoffs":{}}`, wantStatus: http.StatusBadRequest},
		{name: "missing UUID field", body: `{"confirm":true,"supervisor_handoffs":[{"circle_id":"11111111-1111-4111-8111-111111111111"}]}`, wantStatus: http.StatusBadRequest},
		{name: "invalid UUID", body: `{"confirm":true,"supervisor_handoffs":[{"circle_id":"invalid","supervisor_user_id":"22222222-2222-4222-8222-222222222222"}]}`, wantStatus: http.StatusBadRequest},
		{name: "spoofed owner", body: `{"confirm":true,"user_id":"other","supervisor_handoffs":[]}`, wantStatus: http.StatusBadRequest},
		{name: "explicit empty array", body: `{"confirm":true,"supervisor_handoffs":[]}`, wantStatus: http.StatusNoContent, wantHandoffs: []SupervisorHandoff{}},
		{name: "exact handoff UUIDs", body: `{"confirm":true,"supervisor_handoffs":[{"circle_id":"11111111-1111-4111-8111-111111111111","supervisor_user_id":"22222222-2222-4222-8222-222222222222"}]}`, wantStatus: http.StatusNoContent, wantHandoffs: []SupervisorHandoff{{CircleID: circleID, SupervisorUserID: supervisorID}}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := &accountDeletionStoreStub{uid: "firebase-manager"}
			admin := &accountAdminStub{}
			deletion := NewAccountDeletionService(store, admin)
			deletion.nowFn = func() time.Time { return now }
			h := NewHandler(nil)
			h.SetAccountDeletionService(deletion)
			r := newAuthHandlerRequest(http.MethodDelete, "/auth/me", tc.body)
			if !tc.noPrincipal {
				principal := AuthPrincipal{UserID: "manager", AuthTime: now}
				if !tc.authTime.IsZero() {
					principal.AuthTime = tc.authTime
				}
				r = r.WithContext(WithPrincipal(r.Context(), principal))
			}
			w := httptest.NewRecorder()
			h.DeleteManagerMe(w, r)
			if w.Code != tc.wantStatus {
				t.Fatalf("status=%d want=%d body=%s", w.Code, tc.wantStatus, w.Body.String())
			}
			if tc.wantHandoffs == nil {
				if len(store.closed) != 0 || len(admin.uids) != 0 {
					t.Fatalf("invalid request reached closure: closed=%v Firebase calls=%v", store.closed, admin.uids)
				}
				return
			}
			if len(store.closed) != 1 || store.closed[0] != "manager" || len(admin.uids) != 1 {
				t.Fatalf("valid request did not close authenticated account: closed=%v Firebase calls=%v", store.closed, admin.uids)
			}
			if store.managerHandoffs == nil || !slices.Equal(store.managerHandoffs, tc.wantHandoffs) {
				t.Fatalf("handoffs=%v want=%v", store.managerHandoffs, tc.wantHandoffs)
			}
		})
	}
}

func TestStudentDeletionRouteRejectsManagerHandoffBody(t *testing.T) {
	store := &accountDeletionStoreStub{uid: "firebase-user"}
	admin := &accountAdminStub{}
	h := NewHandler(nil)
	h.SetAccountDeletionService(NewAccountDeletionService(store, admin))
	r := newAuthHandlerRequest(http.MethodDelete, "/auth/me", `{"confirm":true,"supervisor_handoffs":[]}`)
	r = r.WithContext(WithPrincipal(r.Context(), AuthPrincipal{UserID: "local-user", AuthTime: time.Now().UTC()}))
	w := httptest.NewRecorder()
	h.DeleteMe(w, r)
	if w.Code != http.StatusBadRequest || len(store.closed) != 0 || len(admin.uids) != 0 {
		t.Fatalf("student handler accepted handoffs: status=%d closed=%v Firebase calls=%v", w.Code, store.closed, admin.uids)
	}
}

func TestDeleteMeTombstoneRaceReturnsUnauthorized(t *testing.T) {
	h := NewHandler(nil)
	h.SetAccountDeletionService(NewAccountDeletionService(
		&accountDeletionStoreStub{closeErr: ErrAccountDeleted}, &accountAdminStub{}))
	r := newAuthHandlerRequest(http.MethodDelete, "/auth/me", `{"confirm":true}`)
	r = r.WithContext(WithPrincipal(r.Context(), AuthPrincipal{UserID: "local-user", AuthTime: time.Now().UTC()}))
	w := httptest.NewRecorder()
	h.DeleteMe(w, r)
	if w.Code != http.StatusUnauthorized || decodeAuthErrorEnvelope(t, w).Error.Code != httpconst.ErrorCodeUnauthorized {
		t.Fatalf("tombstone race: status=%d body=%s", w.Code, w.Body.String())
	}
}

func TestDeleteMePendingLogsRequestAndStage(t *testing.T) {
	var logs bytes.Buffer
	h := NewHandler(nil)
	h.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))
	h.SetAccountDeletionService(NewAccountDeletionService(
		&accountDeletionStoreStub{uid: "firebase-user"},
		&accountAdminStub{err: errors.New("Firebase unavailable")},
	))
	r := newAuthHandlerRequest(http.MethodDelete, "/auth/me", `{"confirm":true}`)
	ctx := context.WithValue(r.Context(), phttp.RequestIDContextKey{}, "request-123")
	r = r.WithContext(WithPrincipal(ctx, AuthPrincipal{UserID: "local-user", AuthTime: time.Now().UTC()}))
	w := httptest.NewRecorder()
	h.DeleteMe(w, r)
	if w.Code != http.StatusAccepted || !strings.Contains(logs.String(), `"request_id":"request-123"`) || !strings.Contains(logs.String(), `"stage":"firebase_identity_removal"`) {
		t.Fatalf("pending outcome missing correlated stage log: status=%d logs=%s", w.Code, logs.String())
	}
}

func TestLogoutHandler_Rejections_MapToStatus(t *testing.T) {
	t.Parallel()

	userID := "11111111-1111-1111-1111-111111111111"
	configured := NewHandler(NewService(&stubAuthStore{}, nil, time.Hour))
	var unconfigured *Handler

	cases := []struct {
		name        string
		handler     *Handler
		principal   bool
		header      string
		wantCode    int
		wantErrCode string
	}{
		{
			name:        "missing principal returns 401",
			handler:     configured,
			header:      "22222222-2222-2222-2222-222222222222",
			wantCode:    http.StatusUnauthorized,
			wantErrCode: httpconst.ErrorCodeUnauthorized,
		},
		{
			name:        "unconfigured handler returns 500",
			handler:     unconfigured,
			principal:   true,
			header:      "22222222-2222-2222-2222-222222222222",
			wantCode:    http.StatusInternalServerError,
			wantErrCode: httpconst.ErrorCodeInternalServerError,
		},
		{
			name:        "missing session header returns 401 session missing",
			handler:     configured,
			principal:   true,
			wantCode:    http.StatusUnauthorized,
			wantErrCode: httpconst.ErrorCodeSessionMissing,
		},
		{
			name:        "whitespace session header returns 401 session missing",
			handler:     configured,
			principal:   true,
			header:      "   ",
			wantCode:    http.StatusUnauthorized,
			wantErrCode: httpconst.ErrorCodeSessionMissing,
		},
		{
			name: "revoke failure returns 500",
			handler: NewHandler(NewService(
				&stubAuthStore{revokeErr: errors.New("db down")}, nil, time.Hour,
			)),
			principal:   true,
			header:      "22222222-2222-2222-2222-222222222222",
			wantCode:    http.StatusInternalServerError,
			wantErrCode: httpconst.ErrorCodeInternalServerError,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			t.Parallel()
			req := newAuthHandlerRequest(http.MethodPost, "/auth/logout", "")
			if tc.principal {
				req = withLocalUser(req, userID)
			}
			req.Header.Set(httpconst.HeaderSessionID, tc.header)
			rec := httptest.NewRecorder()
			tc.handler.Logout(rec, req)

			if rec.Code != tc.wantCode {
				t.Fatalf("status: got %d want %d — body: %s", rec.Code, tc.wantCode, rec.Body.String())
			}
			if env := decodeAuthErrorEnvelope(t, rec); env.Error.Code != tc.wantErrCode {
				t.Fatalf("error code: got %q want %q", env.Error.Code, tc.wantErrCode)
			}
		})
	}
}

func TestLogoutHandler_ValidSession_RevokesExactlyThatSession(t *testing.T) {
	t.Parallel()

	store := &stubAuthStore{}
	handler := NewHandler(NewService(store, nil, time.Hour))
	sessionID := "33333333-3333-3333-3333-333333333333"

	req := withLocalUser(newAuthHandlerRequest(http.MethodPost, "/auth/logout", ""), "11111111-1111-1111-1111-111111111111")
	req.Header.Set(httpconst.HeaderSessionID, sessionID)
	rec := httptest.NewRecorder()
	handler.Logout(rec, req)

	if rec.Code != http.StatusNoContent {
		t.Fatalf("status: got %d want 204 — body: %s", rec.Code, rec.Body.String())
	}
	if len(store.revokedIDs) != 1 || store.revokedIDs[0] != sessionID {
		t.Fatalf("revoked sessions: got %v want exactly [%s]", store.revokedIDs, sessionID)
	}
}

func TestFcmTokenHandlersScopeAndValidateToken(t *testing.T) {
	store := &stubDeviceTokenStore{}
	handler := NewHandler(nil)
	handler.SetDeviceTokenStore(store)
	userID := "11111111-1111-1111-1111-111111111111"

	register := withLocalUser(newAuthHandlerRequest(http.MethodPost, "/auth/fcm-token", `{"token":" token-value ","platform":"web","device_name":" Browser "}`), userID)
	registerRec := httptest.NewRecorder()
	handler.RegisterFcmToken(registerRec, register)
	if registerRec.Code != http.StatusOK || store.userID != userID || store.token != "token-value" || store.platform != "web" || store.label == nil || *store.label != "Browser" {
		t.Fatalf("register: status=%d user=%q platform=%q label=%v", registerRec.Code, store.userID, store.platform, store.label)
	}

	unregister := withLocalUser(newAuthHandlerRequest(http.MethodDelete, "/auth/fcm-token", `{"token":"token-value"}`), userID)
	unregisterRec := httptest.NewRecorder()
	handler.UnregisterFcmToken(unregisterRec, unregister)
	if unregisterRec.Code != http.StatusNoContent || store.deletedUserID != userID || store.deletedToken != "token-value" {
		t.Fatalf("unregister: status=%d user=%q", unregisterRec.Code, store.deletedUserID)
	}

	invalid := withLocalUser(newAuthHandlerRequest(http.MethodPost, "/auth/fcm-token", `{"token":" ","platform":"android"}`), userID)
	invalidRec := httptest.NewRecorder()
	handler.RegisterFcmToken(invalidRec, invalid)
	if invalidRec.Code != http.StatusBadRequest {
		t.Fatalf("empty token status: got %d want 400", invalidRec.Code)
	}
}
