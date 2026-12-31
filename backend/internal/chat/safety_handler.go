package chat

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// ChatSafetyService is the HTTP seam for report and block (ADR-042).
type ChatSafetyService interface {
	ReportMessage(ctx context.Context, reporterID, messageID uuid.UUID, reason ReportReason, note string) error
	ReportPerson(ctx context.Context, reporterID, personID uuid.UUID, reason ReportReason, note string) error
	Block(ctx context.Context, blockerID, blockedID uuid.UUID) error
	Unblock(ctx context.Context, blockerID, blockedID uuid.UUID) error
	ListBlocks(ctx context.Context, blockerID uuid.UUID) ([]BlockedPerson, error)
}

// SafetyHandler exposes report and block. App staff read reports through the
// moderation package (ADR-045).
type SafetyHandler struct {
	service ChatSafetyService
}

// NewSafetyHandler constructs the report and block handler.
func NewSafetyHandler(service ChatSafetyService) *SafetyHandler {
	return &SafetyHandler{service: service}
}

type reportRequest struct {
	MessageID *string `json:"message_id"`
	UserID    *string `json:"user_id"`
	Reason    string  `json:"reason"`
	Note      string  `json:"note"`
}

type blockedPersonResponse struct {
	UserID      string  `json:"user_id"`
	DisplayName *string `json:"display_name"`
	BlockedAt   string  `json:"blocked_at"`
}

type blockListResponse struct {
	Data []blockedPersonResponse `json:"data"`
}

// CreateReport stores a report about one message or one person.
func (h *SafetyHandler) CreateReport(w http.ResponseWriter, r *http.Request) {
	callerID, ok := safetyCaller(w, r)
	if !ok {
		return
	}
	var request reportRequest
	if !phttp.DecodeJSONBody(w, r, &request) {
		return
	}
	if (request.MessageID == nil) == (request.UserID == nil) {
		writeFieldUnprocessable(w, httpconst.FieldMessageID, httpconst.ErrorMessageChatReportTargetInvalid)
		return
	}
	reason := ReportReason(request.Reason)
	if _, err := validateReport(reason, ""); err != nil {
		writeFieldUnprocessable(w, httpconst.FieldReason, httpconst.ErrorMessageChatReportReasonInvalid)
		return
	}
	if _, err := validateReport(reason, request.Note); err != nil {
		writeFieldUnprocessable(w, httpconst.FieldNote, httpconst.ErrorMessageChatReportNoteInvalid)
		return
	}
	var err error
	if request.MessageID != nil {
		messageID, parseErr := uuid.Parse(*request.MessageID)
		if parseErr != nil {
			writeFieldUnprocessable(w, httpconst.FieldMessageID, httpconst.ErrorMessageChatMessageIDInvalid)
			return
		}
		err = h.service.ReportMessage(r.Context(), callerID, messageID, reason, request.Note)
	} else {
		personID, parseErr := uuid.Parse(*request.UserID)
		if parseErr != nil || personID == callerID {
			writeFieldUnprocessable(w, httpconst.FieldUserID, httpconst.ErrorMessageChatUserIDInvalid)
			return
		}
		err = h.service.ReportPerson(r.Context(), callerID, personID, reason, request.Note)
	}
	if err != nil {
		writeSafetyError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

// ListBlocks returns the caller's blocked people.
func (h *SafetyHandler) ListBlocks(w http.ResponseWriter, r *http.Request) {
	callerID, ok := safetyCaller(w, r)
	if !ok {
		return
	}
	blocks, err := h.service.ListBlocks(r.Context(), callerID)
	if err != nil {
		writeSafetyError(w, err)
		return
	}
	response := blockListResponse{Data: make([]blockedPersonResponse, 0, len(blocks))}
	for _, block := range blocks {
		response.Data = append(response.Data, blockedPersonResponse{
			UserID:      block.UserID.String(),
			DisplayName: block.DisplayName,
			BlockedAt:   block.BlockedAt.UTC().Format(time.RFC3339Nano),
		})
	}
	phttp.WriteJSON(w, http.StatusOK, response)
}

// Block blocks the person in the path.
func (h *SafetyHandler) Block(w http.ResponseWriter, r *http.Request) {
	h.changeBlock(w, r, h.service.Block)
}

// Unblock removes the caller's block of the person in the path.
func (h *SafetyHandler) Unblock(w http.ResponseWriter, r *http.Request) {
	h.changeBlock(w, r, h.service.Unblock)
}

func (h *SafetyHandler) changeBlock(w http.ResponseWriter, r *http.Request, change func(context.Context, uuid.UUID, uuid.UUID) error) {
	callerID, ok := safetyCaller(w, r)
	if !ok {
		return
	}
	personID, err := uuid.Parse(r.PathValue("userId"))
	if err != nil || personID == callerID {
		writeFieldUnprocessable(w, httpconst.FieldUserID, httpconst.ErrorMessageChatUserIDInvalid)
		return
	}
	if err := change(r.Context(), callerID, personID); err != nil {
		writeSafetyError(w, err)
		return
	}
	w.WriteHeader(http.StatusNoContent)
}

func safetyCaller(w http.ResponseWriter, r *http.Request) (uuid.UUID, bool) {
	principal, ok := middleware.CurrentPrincipal(r.Context())
	if !ok {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return uuid.Nil, false
	}
	callerID, err := uuid.Parse(principal.UserID)
	if err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return uuid.Nil, false
	}
	return callerID, true
}

func writeSafetyError(w http.ResponseWriter, err error) {
	switch {
	case errors.Is(err, ErrSafetyTargetNotFound):
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorMessageChatSafetyTargetNotFound, http.StatusNotFound)
	case errors.Is(err, ErrInvalidReport):
		writeFieldUnprocessable(w, httpconst.FieldReason, httpconst.ErrorMessageChatReportReasonInvalid)
	default:
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
}
