package realtime

import (
	"net/http"
	"strings"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// Handler exposes the generic realtime ticket endpoint.
type Handler struct{ tickets *TicketService }

// NewHandler constructs a realtime HTTP handler.
func NewHandler(tickets *TicketService) *Handler { return &Handler{tickets: tickets} }

// CreateTicket issues a no-store ticket for the authenticated caller.
func (h *Handler) CreateTicket(w http.ResponseWriter, r *http.Request) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	if h == nil || h.tickets == nil {
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	// Trimmed as the auth middleware reads it, so both see the same session.
	sessionID := strings.TrimSpace(r.Header.Get(httpconst.HeaderSessionID))
	ticket, err := h.tickets.IssueForSession(r.Context(), principal.UserID, sessionID)
	if err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Pragma", "no-cache")
	phttp.WriteJSON(w, http.StatusOK, map[string]any{"token": ticket.Token, "expires_at": ticket.ExpiresAt.Format(time.RFC3339)})
}
