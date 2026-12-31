package home

import (
	"context"
	"net/http"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// Reader returns one person's Home.
type Reader interface {
	Get(ctx context.Context, userID string) (Home, error)
}

// Handler serves Home.
type Handler struct{ reader Reader }

// NewHandler constructs the Home HTTP handler.
func NewHandler(reader Reader) *Handler { return &Handler{reader: reader} }

// GetMine serves GET /api/v1/users/me/home. It takes no parameter, so nobody can
// ask for the Home of another person.
func (h *Handler) GetMine(w http.ResponseWriter, r *http.Request) {
	w.Header().Set(httpconst.HeaderCacheControl, httpconst.CacheControlNoStore)
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	home, err := h.reader.Get(r.Context(), principal.UserID)
	if err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, home)
}
