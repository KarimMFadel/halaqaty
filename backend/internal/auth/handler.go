package auth

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"
	"unicode/utf8"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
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
	closed   ClosedAccountErasure
	audit    AuditLogger
}

// ClosedAccountErasure starts the wait before erasure for a person whose
// account app staff closed.
type ClosedAccountErasure interface {
	RequestErasureWhileClosed(ctx context.Context, firebaseUID string) (userID string, eraseAfter time.Time, err error)
}

// DeviceTokenStore persists FCM token registration for an authenticated user.
type DeviceTokenStore interface {
	UpsertDeviceToken(context.Context, DeviceToken) error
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

// SetClosedAccountErasure wires deletion for accounts closed by app staff.
func (h *Handler) SetClosedAccountErasure(store ClosedAccountErasure, audit AuditLogger) {
	h.closed, h.audit = store, audit
}

// DeleteMe handles DELETE /auth/me: it closes the account and starts the wait
// before erasure.
func (h *Handler) DeleteMe(w http.ResponseWriter, r *http.Request) {
	principal, ok := h.requireAccountDeletionPrincipal(w, r)
	if !ok {
		return
	}
	var req struct {
		closeAccountRequest
		KeepName *bool `json:"keep_name"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !req.validate(w) {
		return
	}
	eraseAfter, err := h.deletion.Close(r.Context(), principal.UserID, principal.AuthTime,
		AccountClosure{Kind: ClosureDeletion, ArchiveCircleIDs: *req.ArchiveCircleIDs, KeepName: req.KeepName})
	if err != nil {
		writeAccountClosureError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusAccepted, accountDeletionResponse{Status: accountPendingDeletion, EraseAfter: eraseAfter.UTC()})
}

// DeactivateMe handles POST /auth/me/deactivation.
func (h *Handler) DeactivateMe(w http.ResponseWriter, r *http.Request) {
	principal, ok := h.requireAccountDeletionPrincipal(w, r)
	if !ok {
		return
	}
	var req closeAccountRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !req.validate(w) {
		return
	}
	if _, err := h.deletion.Close(r.Context(), principal.UserID, principal.AuthTime,
		AccountClosure{Kind: ClosureDeactivation, ArchiveCircleIDs: *req.ArchiveCircleIDs}); err != nil {
		writeAccountClosureError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ClosureStatus handles GET /auth/me/closure.
func (h *Handler) ClosureStatus(w http.ResponseWriter, r *http.Request) {
	principal, ok := h.requireAccountDeletionPrincipal(w, r)
	if !ok {
		return
	}
	status, err := h.deletion.Status(r.Context(), principal.UserID)
	if err != nil {
		writeAccountClosureError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, status)
}

const accountPendingDeletion = "pending_deletion"

type accountDeletionResponse struct {
	Status     string    `json:"status"`
	EraseAfter time.Time `json:"erase_after"`
}

// closeAccountRequest names every owned active circle to archive. The list is
// required even when empty, so that a person with circles never closes blindly.
type closeAccountRequest struct {
	Confirm          bool         `json:"confirm"`
	ArchiveCircleIDs *[]uuid.UUID `json:"archive_circle_ids"`
}

func (req closeAccountRequest) validate(w http.ResponseWriter) bool {
	if !requireConfirmation(w, req.Confirm) {
		return false
	}
	if req.ArchiveCircleIDs == nil || hasDuplicates(*req.ArchiveCircleIDs) {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"archive_circle_ids": "must list each owned active circle once"})
		return false
	}
	return true
}

func hasDuplicates(ids []uuid.UUID) bool {
	seen := make(map[uuid.UUID]struct{}, len(ids))
	for _, id := range ids {
		seen[id] = struct{}{}
	}
	return len(seen) != len(ids)
}

func writeAccountClosureError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrRecentReauthentication), errors.Is(err, ErrAccountDeleted):
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	case errors.Is(err, ErrNameAnswerRequired):
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"keep_name": "is required"})
	case errors.Is(err, ErrAccountActiveSession):
		phttp.WriteError(w, httpconst.ErrorCodeAccountInSession, httpconst.ErrorMessageAccountInSession, http.StatusConflict)
	case errors.Is(err, ErrOwnedCircleActiveSession):
		phttp.WriteError(w, httpconst.ErrorCodeCircleSessionActive, httpconst.ErrorMessageOwnedCircleSessionActive, http.StatusConflict)
	case errors.Is(err, ErrCirclesUnsettled):
		phttp.WriteError(w, httpconst.ErrorCodeCirclesUnsettled, httpconst.ErrorMessageCirclesUnsettled, http.StatusConflict)
	case errors.Is(err, ErrAccountIneligible):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageAccountDeletionBlocked, http.StatusConflict)
	default:
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
	}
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

func requireConfirmation(w http.ResponseWriter, confirmed bool) bool {
	if !confirmed {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{"confirm": "must be true"})
	}
	return confirmed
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

	if refuseSignIn(w, principal) {
		return
	}

	result, err := h.service.Register(r.Context(), RegisterInput{
		FirebaseUID:       principal.FirebaseUID,
		Email:             principal.Email,
		DisplayName:       displayName,
		PreferredLanguage: language,
		AuthTime:          principal.AuthTime,
		TokensValidAfter:  principal.TokensValidAfter,
	})
	if err != nil {
		if writeSignInRefusal(w, err) {
			return
		}
		if errors.Is(err, ErrDuplicateEmail) {
			phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageEmailAlreadyRegistered, http.StatusConflict)
			return
		}
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}

	status := http.StatusCreated
	if !result.Created {
		status = http.StatusConflict
	}
	phttp.WriteJSON(w, status, result.Response)
}

// CreateSession handles POST /auth/sessions behind RequireVerifiedFirebase. It
// finds the account itself, because a closed account may be restored.
func (h *Handler) CreateSession(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}

	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.FirebaseUID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}

	var req CreateBackendSessionRequest
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}
	deviceName, ok := validDeviceName(w, req.DeviceName)
	if !ok {
		return
	}

	if refuseSignIn(w, principal) {
		return
	}

	response, err := h.service.SignIn(r.Context(), principal, deviceName, false)
	if errors.Is(err, ErrAccountNotRegistered) {
		phttp.WriteError(w, httpconst.ErrorCodeAccountNotRegistered, httpconst.ErrorMessageAccountNotRegistered, http.StatusNotFound)
		return
	}
	if err != nil {
		if !writeSignInRefusal(w, err) {
			phttp.RecordError(w, err)
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		}
		return
	}
	phttp.WriteJSON(w, http.StatusOK, response)
}

// Reactivate handles POST /auth/reactivation: it cancels a pending deletion
// after the person confirms it, and starts a session.
func (h *Handler) Reactivate(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}
	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.FirebaseUID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	var req struct {
		Confirm    bool   `json:"confirm"`
		DeviceName string `json:"device_name"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !requireConfirmation(w, req.Confirm) {
		return
	}
	deviceName, ok := validDeviceName(w, req.DeviceName)
	if !ok {
		return
	}

	if refuseSignIn(w, principal) {
		return
	}

	response, err := h.service.SignIn(r.Context(), principal, deviceName, true)
	switch {
	case err == nil:
		phttp.WriteJSON(w, http.StatusOK, response)
	case errors.Is(err, ErrNotPendingDeletion):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageAccountNotPendingDeletion, http.StatusConflict)
	case !writeSignInRefusal(w, err):
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
	}
}

// DeleteClosedAccount handles POST /auth/closed-account/deletion: a person whose
// account app staff closed asks for their data to be erased. The account stays
// closed.
func (h *Handler) DeleteClosedAccount(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.closed == nil || h.audit == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}
	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.FirebaseUID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	var req struct {
		Confirm bool `json:"confirm"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !requireConfirmation(w, req.Confirm) {
		return
	}
	// The person cannot cancel this deletion, so an old sign-in is not enough.
	if age := time.Since(principal.AuthTime); principal.AuthTime.IsZero() || age < 0 || age > recentAuthenticationWindow {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	userID, eraseAfter, err := h.closed.RequestErasureWhileClosed(r.Context(), principal.FirebaseUID)
	switch {
	case err == nil:
		h.audit.Log(r.Context(), logging.AccountClosureEvent(userID, true))
		phttp.WriteJSON(w, http.StatusAccepted, accountDeletionResponse{Status: accountPendingDeletion, EraseAfter: eraseAfter.UTC()})
	case errors.Is(err, ErrNotClosedByStaff):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageAccountNotClosedByStaff, http.StatusConflict)
	case errors.Is(err, ErrAccountDeleted):
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	default:
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
	}
}

func validDeviceName(w http.ResponseWriter, raw string) (*string, bool) {
	trimmed := strings.TrimSpace(raw)
	if trimmed == "" {
		return nil, true
	}
	if utf8.RuneCountInString(trimmed) > deviceNameMaxLen {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{
			httpconst.FieldDeviceName: httpconst.ErrorMessageDeviceNameTooLong,
		})
		return nil, false
	}
	return &trimmed, true
}

type pendingDeletionResponse struct {
	Error      phttp.ErrorBody `json:"error"`
	EraseAfter time.Time       `json:"erase_after"`
}

type closedByStaffResponse struct {
	Error       phttp.ErrorBody `json:"error"`
	Reason      string          `json:"reason,omitempty"`
	Explanation string          `json:"explanation,omitempty"`
	ClosedAt    *time.Time      `json:"closed_at,omitempty"`
	EraseAfter  *time.Time      `json:"erase_after,omitempty"`
	Language    string          `json:"preferred_language,omitempty"`
}

func newClosedByStaffResponse(closed *ClosedByStaffError) closedByStaffResponse {
	response := closedByStaffResponse{
		Error:       phttp.ErrorBody{Code: httpconst.ErrorCodeAccountClosedByStaff, Message: httpconst.ErrorMessageAccountClosedByStaff},
		Reason:      closed.Reason,
		Explanation: closed.Explanation,
		Language:    closed.Language,
	}
	if !closed.ClosedAt.IsZero() {
		closedAt := closed.ClosedAt.UTC()
		response.ClosedAt = &closedAt
	}
	if closed.EraseAfter != nil {
		eraseAfter := closed.EraseAfter.UTC()
		response.EraseAfter = &eraseAfter
	}
	return response
}

// refuseSignIn answers a verified sign-in that may not open, create or restore
// an account. It runs before any account is looked up, so its answer says
// nothing about one. The deletion of a closed account does not use it: the
// person keeps that right.
func refuseSignIn(w http.ResponseWriter, principal AuthPrincipal) bool {
	switch {
	case principal.signInEnded():
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	case principal.GoogleEmailChanged:
		phttp.WriteError(w, httpconst.ErrorCodeGoogleEmailChanged, httpconst.ErrorMessageGoogleEmailChanged, http.StatusForbidden)
	default:
		return false
	}
	return true
}

// writeSignInRefusal answers a sign-in that ended or could not be confirmed
// while its session was stored, or that reached a closed account. A
// refusal looks the same as an unknown account, except to a sign-in made after
// a deletion request, which learns the erasure date, and to one that app staff
// closed, which learns why.
func writeSignInRefusal(w http.ResponseWriter, err error) bool {
	var pending *PendingDeletionError
	var closed *ClosedByStaffError
	switch {
	case errors.As(err, &closed):
		phttp.WriteJSON(w, http.StatusForbidden, newClosedByStaffResponse(closed))
	case errors.As(err, &pending):
		phttp.WriteJSON(w, http.StatusForbidden, pendingDeletionResponse{
			Error:      phttp.ErrorBody{Code: httpconst.ErrorCodeAccountPendingDeletion, Message: httpconst.ErrorMessageAccountPendingDeletion},
			EraseAfter: pending.EraseAfter.UTC(),
		})
	case errors.Is(err, ErrRevokedToken):
		// The cause may also hold a failed revocation of the new session.
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	case errors.Is(err, ErrAccountDeleted):
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	case errors.Is(err, ErrRevocationCheckUnavailable):
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
	default:
		return false
	}
	return true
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
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// LogoutAll handles POST /auth/logout-all: it signs the person out of every
// device, this one too. It answers 204 only after all of it is done.
func (h *Handler) LogoutAll(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		return
	}
	principal, ok := CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	var req struct {
		Confirm bool `json:"confirm"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) || !requireConfirmation(w, req.Confirm) {
		return
	}
	if err := h.service.LogoutAll(r.Context(), principal); err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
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
		if err := h.tokens.UpsertDeviceToken(r.Context(), DeviceToken{
			UserID: principal.UserID, SessionID: strings.TrimSpace(r.Header.Get(httpconst.HeaderSessionID)),
			Token: req.Token, Platform: req.Platform, Label: label,
		}); err != nil {
			if errors.Is(err, ErrSessionNotActive) {
				phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
				return
			}
			phttp.RecordError(w, err)
			phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
			return
		}
	} else if err := h.tokens.DeleteDeviceToken(r.Context(), principal.UserID, req.Token); err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	if register {
		w.WriteHeader(http.StatusOK)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
