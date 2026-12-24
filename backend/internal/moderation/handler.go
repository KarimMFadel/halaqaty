package moderation

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"strconv"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

const (
	defaultPageSize = 20
	maxPageSize     = 50
)

// Commands is what the handler needs from Service.
type Commands interface {
	IsStaff(ctx context.Context, userID uuid.UUID) (bool, error)
	ListReports(ctx context.Context, staffID uuid.UUID, reviewed bool, after *cursor, limit int) (ReportPage, error)
	OpenReport(ctx context.Context, staffID, reportID uuid.UUID) (Report, error)
	Decide(ctx context.Context, staffID, reportID uuid.UUID, decision Decision) (Report, error)
	Reverse(ctx context.Context, staffID, actionID uuid.UUID, note string) error
	ListWarnings(ctx context.Context, userID uuid.UUID) ([]Warning, error)
	AcknowledgeWarning(ctx context.Context, userID, warningID uuid.UUID) error
}

// Handler exposes the staff routes and a person's own warnings.
type Handler struct{ service Commands }

// NewHandler constructs the handler.
func NewHandler(service Commands) *Handler { return &Handler{service: service} }

// StaffOnly refuses everybody who is not app staff now. It reads the mark on
// every request, so removing it acts at once.
func (h *Handler) StaffOnly(next http.HandlerFunc) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		userID, ok := caller(w, r)
		if !ok {
			return
		}
		staff, err := h.service.IsStaff(r.Context(), userID)
		if err != nil {
			writeError(w, r, err)
			return
		}
		if !staff {
			phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
			return
		}
		next(w, r)
	})
}

// ListReports handles GET /staff/reports.
func (h *Handler) ListReports(w http.ResponseWriter, r *http.Request) {
	staffID, ok := caller(w, r)
	if !ok {
		return
	}
	query := r.URL.Query()
	status := query.Get("status")
	if status != "" && status != "open" && status != "reviewed" {
		writeUnprocessable(w, "status", "must be open or reviewed")
		return
	}
	limit := defaultPageSize
	if raw := query.Get("limit"); raw != "" {
		var err error
		if limit, err = strconv.Atoi(raw); err != nil || limit < 1 || limit > maxPageSize {
			writeUnprocessable(w, "limit", "must be between 1 and 50")
			return
		}
	}
	var after *cursor
	if token := query.Get("cursor"); token != "" {
		var err error
		if after, err = parseCursor(token); err != nil {
			writeUnprocessable(w, "cursor", "is not valid")
			return
		}
	}
	page, err := h.service.ListReports(r.Context(), staffID, status == "reviewed", after, limit)
	if err != nil {
		writeError(w, r, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, page)
}

// GetReport handles GET /staff/reports/{reportId}.
func (h *Handler) GetReport(w http.ResponseWriter, r *http.Request) {
	staffID, reportID, ok := callerAndID(w, r, "reportId")
	if !ok {
		return
	}
	report, err := h.service.OpenReport(r.Context(), staffID, reportID)
	if err != nil {
		writeError(w, r, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, report)
}

// DecideReport handles POST /staff/reports/{reportId}/decision.
func (h *Handler) DecideReport(w http.ResponseWriter, r *http.Request) {
	staffID, reportID, ok := callerAndID(w, r, "reportId")
	if !ok {
		return
	}
	var decision Decision
	if !phttp.DecodeJSONBody(w, r, &decision) {
		return
	}
	report, err := h.service.Decide(r.Context(), staffID, reportID, decision)
	if err != nil {
		writeError(w, r, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, report)
}

// ReverseAction handles POST /staff/account-actions/{actionId}/reversal.
func (h *Handler) ReverseAction(w http.ResponseWriter, r *http.Request) {
	staffID, actionID, ok := callerAndID(w, r, "actionId")
	if !ok {
		return
	}
	var req struct {
		Note string `json:"note"`
	}
	if !phttp.DecodeJSONBody(w, r, &req) {
		return
	}
	if err := h.service.Reverse(r.Context(), staffID, actionID, req.Note); err != nil {
		writeError(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListMyWarnings handles GET /users/me/warnings.
func (h *Handler) ListMyWarnings(w http.ResponseWriter, r *http.Request) {
	userID, ok := caller(w, r)
	if !ok {
		return
	}
	warnings, err := h.service.ListWarnings(r.Context(), userID)
	if err != nil {
		writeError(w, r, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, struct {
		Data []Warning `json:"data"`
	}{warnings})
}

// AcknowledgeWarning handles POST /users/me/warnings/{warningId}/acknowledgement.
func (h *Handler) AcknowledgeWarning(w http.ResponseWriter, r *http.Request) {
	userID, warningID, ok := callerAndID(w, r, "warningId")
	if !ok {
		return
	}
	if err := h.service.AcknowledgeWarning(r.Context(), userID, warningID); err != nil {
		writeError(w, r, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func caller(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	userID, err := uuid.Parse(principal.UserID)
	if !ok || err != nil {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return uuid.Nil, false
	}
	return userID, true
}

func callerAndID(w http.ResponseWriter, r *http.Request, name string) (userID, id uuid.UUID, ok bool) {
	if userID, ok = caller(w, r); !ok {
		return uuid.Nil, uuid.Nil, false
	}
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		writeError(w, r, ErrNotFound)
		return uuid.Nil, uuid.Nil, false
	}
	return userID, id, true
}

func writeUnprocessable(w http.ResponseWriter, field, message string) {
	phttp.WriteJSON(w, http.StatusUnprocessableEntity, phttp.ErrorEnvelope{Error: phttp.ErrorBody{
		Code: httpconst.ErrorCodeValidationFailed, Message: httpconst.ErrorMessageValidationFailed,
		Fields: map[string]string{field: message},
	}})
}

func writeError(w http.ResponseWriter, r *http.Request, err error) {
	conflict := func(code, message string) { phttp.WriteError(w, code, message, http.StatusConflict) }
	switch {
	case errors.Is(err, ErrNotFound), errors.Is(err, auth.ErrAccountDeleted):
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorMessageReportNotFound, http.StatusNotFound)
	case errors.Is(err, ErrInvalidDecision):
		writeUnprocessable(w, "decision", "the decision, reason, or text is not valid")
	case errors.Is(err, ErrReportReviewed):
		conflict(httpconst.ErrorCodeReportReviewed, httpconst.ErrorMessageReportReviewed)
	case errors.Is(err, ErrClosureNeedsWarning):
		conflict(httpconst.ErrorCodeClosureNeedsWarning, httpconst.ErrorMessageClosureNeedsWarning)
	case errors.Is(err, ErrNotReversible):
		conflict(httpconst.ErrorCodeActionNotReversible, httpconst.ErrorMessageActionNotReversible)
	case errors.Is(err, auth.ErrStaffAccount):
		conflict(httpconst.ErrorCodeStaffAccount, httpconst.ErrorMessageStaffAccount)
	case errors.Is(err, auth.ErrAlreadyClosedByStaff):
		conflict(httpconst.ErrorCodeAccountClosedByStaff, httpconst.ErrorMessageAccountClosedByStaff)
	case errors.Is(err, auth.ErrOwnedCirclesChanged):
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
	default:
		slog.ErrorContext(r.Context(), "moderation request failed", "route", r.Pattern, "error", err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
}
