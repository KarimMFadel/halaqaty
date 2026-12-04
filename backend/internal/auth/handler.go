package auth

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strings"
	"unicode/utf8"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/google/uuid"
)

const (
	displayNameMinLen        = 2
	displayNameMaxLen        = 100
	deviceNameMaxLen         = 100
	defaultPreferredLanguage = "ar"
)

// supportedPreferredLanguages mirrors the contract enum for preferred_language.
var supportedPreferredLanguages = map[string]struct{}{"ar": {}, "en": {}}

// Handler exposes HTTP endpoints for authentication flows.
type Handler struct {
	service  *Service
	deletion *AccountDeletionService
	tokens   DeviceTokenStore
	logger   *slog.Logger
}

// DeviceTokenStore persists FCM token registration for an authenticated user.
type DeviceTokenStore interface {
	UpsertDeviceToken(context.Context, string, string, string, *string) error
	DeleteDeviceToken(context.Context, string, string) error
}

// NewHandler constructs an auth handler bound to the application service.
func NewHandler(service *Service) *Handler {
	return &Handler{service: service}
}

// SetAccountDeletionService wires the privacy-sensitive account closure flow.
func (h *Handler) SetAccountDeletionService(service *AccountDeletionService) {
	h.deletion = service
}

// SetDeviceTokenStore wires authenticated FCM token persistence.
func (h *Handler) SetDeviceTokenStore(store DeviceTokenStore) { h.tokens = store }

// SetLogger uses the API's structured logger for deletion stage events.
func (h *Handler) SetLogger(logger *slog.Logger) { h.logger = logger }

// DeleteMe handles DELETE /auth/me. The caller must explicitly confirm.
func (h *Handler) DeleteMe(w http.ResponseWriter, r *http.Request) {
	principal, ok := h.requireAccountDeletionPrincipal(w, r)
	if !ok {
		return
	}
	var req struct {
		Confirm bool `json:"confirm"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !confirmAccountDeletion(w, req.Confirm) {
		return
	}
	result, err := h.deletion.Delete(r.Context(), principal.UserID, principal.AuthTime)
	h.writeAccountDeletionResult(w, r, result, err)
}

// DeleteManagerMe handles the approved manager request once the release gates allow route registration.
func (h *Handler) DeleteManagerMe(w http.ResponseWriter, r *http.Request) {
	principal, ok := h.requireAccountDeletionPrincipal(w, r)
	if !ok {
		return
	}
	var req struct {
		Confirm            bool                `json:"confirm"`
		SupervisorHandoffs []SupervisorHandoff `json:"supervisor_handoffs"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !confirmAccountDeletion(w, req.Confirm) {
		return
	}
	for _, handoff := range req.SupervisorHandoffs {
		if handoff.CircleID == uuid.Nil || handoff.SupervisorUserID == uuid.Nil {
			phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"supervisor_handoffs": "circle_id and supervisor_user_id must be nonzero UUIDs"})
			return
		}
	}
	result, err := h.deletion.DeleteManager(r.Context(), principal.UserID, principal.AuthTime, req.SupervisorHandoffs)
	h.writeAccountDeletionResult(w, r, result, err)
}

func (h *Handler) requireAccountDeletionPrincipal(w http.ResponseWriter, r *http.Request) (AuthPrincipal, bool) {
	if h == nil || h.deletion == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return AuthPrincipal{}, false
	}
	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return AuthPrincipal{}, false
	}
	return principal, true
}

func confirmAccountDeletion(w http.ResponseWriter, confirmed bool) bool {
	if !confirmed {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"confirm": "must be true"})
	}
	return confirmed
}

func (h *Handler) writeAccountDeletionResult(w http.ResponseWriter, r *http.Request, result AccountDeletionResult, err error) {
	if err != nil {
		switch {
		case errors.Is(err, ErrRecentReauthentication), errors.Is(err, ErrAccountDeleted):
			phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		case errors.Is(err, ErrAccountIneligible), errors.Is(err, ErrAccountActiveSession),
			errors.Is(err, ErrSupervisorHandoffRequired), errors.Is(err, ErrManagerAccountRequired):
			phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageAccountDeletionBlocked, http.StatusConflict)
		default:
			phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
		}
		return
	}
	if result == AccountDeletionPending {
		logger := h.logger
		if logger == nil {
			logger = slog.Default()
		}
		logger.WarnContext(r.Context(), "account_deletion_pending", "request_id", phttp.RequestIDFromContext(r.Context()), "stage", "firebase_identity_removal")
		phttp.WriteJSON(w, http.StatusAccepted, map[string]string{"status": string(result)})
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// Register handles POST /auth/register. It runs behind RequireVerifiedFirebase,
// so identity comes only from the verified bearer principal. First-time
// provisioning answers 201; an idempotent replay of the same Firebase identity
// answers 409 with a fresh BackendSessionResponse body.
func (h *Handler) Register(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}

	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.FirebaseUID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}

	var req RegisterRequest
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}

	displayName := strings.TrimSpace(req.DisplayName)
	if displayName == "" {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
			httpconst.FieldDisplayName: httpconst.ErrorMessageDisplayNameRequired,
		})
		return
	}
	if length := utf8.RuneCountInString(displayName); length < displayNameMinLen || length > displayNameMaxLen {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
			httpconst.FieldDisplayName: httpconst.ErrorMessageDisplayNameInvalid,
		})
		return
	}

	language := strings.TrimSpace(req.PreferredLanguage)
	if language == "" {
		language = defaultPreferredLanguage
	}
	if _, supported := supportedPreferredLanguages[language]; !supported {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
			httpconst.FieldPreferredLanguage: httpconst.ErrorMessagePreferredLanguageInvalid,
		})
		return
	}

	result, err := h.service.Register(r.Context(), RegisterInput{
		FirebaseUID:       principal.FirebaseUID,
		Email:             principal.Email,
		DisplayName:       displayName,
		PreferredLanguage: language,
	})
	if err != nil {
		if errors.Is(err, ErrAccountDeleted) {
			phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
			return
		}
		if errors.Is(err, ErrDuplicateEmail) {
			phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageEmailAlreadyRegistered, http.StatusConflict)
			return
		}
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}

	status := http.StatusCreated
	if !result.Created {
		status = http.StatusConflict
	}
	phttp.WriteJSON(w, status, result.Response)
}

// CreateSession handles POST /auth/sessions behind RequireBearer; the
// principal already carries the resolved local user ID.
func (h *Handler) CreateSession(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}

	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}

	var req CreateBackendSessionRequest
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}

	var deviceName *string
	if trimmed := strings.TrimSpace(req.DeviceName); trimmed != "" {
		if utf8.RuneCountInString(trimmed) > deviceNameMaxLen {
			phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
				httpconst.FieldDeviceName: httpconst.ErrorMessageDeviceNameTooLong,
			})
			return
		}
		deviceName = &trimmed
	}

	response, err := h.service.CreateSession(r.Context(), principal.UserID, deviceName)
	if err != nil {
		if errors.Is(err, ErrAccountDeleted) {
			phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
			return
		}
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, response)
}

// Logout handles POST /auth/logout behind the full Require middleware, which
// has already validated and touched the session. It revokes only the session
// identified by X-Halaqaty-Session-ID.
func (h *Handler) Logout(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}

	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}

	sessionID := strings.TrimSpace(r.Header.Get(httpconst.HeaderSessionID))
	if sessionID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeSessionMissing, httpconst.ErrorMessageMissingSessionID, http.StatusUnauthorized)
		return
	}

	if err := h.service.Logout(r.Context(), principal.UserID, sessionID); err != nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// RegisterFcmToken handles POST /auth/fcm-token.
func (h *Handler) RegisterFcmToken(w http.ResponseWriter, r *http.Request) {
	h.mutateFcmToken(w, r, true)
}

// UnregisterFcmToken handles DELETE /auth/fcm-token.
func (h *Handler) UnregisterFcmToken(w http.ResponseWriter, r *http.Request) {
	h.mutateFcmToken(w, r, false)
}

func (h *Handler) mutateFcmToken(w http.ResponseWriter, r *http.Request, register bool) {
	if h == nil || h.tokens == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	var req struct {
		Token      string `json:"token"`
		Platform   string `json:"platform"`
		DeviceName string `json:"device_name"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}
	req.Token = strings.TrimSpace(req.Token)
	if req.Token == "" {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"token": "must not be empty"})
		return
	}
	if register {
		if req.Platform != "android" && req.Platform != "ios" && req.Platform != "web" {
			phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"platform": "must be android, ios, or web"})
			return
		}
		var label *string
		if name := strings.TrimSpace(req.DeviceName); name != "" {
			if utf8.RuneCountInString(name) > deviceNameMaxLen {
				phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{httpconst.FieldDeviceName: httpconst.ErrorMessageDeviceNameTooLong})
				return
			}
			label = &name
		}
		if err := h.tokens.UpsertDeviceToken(r.Context(), principal.UserID, req.Token, req.Platform, label); err != nil {
			if errors.Is(err, ErrAccountDeleted) {
				phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
				return
			}
			phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
			return
		}
	} else if err := h.tokens.DeleteDeviceToken(r.Context(), principal.UserID, req.Token); err != nil {
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	if register {
		w.WriteHeader(http.StatusOK)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
