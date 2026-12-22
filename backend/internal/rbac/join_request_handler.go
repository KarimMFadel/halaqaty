package rbac

import (
	"net/http"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

func (h *Handler) principalID(w http.ResponseWriter, r *http.Request) (string, bool) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	if h == nil || h.service == nil || !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return "", false
	}
	return principal.UserID, true
}

// ListJoinRequests handles GET /circles/{circleId}/join-requests.
func (h *Handler) ListJoinRequests(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.principalID(w, r)
	if !ok {
		return
	}
	requests, err := h.service.ListJoinRequests(r.Context(), userID, r.PathValue("circleId"))
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, requests)
}

// AcceptJoinRequest handles POST /circles/{circleId}/join-requests/{requestId}/accept.
func (h *Handler) AcceptJoinRequest(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.principalID(w, r)
	if !ok {
		return
	}
	request, err := h.service.AcceptJoinRequest(r.Context(), userID, r.PathValue("circleId"), r.PathValue("requestId"))
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, request)
}

// DeclineJoinRequest handles POST /circles/{circleId}/join-requests/{requestId}/decline.
func (h *Handler) DeclineJoinRequest(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.principalID(w, r)
	if !ok {
		return
	}
	request, err := h.service.DeclineJoinRequest(r.Context(), userID, r.PathValue("circleId"), r.PathValue("requestId"))
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, request)
}

// ListMyJoinRequests handles GET /users/me/join-requests.
func (h *Handler) ListMyJoinRequests(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.principalID(w, r)
	if !ok {
		return
	}
	requests, err := h.service.ListMyJoinRequests(r.Context(), userID)
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, requests)
}

// CancelMyJoinRequest handles DELETE /circles/{circleId}/join-requests/mine.
func (h *Handler) CancelMyJoinRequest(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.principalID(w, r)
	if !ok {
		return
	}
	if err := h.service.CancelMyJoinRequest(r.Context(), userID, r.PathValue("circleId")); err != nil {
		writeServiceError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}
