package profile

import (
	"context"
	"errors"
	"fmt"
	"net/http"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// CurrentTermsVersion names what the app's agreement screen shows now: the
// terms of use, the privacy policy and the consent to the use of personal
// data (OQ-078, ADR-043). The texts live in the app; change both together,
// and the app asks everyone to accept the new version.
const CurrentTermsVersion = "2026-12-26"

// ErrUnknownTermsVersion refuses any version but CurrentTermsVersion, so an
// old app cannot record terms the person was never shown.
var ErrUnknownTermsVersion = errors.New("unknown terms of use version")

// TermsStore keeps the accepted terms version on the account.
type TermsStore interface {
	// AcceptTerms stores version and reports whether anything changed;
	// auth.ErrUserNotFound means the account is closed or unknown.
	AcceptTerms(ctx context.Context, userID, version string) (bool, error)
}

// SetTermsStore enables PUT /auth/me/terms.
func (s *Service) SetTermsStore(store TermsStore) {
	s.terms = store
}

// AcceptTerms records that the caller accepted the current terms of use. A
// repeat succeeds and keeps the first acceptance time.
func (s *Service) AcceptTerms(ctx context.Context, userID, version string) error {
	if version != CurrentTermsVersion {
		return ErrUnknownTermsVersion
	}
	if s.terms == nil {
		return errors.New("accept terms: terms store is not configured")
	}
	changed, err := s.terms.AcceptTerms(ctx, userID, version)
	if err != nil {
		return fmt.Errorf("accept terms: %w", err)
	}
	if changed {
		s.audit.Log(ctx, logging.ProfileUpdateEvent(userID, []string{httpconst.FieldTermsVersion}))
	}
	return nil
}

// AcceptTermsRequest is the payload for PUT /auth/me/terms.
type AcceptTermsRequest struct {
	Version string `json:"version"`
}

// AcceptTerms handles PUT /auth/me/terms.
func (h *Handler) AcceptTerms(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.service == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageProfileHandlerNotConfigured, http.StatusInternalServerError)
		return
	}
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	var req AcceptTermsRequest
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}
	err := h.service.AcceptTerms(r.Context(), principal.UserID, req.Version)
	switch {
	case err == nil:
		w.WriteHeader(http.StatusNoContent)
	case errors.Is(err, ErrUnknownTermsVersion):
		phttp.WriteError(w, httpconst.ErrorCodeTermsVersionUnknown, httpconst.ErrorMessageTermsVersionUnknown, http.StatusUnprocessableEntity)
	case errors.Is(err, auth.ErrUserNotFound):
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
	default:
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
}
