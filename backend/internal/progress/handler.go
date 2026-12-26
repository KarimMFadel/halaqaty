package progress

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/google/uuid"
)

const (
	surahCount       = 114
	defaultPageLimit = 20
	maxPageLimit     = 100

	maxIdempotencyKeyLength = 128
)

// ScopedReader is the read surface behind the progress screens.
type ScopedReader interface {
	Map(ctx context.Context, scope Scope) (QuranMap, error)
	SurahDetail(ctx context.Context, scope Scope, surahID int, page Page) (SurahDetail, error)
	Recitation(ctx context.Context, scope Scope, id string) (Recitation, error)
	SessionHistory(ctx context.Context, scope Scope, filter SessionFilter, page Page) (SessionHistoryPage, error)
	CircleHistory(ctx context.Context, scope Scope, activeOnly bool, page Page) (CircleHistoryPage, error)
	DivisionCoverage(ctx context.Context, scope Scope, level DivisionLevel) (DivisionCoverageList, error)
	QuranDivisions(ctx context.Context) (QuranDivisions, error)
	Stats(ctx context.Context, scope Scope, filter StatsFilter) (Stats, error)
	CircleSummary(ctx context.Context, circle CircleScope) (CircleSummary, error)
	SurahInsights(ctx context.Context, circle CircleScope) (SurahInsights, error)
	SessionRecitations(ctx context.Context, circle CircleScope, sessionID string) (SessionRecitationList, error)
}

// AccessResolver decides what a caller may read through a circle.
type AccessResolver interface {
	ResolveStudent(ctx context.Context, access StudentAccess) (Scope, error)
	ResolveCircle(ctx context.Context, callerID, circleID string) (CircleScope, error)
	ResolveActiveCircle(ctx context.Context, callerID, circleID string) (CircleScope, error)
	FormerCircles(ctx context.Context, callerID string) (FormerCircleList, error)
}

// AssessmentRecorder stores a teacher's decisions.
type AssessmentRecorder interface {
	Assess(ctx context.Context, command AssessmentCommand) (Assessment, error)
}

// AssignmentStore keeps what students prepare for next time. It checks access.
type AssignmentStore interface {
	ListMine(ctx context.Context, studentID string) (MyAssignmentList, error)
	ListCircle(ctx context.Context, callerID, circleID string) (StudentAssignmentList, error)
	Update(ctx context.Context, command AssignmentCommand) (StudentAssignment, error)
}

// Handler serves the student's own progress and the staff view of a circle. It
// makes no access decision itself.
type Handler struct {
	reader      ScopedReader
	access      AccessResolver
	assessor    AssessmentRecorder
	assignments AssignmentStore
}

// NewHandler constructs the progress HTTP handler.
func NewHandler(reader ScopedReader, access AccessResolver, assessor AssessmentRecorder, assignments AssignmentStore) *Handler {
	return &Handler{reader: reader, access: access, assessor: assessor, assignments: assignments}
}

// GetMyProgress serves GET /api/v1/students/me/progress.
func (h *Handler) GetMyProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (QuranMap, error) {
		scope := Self(studentID, params.circleID())
		if params.invalid() {
			return QuranMap{}, errInvalidParams
		}
		return h.reader.Map(r.Context(), scope)
	})
}

// GetMyProgressStats serves GET /api/v1/students/me/progress/stats.
func (h *Handler) GetMyProgressStats(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (Stats, error) {
		scope, filter := Self(studentID, params.circleID()), params.statsFilter()
		if params.invalid() {
			return Stats{}, errInvalidParams
		}
		return h.reader.Stats(r.Context(), scope, filter)
	})
}

// GetMySurahProgress serves GET /api/v1/students/me/progress/surahs/{surahId}.
func (h *Handler) GetMySurahProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (SurahDetail, error) {
		scope, surahID, page := Self(studentID, params.circleID()), params.surahID(r.PathValue("surahId")), params.page()
		if params.invalid() {
			return SurahDetail{}, errInvalidParams
		}
		return h.reader.SurahDetail(r.Context(), scope, surahID, page)
	})
}

// GetMyRecitation serves GET /api/v1/students/me/recitations/{recitationId}.
// A malformed ID reads as missing, since the contract defines no 400 here.
func (h *Handler) GetMyRecitation(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(_ *params, studentID string) (Recitation, error) {
		id, err := uuid.Parse(r.PathValue("recitationId"))
		if err != nil {
			return Recitation{}, ErrNotFound
		}
		return h.reader.Recitation(r.Context(), Self(studentID, nil), id.String())
	})
}

// GetMySessionsHistory serves GET /api/v1/students/me/sessions/history.
func (h *Handler) GetMySessionsHistory(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (SessionHistoryPage, error) {
		scope, filter, page := Self(studentID, params.circleID()), params.sessionFilter(), params.page()
		if params.invalid() {
			return SessionHistoryPage{}, errInvalidParams
		}
		return h.reader.SessionHistory(r.Context(), scope, filter, page)
	})
}

// GetMyCirclesHistory serves GET /api/v1/students/me/circles/history.
func (h *Handler) GetMyCirclesHistory(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (CircleHistoryPage, error) {
		activeOnly, page := params.boolean(httpconst.FieldActiveOnly), params.page()
		if params.invalid() {
			return CircleHistoryPage{}, errInvalidParams
		}
		return h.reader.CircleHistory(r.Context(), Self(studentID, nil), activeOnly, page)
	})
}

// ListMyAssignments serves GET /api/v1/students/me/assignments.
func (h *Handler) ListMyAssignments(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(_ *params, studentID string) (MyAssignmentList, error) {
		return h.assignments.ListMine(r.Context(), studentID)
	})
}

// errInvalidParams tells serve to answer with the collected field errors.
var errInvalidParams = errors.New("invalid progress parameters")

// serve authenticates the caller, runs one operation, and writes its result.
func serve[T any](w http.ResponseWriter, r *http.Request, status int, run func(params *params, callerID string) (T, error)) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	params := &params{query: r.URL.Query(), errors: map[string]string{}}
	result, err := run(params, principal.UserID)
	switch {
	case err == nil:
		phttp.WriteJSON(w, status, result)
	case errors.Is(err, errInvalidParams):
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, params.errors)
	case errors.Is(err, errDateRangeInverted):
		writeFieldError(w, httpconst.FieldFromDate, httpconst.ErrorMessageProgressDateRangeInvalid)
	case errors.Is(err, errDateRangeTooLong):
		writeFieldError(w, httpconst.FieldFromDate, httpconst.ErrorMessageProgressDateRangeTooLong)
	case errors.Is(err, ErrInvalidOutcome):
		writeUnprocessable(w, httpconst.FieldOutcome, httpconst.ErrorMessageProgressOutcomeInvalid)
	case errors.Is(err, ErrInvalidRange):
		writeUnprocessable(w, httpconst.FieldRange, httpconst.ErrorMessageAssignedRangeInvalid)
	case errors.Is(err, ErrConflict):
		phttp.WriteError(w, httpconst.ErrorCodeConflict, httpconst.ErrorMessageProgressIdempotencyConflict, http.StatusConflict)
	case errors.Is(err, ErrNotFound):
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorMessageProgressNotFound, http.StatusNotFound)
	case errors.Is(err, ErrForbidden):
		phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
	default:
		slog.ErrorContext(r.Context(), "progress request failed", "route", r.Pattern, "error", err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
}

func writeFieldError(w http.ResponseWriter, field, message string) {
	phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, map[string]string{field: message})
}

func writeUnprocessable(w http.ResponseWriter, field, message string) {
	phttp.WriteJSON(w, http.StatusUnprocessableEntity, phttp.ErrorEnvelope{Error: phttp.ErrorBody{
		Code: httpconst.ErrorCodeValidationFailed, Message: httpconst.ErrorMessageValidationFailed, Fields: map[string]string{field: message},
	}})
}

// params parses request parameters and collects one message per bad field.
type params struct {
	query  url.Values
	errors map[string]string
}

func (p *params) invalid() bool { return len(p.errors) > 0 }

func (p *params) circleID() *string {
	raw := p.query.Get(httpconst.FieldCircleID)
	if raw == "" {
		return nil
	}
	id := p.uuid(raw, httpconst.FieldCircleID, httpconst.ErrorMessageCircleIDInvalid)
	return &id
}

func (p *params) pathCircleID(r *http.Request) string {
	return p.uuid(r.PathValue("circleId"), httpconst.FieldCircleID, httpconst.ErrorMessageCircleIDInvalid)
}

func (p *params) pathSessionID(r *http.Request) string {
	return p.uuid(r.PathValue("sessionId"), httpconst.FieldSessionID, httpconst.ErrorMessageSessionIDInvalid)
}

func (p *params) pathUserID(r *http.Request) string {
	return p.uuid(r.PathValue("userId"), httpconst.FieldUserID, httpconst.ErrorMessageProgressUserIDInvalid)
}

func (p *params) uuid(raw, field, message string) string {
	id, err := uuid.Parse(raw)
	if err != nil {
		p.errors[field] = message
		return ""
	}
	return id.String()
}

func (p *params) idempotencyKey(key string) string {
	if key == "" || len(key) > maxIdempotencyKeyLength || strings.TrimSpace(key) != key || !utf8.ValidString(key) {
		p.errors[httpconst.FieldIdempotencyKey] = httpconst.ErrorMessageProgressIdempotencyKeyInvalid
	}
	return key
}

func (p *params) view() View {
	switch view := View(p.query.Get(httpconst.FieldScope)); view {
	case "":
		return ViewCircle
	case ViewCircle, ViewAll:
		return view
	default:
		p.errors[httpconst.FieldScope] = httpconst.ErrorMessageProgressScopeInvalid
		return ""
	}
}

// statsFilter leaves the range itself to the reader, because the defaults
// depend on the student's current day.
func (p *params) statsFilter() StatsFilter {
	filter := StatsFilter{Period: PeriodWeek, FromDate: p.date(httpconst.FieldFromDate), ToDate: p.date(httpconst.FieldToDate)}
	switch period := Period(p.query.Get(httpconst.FieldPeriod)); period {
	case "":
	case PeriodWeek, PeriodMonth:
		filter.Period = period
	default:
		p.errors[httpconst.FieldPeriod] = httpconst.ErrorMessageProgressPeriodInvalid
	}
	return filter
}

func (p *params) surahID(raw string) int {
	id, err := strconv.Atoi(raw)
	if err != nil || id < 1 || id > surahCount {
		p.errors[httpconst.FieldSurahID] = httpconst.ErrorMessageProgressSurahIDInvalid
	}
	return id
}

func (p *params) assignmentParts(parts map[queue.RoundType]*AssignedRange) map[queue.RoundType]*AssignedRange {
	if len(parts) == 0 {
		p.errors[httpconst.FieldBody] = httpconst.ErrorMessageAssignmentPartsInvalid
	}
	for part := range parts {
		if !isAssignmentPart(part) {
			p.errors[httpconst.FieldBody] = httpconst.ErrorMessageAssignmentPartsInvalid
		}
	}
	return parts
}

func (p *params) boolean(field string) bool {
	switch p.query.Get(field) {
	case "", "false":
		return false
	case "true":
		return true
	default:
		p.errors[field] = httpconst.ErrorMessageProgressBooleanInvalid
		return false
	}
}

func (p *params) date(field string) *time.Time {
	raw := p.query.Get(field)
	if raw == "" {
		return nil
	}
	date, err := time.Parse(time.DateOnly, raw)
	if err != nil {
		p.errors[field] = httpconst.ErrorMessageProgressDateInvalid
		return nil
	}
	return &date
}

func (p *params) sessionFilter() SessionFilter {
	filter := SessionFilter{
		PracticedOnly: p.boolean(httpconst.FieldPracticedOnly),
		FromDate:      p.date(httpconst.FieldFromDate),
		ToDate:        p.date(httpconst.FieldToDate),
	}
	if filter.FromDate != nil && filter.ToDate != nil && filter.FromDate.After(*filter.ToDate) {
		p.errors[httpconst.FieldFromDate] = httpconst.ErrorMessageProgressDateRangeInvalid
	}
	return filter
}

func (p *params) page() Page {
	page := Page{Limit: defaultPageLimit}
	if raw := p.query.Get(httpconst.FieldLimit); raw != "" {
		limit, err := strconv.Atoi(raw)
		if err != nil || limit < 1 || limit > maxPageLimit {
			p.errors[httpconst.FieldLimit] = httpconst.ErrorMessageProgressLimitInvalid
		}
		page.Limit = limit
	}
	if raw := p.query.Get(httpconst.FieldCursor); raw != "" {
		cursor, err := ParseCursor(raw)
		if err != nil {
			p.errors[httpconst.FieldCursor] = httpconst.ErrorMessageProgressCursorInvalid
		}
		page.After = &cursor
	}
	return page
}
