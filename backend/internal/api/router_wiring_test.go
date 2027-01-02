package api

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/google/uuid"
)

const (
	wiringBearerToken   = "wiring-bearer-token"
	wiringFirebaseUID   = "firebase-wiring-user"
	wiringLocalUserID   = "88888888-8888-8888-8888-888888888888"
	wiringSessionID     = "wiring-session-1"
	wiringOtherUserID   = "77777777-7777-7777-7777-777777777777"
	wiringSessionIDBad  = "wiring-session-other-user"
	wiringCircleID      = "00000000-0000-0000-0000-000000000001"
	wiringSessionIDPath = "00000000-0000-0000-0000-000000000002"
	wiringEntryID       = "00000000-0000-0000-0000-000000000003"
	wiringRequestID     = "00000000-0000-0000-0000-000000000004"
)

// wiringVerifier accepts exactly one bearer token.
type wiringVerifier struct{}

func (wiringVerifier) Verify(_ context.Context, bearerToken string) (*auth.DecodedToken, error) {
	if bearerToken != wiringBearerToken {
		return nil, errors.New("invalid token")
	}
	return &auth.DecodedToken{UID: wiringFirebaseUID, Email: "wiring@halaqaty.app"}, nil
}

func (v wiringVerifier) VerifyAndCheckRevoked(ctx context.Context, bearerToken string) (*auth.DecodedToken, error) {
	return v.Verify(ctx, bearerToken)
}

// wiringSessionRepo resolves the wiring principal and one live backend session.
type wiringSessionRepo struct{}

func (wiringSessionRepo) GetByID(_ context.Context, sessionID string) (auth.Session, error) {
	switch sessionID {
	case wiringSessionID:
		return auth.Session{
			ID:             wiringSessionID,
			UserID:         wiringLocalUserID,
			LastActivityAt: time.Now().UTC(),
			ExpiresAt:      time.Now().UTC().Add(time.Hour),
		}, nil
	case wiringSessionIDBad:
		return auth.Session{
			ID:             wiringSessionIDBad,
			UserID:         wiringOtherUserID,
			LastActivityAt: time.Now().UTC(),
			ExpiresAt:      time.Now().UTC().Add(time.Hour),
		}, nil
	default:
		return auth.Session{}, auth.ErrSessionNotFound
	}
}

func (wiringSessionRepo) Touch(context.Context, string, time.Time) error { return nil }

func (wiringSessionRepo) GetLocalUserIDByFirebaseUID(_ context.Context, firebaseUID string) (string, error) {
	if firebaseUID != wiringFirebaseUID {
		return "", auth.ErrUserNotFound
	}
	return wiringLocalUserID, nil
}

type wiringRoleRepo struct{}

type wiringModerationService struct{ called bool }

type wiringAttendanceCommands struct{}

// wiringProgressReader serves only the map; the limiter test needs no other read.
type wiringProgressReader struct{ progress.ScopedReader }

func (wiringProgressReader) Map(context.Context, progress.Scope) (progress.QuranMap, error) {
	return progress.QuranMap{}, nil
}

// wiringExcuseCommands serves only the list; the limiter test needs no other call.
type wiringExcuseCommands struct{ attendance.ExcuseCommands }

func (wiringExcuseCommands) List(context.Context, string, string, attendance.ExcuseFilter) (attendance.ExcuseRequestPage, error) {
	return attendance.ExcuseRequestPage{}, nil
}

func (wiringAttendanceCommands) List(context.Context, string, string) ([]attendance.Record, error) {
	return []attendance.Record{}, nil
}

func (wiringAttendanceCommands) Correct(_ context.Context, command attendance.CorrectionCommand) (attendance.Record, error) {
	return attendance.Record{SessionID: command.SessionID, UserID: &command.UserID, Status: command.Status}, nil
}

func (s *wiringModerationService) Delete(context.Context, uuid.UUID, uuid.UUID, uuid.UUID) error {
	s.called = true
	return nil
}

func (wiringRoleRepo) RoleForUserInCircle(context.Context, string, string) (string, error) {
	return "student", nil
}

func wiringAuthMiddleware() *middleware.AuthMiddleware {
	return middleware.NewAuthMiddleware(wiringVerifier{}, auth.NewSessionService(time.Hour), wiringSessionRepo{})
}

// wiringProfileHandler returns a profile handler backed by an in-memory store.
func wiringProfileHandler() *profile.Handler {
	displayName := "Wiring User"
	store := &wiringProfileStore{
		record: profile.Record{
			Profile: auth.UserProfile{
				ID:                wiringLocalUserID,
				FirebaseUID:       wiringFirebaseUID,
				DisplayName:       &displayName,
				PreferredLanguage: "ar",
				CreatedAt:         time.Now().UTC(),
			},
		},
	}
	return profile.NewHandler(profile.NewService(store))
}

type wiringProfileStore struct {
	record profile.Record
}

func (s *wiringProfileStore) GetByUserID(context.Context, string) (profile.Record, error) {
	return s.record, nil
}

func (s *wiringProfileStore) UpdateByUserID(_ context.Context, in profile.UpdateInput) error {
	s.record.CompletedAt = in.CompletedAt
	return nil
}

func wiringAuthenticatedRequest(method, path, body string) *http.Request {
	var req *http.Request
	if body == "" {
		req = httptest.NewRequest(method, path, nil)
	} else {
		req = httptest.NewRequest(method, path, strings.NewReader(body))
		req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	}
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+wiringBearerToken)
	req.Header.Set(httpconst.HeaderSessionID, wiringSessionID)
	return req
}

// fullWiringMiddlewareSet wires every optional handler so that all route
// registration branches in registerRoutes execute.
func fullWiringMiddlewareSet(authMW *middleware.AuthMiddleware, extras ...func(*MiddlewareSet)) MiddlewareSet {
	mw := MiddlewareSet{
		Auth:                authMW,
		Role:                middleware.NewRoleMiddleware(wiringRoleRepo{}),
		ProfileHandler:      wiringProfileHandler(),
		SessionHandler:      sessions.NewHandler(nil),
		RealtimeHandler:     realtime.NewHandler(nil),
		RealtimeHub:         realtime.NewHub(nil, nil),
		QueueHandler:        queue.NewHandler(nil, nil, nil, nil, nil),
		ChatHandler:         chat.NewGroupHandler(nil),
		ChatPresenceHandler: chat.NewPresenceHandler(nil),
		ChatSendLimiter:     chat.NewChatSendLimiter(30),
		ChatUploadHandler:   chat.NewUploadHandler(nil),
		ChatMediaHandler:    chat.NewMediaHandler(nil),
		ScheduleHandler:     scheduling.NewScheduleHandler(nil),
		CalendarHandler:     scheduling.NewCalendarHandler(nil, nil, nil),
		HomeHandler:         home.NewHandler(nil),
		AttendanceHandler:   attendance.NewHandler(wiringAttendanceCommands{}),
		ExcuseHandler:       attendance.NewExcuseHandler(wiringExcuseCommands{}),
		ProgressHandler:     progress.NewHandler(wiringProgressReader{}, nil, nil, nil),
		// Nil store: the handler still registers the routes; the store
		// guard inside each method serves the not-configured 500.
		NotificationHandler: notifications.NewHandler(nil, nil),
	}
	for _, apply := range extras {
		apply(&mw)
	}
	return mw
}

func TestRegisterRoutes_EveryProtectedRouteRejectsUnauthenticatedRequests(t *testing.T) {
	router := NewRouter(fullWiringMiddlewareSet(wiringAuthMiddleware()))

	sessionRoutes := []struct {
		method string
		path   string
	}{
		{http.MethodPost, "/api/v1/auth/register"},
		{http.MethodPost, "/api/v1/auth/sessions"},
		{http.MethodPost, "/api/v1/auth/logout"},
		{http.MethodGet, "/api/v1/auth/me"},
		{http.MethodPut, "/api/v1/auth/me"},
		{http.MethodDelete, "/api/v1/auth/me"},
		{http.MethodPost, "/api/v1/circles"},
		{http.MethodPost, "/api/v1/circles/join"},
		{http.MethodGet, "/api/v1/circles/discover"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/join"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID},
		{http.MethodPut, "/api/v1/circles/" + wiringCircleID},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/members"},
		{http.MethodPut, "/api/v1/circles/" + wiringCircleID + "/members/" + wiringOtherUserID + "/role"},
		{http.MethodDelete, "/api/v1/circles/" + wiringCircleID + "/members/" + wiringOtherUserID},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/invite-code/refresh"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/leave"},
		{http.MethodDelete, "/api/v1/circles/" + wiringCircleID},
		{http.MethodGet, "/api/v1/users/search"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/sessions"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/sessions"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/start"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/join"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/end"},
		{http.MethodGet, "/api/v1/sessions/" + wiringSessionIDPath + "/attendance"},
		{http.MethodPatch, "/api/v1/sessions/" + wiringSessionIDPath + "/attendance/" + wiringOtherUserID},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/lock"},
		{http.MethodGet, "/api/v1/sessions/" + wiringSessionIDPath + "/participants"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/participants/mute-all"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/participants/" + wiringOtherUserID + "/mute"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/participants/" + wiringOtherUserID + "/speak-request"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/participants/" + wiringOtherUserID + "/remove"},
		{http.MethodPost, "/api/v1/realtime/tickets"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/messages"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/messages"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/messages/read"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/messages/" + wiringEntryID + "/read"},
		{http.MethodPost, "/api/v1/dm/" + wiringOtherUserID + "/messages/read"},
		{http.MethodPost, "/api/v1/dm/" + wiringOtherUserID + "/messages/" + wiringEntryID + "/read"},
		{http.MethodPost, "/api/v1/uploads/voice"},
		{http.MethodPost, "/api/v1/uploads/image"},
		{http.MethodPost, "/api/v1/uploads/file"},
		{http.MethodPost, "/api/v1/messages/" + wiringSessionIDPath + "/media-url"},
		{http.MethodGet, "/api/v1/sessions/" + wiringSessionIDPath + "/queue"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/rounds"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/reset"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/advance"},
		{http.MethodPut, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/order"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/entries/" + wiringEntryID + "/move"},
		{http.MethodPut, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/entries/" + wiringEntryID + "/status"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/entries/" + wiringEntryID + "/grade"},
		{http.MethodPatch, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/policy"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/opt-out"},
		{http.MethodPost, "/api/v1/sessions/" + wiringSessionIDPath + "/queue/opt-out-requests/" + wiringRequestID + "/decision"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/schedules"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/schedules"},
		{http.MethodPatch, "/api/v1/circles/" + wiringCircleID + "/schedules/" + wiringSessionIDPath},
		{http.MethodPatch, "/api/v1/circles/" + wiringCircleID + "/schedules/" + wiringSessionIDPath + "/occurrences/2030-01-02"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/schedules/" + wiringSessionIDPath + "/occurrences/2030-01-02/start"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/planned-sessions"},
		{http.MethodPatch, "/api/v1/sessions/" + wiringSessionIDPath + "/planned-details"},
		{http.MethodGet, "/api/v1/calendar/me?month=2030-01"},
		{http.MethodGet, "/api/v1/users/me/home"},
		{http.MethodGet, "/api/v1/students/me/progress"},
		{http.MethodGet, "/api/v1/students/me/progress/surahs/1"},
		{http.MethodGet, "/api/v1/students/me/recitations/" + wiringEntryID},
		{http.MethodGet, "/api/v1/students/me/sessions/history"},
		{http.MethodGet, "/api/v1/students/me/circles/history"},
		{http.MethodGet, "/api/v1/students/me/progress/stats"},
		{http.MethodGet, "/api/v1/progress/former-circles"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/progress"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/surah-insights"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/sessions/" + wiringSessionIDPath + "/recitations"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/progress/" + wiringOtherUserID},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/progress/" + wiringOtherUserID + "/sessions"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/progress/" + wiringOtherUserID + "/surahs/1"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/progress/" + wiringOtherUserID + "/stats"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/progress/" + wiringOtherUserID + "/surahs/1/assessments"},
		{http.MethodGet, "/api/v1/circles/" + wiringCircleID + "/excuse-requests"},
		{http.MethodPost, "/api/v1/circles/" + wiringCircleID + "/excuse-requests"},
		{http.MethodGet, "/api/v1/excuse-requests/" + wiringEntryID},
		{http.MethodPatch, "/api/v1/excuse-requests/" + wiringEntryID},
		{http.MethodPost, "/api/v1/excuse-requests/" + wiringEntryID + "/decisions"},
		{http.MethodGet, "/api/v1/notifications"},
		{http.MethodPut, "/api/v1/notifications/" + wiringEntryID + "/read"},
		{http.MethodPut, "/api/v1/notifications/read-all"},
	}

	for _, route := range sessionRoutes {
		route := route
		t.Run(route.method+" "+route.path, func(t *testing.T) {
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, httptest.NewRequest(route.method, route.path, nil))

			if rec.Code != http.StatusUnauthorized {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusUnauthorized, rec.Body.String())
			}
			if rec.Header().Get(httpconst.HeaderMinAppBuild) == "" {
				t.Errorf("%s is missing", httpconst.HeaderMinAppBuild)
			}
			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("decode error envelope: %v body=%s", err, rec.Body.String())
			}
			if envelope.Error.Code != httpconst.ErrorCodeUnauthorized {
				t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeUnauthorized)
			}
		})
	}
}

func TestRegisterRoutes_AttendanceExcusesAndProgressUseAuthenticatedPerUserLimit(t *testing.T) {
	paths := []string{"/api/v1/sessions/" + wiringSessionIDPath + "/attendance", "/api/v1/students/me/progress", "/api/v1/circles/" + wiringCircleID + "/excuse-requests"}
	for _, path := range paths {
		t.Run(path, func(t *testing.T) {
			mw := fullWiringMiddlewareSet(wiringAuthMiddleware())
			mw.RateLimit = middleware.NewRateLimitMiddleware(100, 1)
			router := NewRouter(mw)
			for i, want := range []int{http.StatusOK, http.StatusTooManyRequests} {
				rec := httptest.NewRecorder()
				router.Handler().ServeHTTP(rec, wiringAuthenticatedRequest(http.MethodGet, path, ""))
				if rec.Code != want {
					t.Fatalf("request %d status = %d, want %d body=%s", i+1, rec.Code, want, rec.Body.String())
				}
			}
		})
	}
}

// The limit comes after the session check and before the handler, which here
// refuses an empty confirmation.
func TestRegisterRoutes_LogoutAllUsesAuthenticatedPerUserLimit(t *testing.T) {
	mw := fullWiringMiddlewareSet(wiringAuthMiddleware())
	mw.AuthHandler = auth.NewHandler(auth.NewService(nil, nil, nil, time.Hour))
	mw.RateLimit = middleware.NewRateLimitMiddleware(100, 1)
	router := NewRouter(mw)
	for i, want := range []int{http.StatusBadRequest, http.StatusTooManyRequests} {
		rec := httptest.NewRecorder()
		router.Handler().ServeHTTP(rec, wiringAuthenticatedRequest(http.MethodPost, "/api/v1/auth/logout-all", `{}`))
		if rec.Code != want {
			t.Fatalf("request %d status = %d, want %d body=%s", i+1, rec.Code, want, rec.Body.String())
		}
	}
}

// TestRegisterRoutes_CircleInviteJoinUsesAuthenticatedPerUserLimit pins the
// invite-guessing defence: POST /api/v1/circles/join must sit behind the same
// authenticated per-user budget as user search, so a principal cannot hammer
// invite codes beyond one-minute-window budget. The not-configured RBAC
// fallback returns 500 for the first (within-budget) request; the second
// request must be the limiter's 429.
func TestRegisterRoutes_CircleInviteJoinUsesAuthenticatedPerUserLimit(t *testing.T) {
	mw := fullWiringMiddlewareSet(wiringAuthMiddleware(), func(mw *MiddlewareSet) {
		mw.RateLimit = middleware.NewRateLimitMiddleware(100, 1)
	})
	router := NewRouter(mw)
	for i, want := range []int{http.StatusInternalServerError, http.StatusTooManyRequests} {
		rec := httptest.NewRecorder()
		router.Handler().ServeHTTP(rec, wiringAuthenticatedRequest(http.MethodPost, "/api/v1/circles/join", `{"invite_code":"HLQ-7X2K"}`))
		if rec.Code != want {
			t.Fatalf("request %d status = %d, want %d body=%s", i+1, rec.Code, want, rec.Body.String())
		}
	}
}

func TestRegisterRoutes_WiresAuthenticatedGroupMessageDelete(t *testing.T) {
	service := &wiringModerationService{}
	router := NewRouter(fullWiringMiddlewareSet(wiringAuthMiddleware(), func(mw *MiddlewareSet) {
		mw.ChatModerationHandler = chat.NewModerationHandler(service)
	}))
	req := wiringAuthenticatedRequest(http.MethodDelete, "/api/v1/circles/"+wiringCircleID+"/messages/"+wiringEntryID, "")
	req.Header.Set(httpconst.HeaderIdempotencyKey, "wiring-delete-key")
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	if rec.Code != http.StatusNoContent {
		t.Fatalf("status: got %d want %d body=%s", rec.Code, http.StatusNoContent, rec.Body.String())
	}
	if !service.called {
		t.Fatal("group message delete service was not called")
	}
}

func TestRegisterRoutes_RealtimeWebSocketWithoutTicketsUnavailable(t *testing.T) {
	router := NewRouter(fullWiringMiddlewareSet(wiringAuthMiddleware()))

	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/ws", nil))

	if rec.Code != http.StatusServiceUnavailable {
		t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusServiceUnavailable, rec.Body.String())
	}
}

func TestRegisterRoutes_UnconfiguredHandlersReturnTypedInternalErrors(t *testing.T) {
	router := NewRouter(fullWiringMiddlewareSet(wiringAuthMiddleware(), func(mw *MiddlewareSet) {
		mw.ProfileHandler = nil
		mw.RBACHandler = nil
		mw.AuthHandler = nil
		mw.SessionHandler = nil
		mw.NotificationHandler = nil
	}))

	cases := []struct {
		name        string
		method      string
		path        string
		body        string
		wantMessage string
	}{
		{
			name:        "profile route without handler reports profile handler not configured",
			method:      http.MethodGet,
			path:        "/api/v1/auth/me",
			wantMessage: httpconst.ErrorMessageProfileHandlerNotConfigured,
		},
		{
			name:        "register without auth handler reports auth handler not configured",
			method:      http.MethodPost,
			path:        "/api/v1/auth/register",
			wantMessage: httpconst.ErrorMessageAuthHandlerNotConfigured,
		},
		{
			name:        "circle creation without rbac handler reports rbac handler not configured",
			method:      http.MethodPost,
			path:        "/api/v1/circles",
			body:        `{"name":"Wiring Circle"}`,
			wantMessage: httpconst.ErrorMessageRBACHandlerNotConfigured,
		},
		{
			name:        "chat list without service reports internal server error",
			method:      http.MethodGet,
			path:        "/api/v1/circles/" + wiringCircleID + "/messages",
			wantMessage: httpconst.ErrorMessageInternalServerError,
		},
		{
			name:        "chat upload without service reports internal server error",
			method:      http.MethodPost,
			path:        "/api/v1/uploads/voice",
			wantMessage: httpconst.ErrorMessageInternalServerError,
		},
		{
			name:        "media renewal without service reports internal server error",
			method:      http.MethodPost,
			path:        "/api/v1/messages/" + wiringSessionIDPath + "/media-url",
			wantMessage: httpconst.ErrorMessageInternalServerError,
		},
		{
			name:        "notification history without handler reports notification handler not configured",
			method:      http.MethodGet,
			path:        "/api/v1/notifications",
			wantMessage: httpconst.ErrorMessageNotificationHandlerNotConfigured,
		},
		{
			name:        "notification read-all without handler reports notification handler not configured",
			method:      http.MethodPut,
			path:        "/api/v1/notifications/read-all",
			wantMessage: httpconst.ErrorMessageNotificationHandlerNotConfigured,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			req := wiringAuthenticatedRequest(tc.method, tc.path, tc.body)
			if tc.path == "/api/v1/auth/register" {
				req.Header.Del(httpconst.HeaderSessionID)
			}
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, req)

			if rec.Code != http.StatusInternalServerError {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusInternalServerError, rec.Body.String())
			}
			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("decode error envelope: %v", err)
			}
			if envelope.Error.Code != httpconst.ErrorCodeInternalServerError {
				t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeInternalServerError)
			}
			if envelope.Error.Message != tc.wantMessage {
				t.Fatalf("error message: got %q, want %q", envelope.Error.Message, tc.wantMessage)
			}
		})
	}
}

func TestRequireWithUserLimit_NoAuthMiddlewarePassesThrough(t *testing.T) {
	router := NewRouter(MiddlewareSet{})
	reached := false
	handler := router.requireWithUserLimit(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		reached = true
		w.WriteHeader(http.StatusOK)
	}))

	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/api/v1/auth/me", nil))

	if rec.Code != http.StatusOK || !reached {
		t.Fatalf("passthrough: got status %d reached=%v, want 200 reached=true", rec.Code, reached)
	}
}

func TestRouter_AuthWithoutRateLimitStillServesRepeatedRequests(t *testing.T) {
	router := NewRouter(MiddlewareSet{Auth: wiringAuthMiddleware(), ProfileHandler: wiringProfileHandler()})

	for i := 0; i < 3; i++ {
		rec := httptest.NewRecorder()
		router.Handler().ServeHTTP(rec, wiringAuthenticatedRequest(http.MethodGet, "/api/v1/auth/me", ""))

		if rec.Code != http.StatusOK {
			t.Fatalf("request %d: got %d, want %d body=%s", i+1, rec.Code, http.StatusOK, rec.Body.String())
		}
		var profileResponse auth.UserProfile
		if err := json.Unmarshal(rec.Body.Bytes(), &profileResponse); err != nil {
			t.Fatalf("decode profile response: %v", err)
		}
		if profileResponse.ID != wiringLocalUserID {
			t.Fatalf("request %d profile id: got %q, want %q", i+1, profileResponse.ID, wiringLocalUserID)
		}
	}
}

func TestRouter_PerUserRateLimitAppliesAfterAuthentication(t *testing.T) {
	router := NewRouter(MiddlewareSet{
		Auth:           wiringAuthMiddleware(),
		RateLimit:      middleware.NewRateLimitMiddleware(0, 1),
		ProfileHandler: wiringProfileHandler(),
	})

	first := httptest.NewRecorder()
	router.Handler().ServeHTTP(first, wiringAuthenticatedRequest(http.MethodGet, "/api/v1/auth/me", ""))
	if first.Code != http.StatusOK {
		t.Fatalf("first request: got %d, want %d body=%s", first.Code, http.StatusOK, first.Body.String())
	}
	var profileResponse auth.UserProfile
	if err := json.Unmarshal(first.Body.Bytes(), &profileResponse); err != nil {
		t.Fatalf("decode profile response: %v", err)
	}
	if profileResponse.ID != wiringLocalUserID {
		t.Fatalf("profile id: got %q, want %q", profileResponse.ID, wiringLocalUserID)
	}

	second := httptest.NewRecorder()
	router.Handler().ServeHTTP(second, wiringAuthenticatedRequest(http.MethodGet, "/api/v1/auth/me", ""))
	if second.Code != http.StatusTooManyRequests {
		t.Fatalf("second request: got %d, want %d body=%s", second.Code, http.StatusTooManyRequests, second.Body.String())
	}
	var envelope phttp.ErrorEnvelope
	if err := json.Unmarshal(second.Body.Bytes(), &envelope); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if envelope.Error.Code != httpconst.ErrorCodeRateLimitExceeded {
		t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeRateLimitExceeded)
	}
	if envelope.Error.Message != httpconst.ErrorMessageRateLimitExceeded {
		t.Fatalf("error message: got %q, want %q", envelope.Error.Message, httpconst.ErrorMessageRateLimitExceeded)
	}
}

func TestRouter_PerIPRateLimitAppliesBeforeAuthentication(t *testing.T) {
	router := NewRouter(MiddlewareSet{
		Auth:           wiringAuthMiddleware(),
		RateLimit:      middleware.NewRateLimitMiddleware(1, 0),
		ProfileHandler: wiringProfileHandler(),
	})

	first := httptest.NewRecorder()
	router.Handler().ServeHTTP(first, httptest.NewRequest(http.MethodGet, "/api/v1/auth/me", nil))
	if first.Code != http.StatusUnauthorized {
		t.Fatalf("first request: got %d, want %d (IP budget must not block the first request)", first.Code, http.StatusUnauthorized)
	}

	second := httptest.NewRecorder()
	router.Handler().ServeHTTP(second, httptest.NewRequest(http.MethodGet, "/api/v1/auth/me", nil))
	if second.Code != http.StatusTooManyRequests {
		t.Fatalf("second request: got %d, want %d (per-IP limiter must fire before authentication)", second.Code, http.StatusTooManyRequests)
	}
	var envelope phttp.ErrorEnvelope
	if err := json.Unmarshal(second.Body.Bytes(), &envelope); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if envelope.Error.Code != httpconst.ErrorCodeRateLimitExceeded {
		t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeRateLimitExceeded)
	}
	if envelope.Error.Message != httpconst.ErrorMessageRateLimitExceeded {
		t.Fatalf("error message: got %q, want %q", envelope.Error.Message, httpconst.ErrorMessageRateLimitExceeded)
	}
}

func TestDeleteAccountRequiresSessionAndPerUserBudget(t *testing.T) {
	router := NewRouter(MiddlewareSet{
		Auth:      wiringAuthMiddleware(),
		RateLimit: middleware.NewRateLimitMiddleware(0, 1),
	})

	missingSession := wiringAuthenticatedRequest(http.MethodDelete, "/api/v1/auth/me", `{"confirm":true}`)
	missingSession.Header.Del(httpconst.HeaderSessionID)
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, missingSession)
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("missing session: status=%d body=%s", rec.Code, rec.Body.String())
	}

	first := httptest.NewRecorder()
	router.Handler().ServeHTTP(first, wiringAuthenticatedRequest(http.MethodDelete, "/api/v1/auth/me", `{"confirm":true}`))
	if first.Code != http.StatusInternalServerError {
		t.Fatalf("configured route without deletion handler: status=%d body=%s", first.Code, first.Body.String())
	}
	second := httptest.NewRecorder()
	router.Handler().ServeHTTP(second, wiringAuthenticatedRequest(http.MethodDelete, "/api/v1/auth/me", `{"confirm":true}`))
	if second.Code != http.StatusTooManyRequests {
		t.Fatalf("second account request: status=%d body=%s", second.Code, second.Body.String())
	}
}

func TestRouter_SessionUserMismatchIsRejectedAsUnauthorized(t *testing.T) {
	router := NewRouter(MiddlewareSet{Auth: wiringAuthMiddleware(), ProfileHandler: wiringProfileHandler()})

	req := wiringAuthenticatedRequest(http.MethodGet, "/api/v1/auth/me", "")
	req.Header.Set(httpconst.HeaderSessionID, wiringSessionIDBad)
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)

	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusUnauthorized, rec.Body.String())
	}
	var envelope phttp.ErrorEnvelope
	if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
		t.Fatalf("decode error envelope: %v", err)
	}
	if envelope.Error.Code != httpconst.ErrorCodeSessionUserMismatch {
		t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeSessionUserMismatch)
	}
}

func TestRouter_MetricsHandler_RequiresBearerToken(t *testing.T) {
	authMetrics := new(metrics.AuthMetrics)
	authMetrics.RecordRequest(time.Millisecond)
	queueMetrics := new(metrics.QueueMetrics)
	queueMetrics.RecordOutboxParked()
	chatMetrics := new(metrics.ChatMetrics)
	chatMetrics.RecordOutbox(metrics.ChatOutboxDelivered)
	notificationMetrics := new(notifications.NotificationMetrics)
	notificationMetrics.RecordDispatch(notifications.DispatchParked)
	notificationMetrics.RecordCleanupDeleted(2, 3)
	erasureMetrics := new(metrics.ErasureMetrics)
	erasureMetrics.SetOverdue(1, time.Hour)
	reportMetrics := new(metrics.ReportMetrics)
	reportMetrics.SetWaiting(2, 26*time.Hour)
	router := NewRouter(MiddlewareSet{
		Metrics:             authMetrics,
		QueueMetrics:        queueMetrics,
		ChatMetrics:         chatMetrics,
		NotificationMetrics: notificationMetrics,
		ErasureMetrics:      erasureMetrics,
		ReportMetrics:       reportMetrics,
		MetricsToken:        "wiring-metrics-token",
	})

	t.Run("missing or wrong token is rejected", func(t *testing.T) {
		for _, token := range []string{"", "Bearer wrong-token"} {
			req := httptest.NewRequest(http.MethodGet, "/metrics", nil)
			if token != "" {
				req.Header.Set(httpconst.HeaderAuthorization, token)
			}
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, req)

			if rec.Code != http.StatusUnauthorized {
				t.Fatalf("token %q: got %d, want %d", token, rec.Code, http.StatusUnauthorized)
			}
			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("decode error envelope: %v", err)
			}
			if envelope.Error.Code != httpconst.ErrorCodeUnauthorized {
				t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeUnauthorized)
			}
		}
	})

	t.Run("valid token returns auth, queue, chat, notification, erasure, and report summaries", func(t *testing.T) {
		req := httptest.NewRequest(http.MethodGet, "/metrics", nil)
		req.Header.Set(httpconst.HeaderAuthorization, "Bearer wiring-metrics-token")
		rec := httptest.NewRecorder()
		router.Handler().ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusOK, rec.Body.String())
		}
		var summary struct {
			metrics.MetricsSummary
			Queue         metrics.QueueMetricsSummary              `json:"queue"`
			Chat          metrics.ChatMetricsSummary               `json:"chat"`
			Notifications notifications.NotificationMetricsSummary `json:"notifications"`
			Erasure       metrics.ErasureMetricsSummary            `json:"erasure"`
			Reports       metrics.ReportMetricsSummary             `json:"reports"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &summary); err != nil {
			t.Fatalf("decode metrics response: %v", err)
		}
		if summary.RequestsTotal != 1 {
			t.Fatalf("requests total: got %d, want 1", summary.RequestsTotal)
		}
		if summary.Queue.OutboxParkedTotal != 1 {
			t.Fatalf("queue parked total: got %d, want 1", summary.Queue.OutboxParkedTotal)
		}
		if summary.Chat.Outbox[metrics.ChatOutboxDelivered] != 1 {
			t.Fatalf("chat delivered total: got %d, want 1", summary.Chat.Outbox[metrics.ChatOutboxDelivered])
		}
		if summary.Notifications.Outcomes[notifications.DispatchParked] != 1 {
			t.Fatalf("notification parked total: got %d, want 1", summary.Notifications.Outcomes[notifications.DispatchParked])
		}
		if summary.Notifications.CleanupAttemptsDeleted != 2 || summary.Notifications.CleanupHistoryDeleted != 3 {
			t.Fatalf("notification cleanup totals: got (%d, %d), want (2, 3)",
				summary.Notifications.CleanupAttemptsDeleted, summary.Notifications.CleanupHistoryDeleted)
		}
		if want := erasureMetrics.Summary(); summary.Erasure != want {
			t.Fatalf("erasure = %+v, want %+v", summary.Erasure, want)
		}
		if want := reportMetrics.Summary(); summary.Reports != want {
			t.Fatalf("reports = %+v, want %+v", summary.Reports, want)
		}
	})

	t.Run("nil chat metrics set does not panic", func(t *testing.T) {
		nilChatRouter := NewRouter(MiddlewareSet{
			Metrics:      new(metrics.AuthMetrics),
			QueueMetrics: new(metrics.QueueMetrics),
			MetricsToken: "wiring-metrics-token",
		})
		req := httptest.NewRequest(http.MethodGet, "/metrics", nil)
		req.Header.Set(httpconst.HeaderAuthorization, "Bearer wiring-metrics-token")
		rec := httptest.NewRecorder()
		nilChatRouter.Handler().ServeHTTP(rec, req)

		if rec.Code != http.StatusOK {
			t.Fatalf("status: got %d, want %d body=%s", rec.Code, http.StatusOK, rec.Body.String())
		}
	})
}

func TestRouter_MetricsRouteAbsentWithoutToken(t *testing.T) {
	router := NewRouter(MiddlewareSet{Metrics: new(metrics.AuthMetrics)})

	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, httptest.NewRequest(http.MethodGet, "/metrics", nil))

	if rec.Code != http.StatusNotFound {
		t.Fatalf("status: got %d, want %d (metrics route must not register without a token)", rec.Code, http.StatusNotFound)
	}
}

func TestValidationMiddleware_ContentTypePolicy(t *testing.T) {
	router := NewRouter(MiddlewareSet{Auth: wiringAuthMiddleware()})

	cases := []struct {
		name        string
		method      string
		path        string
		contentType string
		wantStatus  int
	}{
		{
			name:        "post with non-json content type is rejected before auth",
			method:      http.MethodPost,
			path:        "/api/v1/auth/register",
			contentType: "text/plain",
			wantStatus:  http.StatusUnsupportedMediaType,
		},
		{
			name:        "patch with non-json content type is rejected",
			method:      http.MethodPatch,
			path:        "/api/v1/sessions/" + wiringSessionIDPath + "/queue/policy",
			contentType: "application/x-www-form-urlencoded",
			wantStatus:  http.StatusUnsupportedMediaType,
		},
		{
			name:        "post with json content type passes validation",
			method:      http.MethodPost,
			path:        "/api/v1/auth/register",
			contentType: httpconst.ContentTypeApplicationJSON,
			wantStatus:  http.StatusUnauthorized,
		},
		{
			name:        "post with json content type and charset passes validation",
			method:      http.MethodPost,
			path:        "/api/v1/auth/register",
			contentType: "application/json; charset=utf-8",
			wantStatus:  http.StatusUnauthorized,
		},
		{
			name:        "post without content type passes validation",
			method:      http.MethodPost,
			path:        "/api/v1/auth/register",
			contentType: "",
			wantStatus:  http.StatusUnauthorized,
		},
		{
			name:        "get with non-json content type is not validated",
			method:      http.MethodGet,
			path:        "/api/v1/auth/me",
			contentType: "text/plain",
			wantStatus:  http.StatusUnauthorized,
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			req := httptest.NewRequest(tc.method, tc.path, nil)
			if tc.contentType != "" {
				req.Header.Set(httpconst.HeaderContentType, tc.contentType)
			}
			rec := httptest.NewRecorder()
			router.Handler().ServeHTTP(rec, req)

			if rec.Code != tc.wantStatus {
				t.Fatalf("status: got %d, want %d body=%s", rec.Code, tc.wantStatus, rec.Body.String())
			}
			if tc.wantStatus != http.StatusUnsupportedMediaType {
				return
			}
			var envelope phttp.ErrorEnvelope
			if err := json.Unmarshal(rec.Body.Bytes(), &envelope); err != nil {
				t.Fatalf("decode error envelope: %v", err)
			}
			if envelope.Error.Code != httpconst.ErrorCodeValidationFailed {
				t.Fatalf("error code: got %q, want %q", envelope.Error.Code, httpconst.ErrorCodeValidationFailed)
			}
			if envelope.Error.Message != httpconst.ErrorMessageUnsupportedContentType {
				t.Fatalf("error message: got %q, want %q", envelope.Error.Message, httpconst.ErrorMessageUnsupportedContentType)
			}
		})
	}
}
