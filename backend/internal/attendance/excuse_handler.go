package attendance

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"time"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/google/uuid"
)

const (
	defaultExcuseLimit = 20
	maxExcuseLimit     = 100
)

// ExcuseCommands is the handler-facing excuse surface.
type ExcuseCommands interface {
	Submit(context.Context, ExcuseSubmission) (ExcuseRequest, error)
	Edit(context.Context, ExcuseEdit) (ExcuseRequest, error)
	Decide(context.Context, ExcuseVerdict) (ExcuseRequest, error)
	Get(ctx context.Context, callerID, requestID string) (ExcuseRequest, error)
	List(ctx context.Context, callerID, circleID string, filter ExcuseFilter) (ExcuseRequestPage, error)
}

// ExcuseHandler exposes excuse requests and decisions.
type ExcuseHandler struct {
	commands ExcuseCommands
}

// NewExcuseHandler constructs the excuse HTTP handler.
func NewExcuseHandler(commands ExcuseCommands) *ExcuseHandler {
	return &ExcuseHandler{commands: commands}
}

// CreateExcuseRequest serves POST /api/v1/circles/{circleId}/excuse-requests.
func (h *ExcuseHandler) CreateExcuseRequest(w http.ResponseWriter, r *http.Request) {
	callerID, circleID, ok := excuseCircleCaller(w, r)
	if !ok {
		return
	}
	var body struct {
		Target ExcuseTarget `json:"target"`
		Reason string       `json:"reason"`
	}
	if !phttp.DecodeJSONBody(w, r, &body) {
		return
	}
	target, err := body.Target.key()
	if err != nil {
		writeExcuseError(w, r, err)
		return
	}
	request, err := h.commands.Submit(r.Context(), ExcuseSubmission{StudentID: callerID, CircleID: circleID, Target: target, Reason: body.Reason})
	respondExcuse(w, r, http.StatusCreated, request, err)
}

// ListExcuseRequests serves GET /api/v1/circles/{circleId}/excuse-requests.
func (h *ExcuseHandler) ListExcuseRequests(w http.ResponseWriter, r *http.Request) {
	callerID, circleID, ok := excuseCircleCaller(w, r)
	if !ok {
		return
	}
	query := excuseQuery{values: r.URL.Query(), errors: map[string]string{}}
	filter := query.filter()
	if len(query.errors) > 0 {
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, query.errors)
		return
	}
	page, err := h.commands.List(r.Context(), callerID, circleID, filter)
	respondExcuse(w, r, http.StatusOK, page, err)
}

// GetExcuseRequest serves GET /api/v1/excuse-requests/{requestId}.
func (h *ExcuseHandler) GetExcuseRequest(w http.ResponseWriter, r *http.Request) {
	callerID, requestID, ok := excuseRequestCaller(w, r)
	if !ok {
		return
	}
	request, err := h.commands.Get(r.Context(), callerID, requestID)
	respondExcuse(w, r, http.StatusOK, request, err)
}

// UpdateExcuseRequest serves PATCH /api/v1/excuse-requests/{requestId}.
func (h *ExcuseHandler) UpdateExcuseRequest(w http.ResponseWriter, r *http.Request) {
	callerID, requestID, ok := excuseRequestCaller(w, r)
	if !ok {
		return
	}
	var body struct {
		Reason          string `json:"reason"`
		ExpectedVersion int64  `json:"expected_version"`
	}
	if !phttp.DecodeJSONBody(w, r, &body) {
		return
	}
	request, err := h.commands.Edit(r.Context(), ExcuseEdit{ActorID: callerID, RequestID: requestID, Reason: body.Reason, ExpectedVersion: body.ExpectedVersion})
	respondExcuse(w, r, http.StatusOK, request, err)
}

// DecideExcuseRequest serves POST /api/v1/excuse-requests/{requestId}/decisions.
func (h *ExcuseHandler) DecideExcuseRequest(w http.ResponseWriter, r *http.Request) {
	callerID, requestID, ok := excuseRequestCaller(w, r)
	if !ok {
		return
	}
	var body struct {
		Decision        ExcuseStatus `json:"decision"`
		ExpectedVersion int64        `json:"expected_version"`
	}
	if !phttp.DecodeJSONBody(w, r, &body) {
		return
	}
	request, err := h.commands.Decide(r.Context(), ExcuseVerdict{ActorID: callerID, RequestID: requestID, Decision: body.Decision, ExpectedVersion: body.ExpectedVersion})
	respondExcuse(w, r, http.StatusOK, request, err)
}

func excuseCircleCaller(w http.ResponseWriter, r *http.Request) (callerID, circleID string, ok bool) {
	if callerID, ok = attendanceActor(w, r); !ok {
		return "", "", false
	}
	circleID, ok = attendancePathUUID(w, r, "circleId", httpconst.FieldCircleID)
	return callerID, circleID, ok
}

// excuseRequestCaller reports an ID that cannot exist like an unknown one.
func excuseRequestCaller(w http.ResponseWriter, r *http.Request) (callerID, requestID string, ok bool) {
	if callerID, ok = attendanceActor(w, r); !ok {
		return "", "", false
	}
	id, err := uuid.Parse(r.PathValue("requestId"))
	if err != nil {
		writeExcuseError(w, r, ErrExcuseNotFound)
		return "", "", false
	}
	return callerID, id.String(), true
}

// key accepts exactly one kind of target.
func (t ExcuseTarget) key() (ExcuseKey, error) {
	invalid := &InvalidExcuseError{Field: httpconst.FieldTarget, Message: httpconst.ErrorMessageExcuseTargetInvalid}
	if t.SessionID != nil {
		sessionID, err := uuid.Parse(*t.SessionID)
		if err != nil || t.ScheduleID != nil || t.OriginalLocalDate != nil {
			return ExcuseKey{}, invalid
		}
		return ExcuseKey{SessionID: sessionID.String()}, nil
	}
	if t.ScheduleID == nil || t.OriginalLocalDate == nil {
		return ExcuseKey{}, invalid
	}
	scheduleID, idErr := uuid.Parse(*t.ScheduleID)
	date, dateErr := time.Parse(time.DateOnly, *t.OriginalLocalDate)
	if idErr != nil || dateErr != nil {
		return ExcuseKey{}, invalid
	}
	return ExcuseKey{ScheduleID: scheduleID.String(), Date: date}, nil
}

// excuseQuery parses list parameters and collects one message per bad field.
type excuseQuery struct {
	values url.Values
	errors map[string]string
}

func (q excuseQuery) filter() ExcuseFilter {
	return ExcuseFilter{Status: q.status(), Target: q.target(), Limit: q.limit(), After: q.cursor()}
}

func (q excuseQuery) status() *ExcuseStatus {
	status := ExcuseStatus(q.values.Get(httpconst.FieldStatus))
	switch status {
	case "":
		return nil
	case ExcusePending, ExcuseApproved, ExcuseRejected:
	default:
		q.errors[httpconst.FieldStatus] = httpconst.ErrorMessageExcuseStatusInvalid
	}
	return &status
}

func (q excuseQuery) limit() int {
	raw := q.values.Get(httpconst.FieldLimit)
	if raw == "" {
		return defaultExcuseLimit
	}
	limit, err := strconv.Atoi(raw)
	if err != nil || limit < 1 || limit > maxExcuseLimit {
		q.errors[httpconst.FieldLimit] = httpconst.ErrorMessageExcuseLimitInvalid
	}
	return limit
}

func (q excuseQuery) cursor() *ExcuseCursor {
	raw := q.values.Get(httpconst.FieldCursor)
	if raw == "" {
		return nil
	}
	cursor, err := ParseExcuseCursor(raw)
	if err != nil {
		q.errors[httpconst.FieldCursor] = httpconst.ErrorMessageExcuseCursorInvalid
	}
	return &cursor
}

func (q excuseQuery) target() *ExcuseKey {
	session, schedule, date := q.values.Get(httpconst.FieldSessionID), q.values.Get(httpconst.FieldScheduleID), q.values.Get(httpconst.FieldOriginalLocalDate)
	if session == "" && schedule == "" && date == "" {
		return nil
	}
	if (schedule == "") != (date == "") || (session != "" && schedule != "") {
		q.errors[httpconst.FieldScheduleID] = httpconst.ErrorMessageExcuseOccurrenceInvalid
		return nil
	}
	if session != "" {
		return &ExcuseKey{SessionID: q.id(session, httpconst.FieldSessionID)}
	}
	day, err := time.Parse(time.DateOnly, date)
	if err != nil {
		q.errors[httpconst.FieldOriginalLocalDate] = httpconst.ErrorMessageExcuseDateInvalid
	}
	return &ExcuseKey{ScheduleID: q.id(schedule, httpconst.FieldScheduleID), Date: day}
}

func (q excuseQuery) id(raw, field string) string {
	id, err := uuid.Parse(raw)
	if err != nil {
		q.errors[field] = httpconst.ErrorMessageExcuseIDInvalid
		return ""
	}
	return id.String()
}

func respondExcuse(w http.ResponseWriter, r *http.Request, status int, body any, err error) {
	if err != nil {
		writeExcuseError(w, r, err)
		return
	}
	phttp.WriteJSON(w, status, body)
}

func writeExcuseError(w http.ResponseWriter, r *http.Request, err error) {
	var invalid *InvalidExcuseError
	switch {
	case errors.As(err, &invalid):
		phttp.WriteJSON(w, http.StatusUnprocessableEntity, phttp.ErrorEnvelope{Error: phttp.ErrorBody{
			Code: httpconst.ErrorCodeValidationFailed, Message: httpconst.ErrorMessageValidationFailed,
			Fields: map[string]string{invalid.Field: invalid.Message},
		}})
	case errors.Is(err, ErrExcuseForbidden):
		phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
	case errors.Is(err, ErrExcuseNotFound):
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorMessageExcuseNotFound, http.StatusNotFound)
	case errors.Is(err, ErrExcuseExists):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageExcuseExists, http.StatusConflict)
	case errors.Is(err, ErrExcuseConflict):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageExcuseChanged, http.StatusConflict)
	default:
		slog.ErrorContext(r.Context(), "excuse request failed", "route", r.Pattern, "error", err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
}
