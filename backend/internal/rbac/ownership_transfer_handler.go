package rbac

import (
	"net/http"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// signedInCaller returns the caller's user ID, or answers 401.
func (h *Handler) signedInCaller(w http.ResponseWriter, r *http.Request) (string, bool) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	if h == nil || h.service == nil || !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return "", false
	}
	return principal.UserID, true
}

// CreateOwnershipTransfer handles POST /circles/{circleId}/ownership-transfer.
func (h *Handler) CreateOwnershipTransfer(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	var request CreateOwnershipTransferRequest
	if !phttp.DecodeJSONBody(w, r, &request) {
		return
	}
	transfer, err := h.service.CreateOwnershipTransfer(r.Context(), userID, r.PathValue("circleId"), request.RecipientUserID)
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusCreated, transfer)
}

// CancelOwnershipTransfer handles DELETE /circles/{circleId}/ownership-transfer.
func (h *Handler) CancelOwnershipTransfer(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	if err := h.service.CancelOwnershipTransfer(r.Context(), userID, r.PathValue("circleId")); err != nil {
		writeServiceError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListMyOwnershipTransfers handles GET /users/me/ownership-transfers.
func (h *Handler) ListMyOwnershipTransfers(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	transfers, err := h.service.ListMyOwnershipTransfers(r.Context(), userID)
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, transfers)
}

// AcceptOwnershipTransfer handles POST /ownership-transfers/{transferId}/accept.
func (h *Handler) AcceptOwnershipTransfer(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	transfer, err := h.service.AcceptOwnershipTransfer(r.Context(), userID, r.PathValue("transferId"))
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, transfer)
}

// RefuseOwnershipTransfer handles POST /ownership-transfers/{transferId}/refuse.
func (h *Handler) RefuseOwnershipTransfer(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	if err := h.service.RefuseOwnershipTransfer(r.Context(), userID, r.PathValue("transferId")); err != nil {
		writeServiceError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
