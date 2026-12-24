package middleware

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strings"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

// AuthPrincipal is the authenticated request identity.
// It is an alias of auth.AuthPrincipal so the auth package handlers can read
// the principal without importing this package (which would create a cycle).
type AuthPrincipal = auth.AuthPrincipal

// CurrentPrincipal returns the request principal from context, if available.
func CurrentPrincipal(ctx context.Context) (AuthPrincipal, bool) {
	return auth.CurrentPrincipal(ctx)
}

// statusClientClosedRequest is recorded when the client gave up before the
// check ended. Nobody receives it, and it does not count as a server error.
const statusClientClosedRequest = 499

// errBearerRefused means the credentials were checked and are not accepted.
// Any other error means the check itself failed.
var errBearerRefused = errors.New("bearer token refused")

// SessionRepository defines the session storage needed by auth middleware.
type SessionRepository interface {
	GetByID(ctx context.Context, sessionID string) (auth.Session, error)
	Touch(ctx context.Context, sessionID string, lastActivityAt time.Time) error
	GetLocalUserIDByFirebaseUID(ctx context.Context, firebaseUID string) (string, error)
}

// AuthMiddleware verifies bearer tokens and backend session state.
type AuthMiddleware struct {
	verifier       auth.TokenVerifier
	sessionService *auth.SessionService
	sessionRepo    SessionRepository
	metrics        *metrics.AuthMetrics
}

// NewAuthMiddleware creates middleware for protected routes.
func NewAuthMiddleware(
	verifier auth.TokenVerifier,
	sessionService *auth.SessionService,
	sessionRepo SessionRepository,
) *AuthMiddleware {
	return &AuthMiddleware{
		verifier:       verifier,
		sessionService: sessionService,
		sessionRepo:    sessionRepo,
	}
}

// SetMetrics wires optional auth metrics instrumentation.
func (m *AuthMiddleware) SetMetrics(am *metrics.AuthMetrics) {
	m.metrics = am
}

// requireBearer verifies the bearer token and resolves the open local account.
func (m *AuthMiddleware) requireBearer(next http.Handler, checkRevoked bool) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if m == nil || m.verifier == nil || m.sessionRepo == nil {
			phttp.WriteError(
				w,
				httpconst.ErrorCodeInternalServerError,
				httpconst.ErrorMessageAuthMiddlewareNotConfigured,
				http.StatusInternalServerError,
			)
			return
		}

		start := time.Now()
		principal, err := m.authenticateBearer(r, checkRevoked)
		if errors.Is(err, errBearerRefused) {
			m.metrics.RecordRejection()
			phttp.WriteError(
				w,
				httpconst.ErrorCodeUnauthorized,
				httpconst.ErrorMessageUnauthorized,
				http.StatusUnauthorized,
			)
			return
		}
		if err != nil {
			writeCheckFault(w, r, err)
			return
		}

		m.metrics.RecordRequest(time.Since(start))
		next.ServeHTTP(w, r.WithContext(auth.WithPrincipal(r.Context(), principal)))
	})
}

// RequireVerifiedFirebase validates only the Firebase bearer token and sets an
// AuthPrincipal with FirebaseUID, Email, and Claims. The local UserID is left
// empty because the user row is created by the downstream registration handler.
// It is used exclusively for the registration endpoint.
func (m *AuthMiddleware) RequireVerifiedFirebase(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if m == nil || m.verifier == nil {
			phttp.WriteError(
				w,
				httpconst.ErrorCodeInternalServerError,
				httpconst.ErrorMessageAuthMiddlewareNotConfigured,
				http.StatusInternalServerError,
			)
			return
		}

		start := time.Now()
		decoded, ok := m.verifyRevocationCheckedBearer(r)
		if !ok {
			m.metrics.RecordRejection()
			phttp.WriteError(
				w,
				httpconst.ErrorCodeUnauthorized,
				httpconst.ErrorMessageUnauthorized,
				http.StatusUnauthorized,
			)
			return
		}

		principal := AuthPrincipal{
			FirebaseUID:      decoded.UID,
			Email:            decoded.Email,
			Claims:           decoded.Claims,
			AuthTime:         decoded.AuthTime,
			TokensValidAfter: decoded.TokensValidAfter,
		}
		m.metrics.RecordRequest(time.Since(start))
		next.ServeHTTP(w, r.WithContext(auth.WithPrincipal(r.Context(), principal)))
	})
}

// Require enforces both a valid Firebase bearer token and a matching backend
// session identified by X-Halaqaty-Session-ID. It is used for all protected
// routes except registration and backend-session creation.
func (m *AuthMiddleware) Require(next http.Handler) http.Handler {
	return m.requireSession(next, false)
}

// RequireRevocationChecked enforces a backend session and Firebase revocation check.
func (m *AuthMiddleware) RequireRevocationChecked(next http.Handler) http.Handler {
	return m.requireSession(next, true)
}

func (m *AuthMiddleware) requireSession(next http.Handler, checkRevoked bool) http.Handler {
	return m.requireBearer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		start := time.Now()

		reject := func(code, msg string, status int) {
			m.metrics.RecordRejection()
			phttp.WriteError(w, code, msg, status)
		}

		if m.sessionService == nil {
			phttp.WriteError(
				w,
				httpconst.ErrorCodeInternalServerError,
				httpconst.ErrorMessageAuthMiddlewareNotConfigured,
				http.StatusInternalServerError,
			)
			return
		}

		principal, ok := CurrentPrincipal(r.Context())
		if !ok {
			reject(httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
			return
		}

		sessionID := strings.TrimSpace(r.Header.Get(httpconst.HeaderSessionID))
		if sessionID == "" {
			reject(httpconst.ErrorCodeSessionMissing, httpconst.ErrorMessageMissingSessionID, http.StatusUnauthorized)
			return
		}

		session, err := m.sessionRepo.GetByID(r.Context(), sessionID)
		switch {
		case errors.Is(err, auth.ErrSessionNotFound):
			reject(httpconst.ErrorCodeSessionNotFound, httpconst.ErrorMessageInvalidSession, http.StatusUnauthorized)
			return
		case errors.Is(err, auth.ErrMalformedSessionID):
			reject(httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageInvalidSession, http.StatusUnauthorized)
			return
		case err != nil:
			writeCheckFault(w, r, fmt.Errorf("read session: %w", err))
			return
		}

		if !strings.EqualFold(session.UserID, principal.UserID) {
			reject(httpconst.ErrorCodeSessionUserMismatch, httpconst.ErrorMessageSessionUserMismatch, http.StatusUnauthorized)
			return
		}

		if session.IsRevoked() {
			reject(httpconst.ErrorCodeSessionRevoked, httpconst.ErrorMessageSessionRevoked, http.StatusUnauthorized)
			return
		}

		if m.sessionService.IsExpired(session) {
			m.metrics.RecordSessionExpiry()
			reject(httpconst.ErrorCodeSessionExpired, httpconst.ErrorMessageSessionExpired, http.StatusUnauthorized)
			return
		}

		m.sessionService.Touch(&session)
		err = m.sessionRepo.Touch(r.Context(), session.ID, session.LastActivityAt)
		if errors.Is(err, auth.ErrSessionNotFound) {
			reject(httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageInvalidSession, http.StatusUnauthorized)
			return
		}
		// The update also proves that the session still exists, so without its
		// answer the request does not go through.
		if err != nil {
			writeCheckFault(w, r, fmt.Errorf("update session activity: %w", err))
			return
		}

		m.metrics.RecordRequest(time.Since(start))
		next.ServeHTTP(w, r)
	}), checkRevoked)
}

// writeCheckFault answers a request whose credentials could not be checked. It
// is not a 401, because the app signs the person out on a 401.
func writeCheckFault(w http.ResponseWriter, r *http.Request, err error) {
	if errors.Is(r.Context().Err(), context.Canceled) {
		w.WriteHeader(statusClientClosedRequest)
		return
	}
	slog.ErrorContext(r.Context(), "authentication check failed",
		"request_id", phttp.RequestIDFromContext(r.Context()), "route", r.Pattern, "error", err)
	phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
}

// authenticateBearer returns errBearerRefused for credentials that are not
// accepted, and another error when they could not be checked.
func (m *AuthMiddleware) authenticateBearer(r *http.Request, checkRevoked bool) (AuthPrincipal, error) {
	var decoded *auth.DecodedToken
	if checkRevoked {
		var ok bool
		// FR-064: also a refusal when Firebase cannot answer.
		if decoded, ok = m.verifyRevocationCheckedBearer(r); !ok {
			return AuthPrincipal{}, errBearerRefused
		}
	} else {
		var err error
		if decoded, err = m.verifyBearer(r); err != nil {
			return AuthPrincipal{}, err
		}
	}

	localUserID, err := m.sessionRepo.GetLocalUserIDByFirebaseUID(r.Context(), decoded.UID)
	if errors.Is(err, auth.ErrUserNotFound) {
		return AuthPrincipal{}, errBearerRefused
	}
	if err != nil {
		return AuthPrincipal{}, fmt.Errorf("find user: %w", err)
	}

	return AuthPrincipal{
		UserID:      localUserID,
		FirebaseUID: decoded.UID,
		Email:       decoded.Email,
		Claims:      decoded.Claims,
		AuthTime:    decoded.AuthTime,
	}, nil
}

func (m *AuthMiddleware) verifyBearer(r *http.Request) (*auth.DecodedToken, error) {
	bearerToken, ok := extractBearerToken(r.Header.Get(httpconst.HeaderAuthorization))
	if !ok {
		return nil, errBearerRefused
	}

	decoded, err := m.verifier.Verify(r.Context(), bearerToken)
	if errors.Is(err, auth.ErrTokenCheckUnavailable) {
		return nil, fmt.Errorf("verify token: %w", err)
	}
	if err != nil {
		return nil, errBearerRefused
	}

	return decoded, nil
}

func (m *AuthMiddleware) verifyRevocationCheckedBearer(r *http.Request) (*auth.DecodedToken, bool) {
	bearerToken, ok := extractBearerToken(r.Header.Get(httpconst.HeaderAuthorization))
	if !ok {
		return nil, false
	}
	verifier, ok := m.verifier.(auth.RevocationAwareTokenVerifier)
	if !ok {
		return nil, false
	}
	decoded, err := verifier.VerifyAndCheckRevoked(r.Context(), bearerToken)
	if err != nil {
		return nil, false
	}
	return decoded, true
}

func extractBearerToken(rawAuthHeader string) (string, bool) {
	parts := strings.SplitN(strings.TrimSpace(rawAuthHeader), " ", 2)
	if len(parts) != 2 || !strings.EqualFold(parts[0], httpconst.AuthSchemeBearer) {
		return "", false
	}

	token := strings.TrimSpace(parts[1])
	if token == "" {
		return "", false
	}

	return token, true
}
