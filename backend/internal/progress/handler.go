package progress

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/url"
	"strconv"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/google/uuid"
)

const (
	surahCount       = 114
	defaultPageLimit = 20
	maxPageLimit     = 100
)

// StudentReader is the read surface behind a student's own progress screens.
type StudentReader interface {
	Map(ctx context.Context, scope Scope) (QuranMap, error)
	SurahDetail(ctx context.Context, scope Scope, surahID int, page Page) (SurahDetail, error)
	Recitation(ctx context.Context, scope Scope, id string) (Recitation, error)
	SessionHistory(ctx context.Context, scope Scope, filter SessionFilter, page Page) (SessionHistoryPage, error)
	CircleHistory(ctx context.Context, scope Scope, activeOnly bool, page Page) (CircleHistoryPage, error)
}

// Handler serves the authenticated student's own progress.
type Handler struct {
	reader StudentReader
}

// NewHandler constructs the progress HTTP handler.
func NewHandler(reader StudentReader) *Handler { return &Handler{reader: reader} }

// GetMyProgress serves GET /api/v1/students/me/progress.
func (h *Handler) GetMyProgress(w http.ResponseWriter, r *http.Request) {
	serveOwn(w, r, func(params *params, studentID string) (QuranMap, error) {
		scope := Self(studentID, params.circleID())
		if params.invalid() {
			return QuranMap{}, errInvalidParams
		}
		return h.reader.Map(r.Context(), scope)
	})
}

// GetMySurahProgress serves GET /api/v1/students/me/progress/surahs/{surahId}.
func (h *Handler) GetMySurahProgress(w http.ResponseWriter, r *http.Request) {
	serveOwn(w, r, func(params *params, studentID string) (SurahDetail, error) {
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
	serveOwn(w, r, func(_ *params, studentID string) (Recitation, error) {
		id, err := uuid.Parse(r.PathValue("recitationId"))
		if err != nil {
			return Recitation{}, ErrNotFound
		}
		return h.reader.Recitation(r.Context(), Self(studentID, nil), id.String())
	})
}

// GetMySessionsHistory serves GET /api/v1/students/me/sessions/history.
func (h *Handler) GetMySessionsHistory(w http.ResponseWriter, r *http.Request) {
	serveOwn(w, r, func(params *params, studentID string) (SessionHistoryPage, error) {
		scope, filter, page := Self(studentID, params.circleID()), params.sessionFilter(), params.page()
		if params.invalid() {
			return SessionHistoryPage{}, errInvalidParams
		}
		return h.reader.SessionHistory(r.Context(), scope, filter, page)
	})
}

// GetMyCirclesHistory serves GET /api/v1/students/me/circles/history.
func (h *Handler) GetMyCirclesHistory(w http.ResponseWriter, r *http.Request) {
	serveOwn(w, r, func(params *params, studentID string) (CircleHistoryPage, error) {
		activeOnly, page := params.boolean(httpconst.FieldActiveOnly), params.page()
		if params.invalid() {
			return CircleHistoryPage{}, errInvalidParams
		}
		return h.reader.CircleHistory(r.Context(), Self(studentID, nil), activeOnly, page)
	})
}

// errInvalidParams tells serveOwn to answer with the collected field errors.
var errInvalidParams = errors.New("invalid progress parameters")

// serveOwn authenticates the student, runs one read, and writes its result.
func serveOwn[T any](w http.ResponseWriter, r *http.Request, read func(params *params, studentID string) (T, error)) {
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return
	}
	params := &params{query: r.URL.Query(), errors: map[string]string{}}
	result, err := read(params, principal.UserID)
	switch {
	case err == nil:
		phttp.WriteJSON(w, http.StatusOK, result)
	case errors.Is(err, errInvalidParams):
		phttp.WriteValidationError(w, httpconst.ErrorMessageValidationFailed, params.errors)
	case errors.Is(err, ErrNotFound):
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorMessageProgressNotFound, http.StatusNotFound)
	case errors.Is(err, ErrForbidden):
		phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
	default:
		slog.ErrorContext(r.Context(), "progress read failed", "route", r.Pattern, "error", err)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
	}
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
	id, err := uuid.Parse(raw)
	if err != nil {
		p.errors[httpconst.FieldCircleID] = httpconst.ErrorMessageCircleIDInvalid
		return nil
	}
	canonical := id.String()
	return &canonical
}

func (p *params) surahID(raw string) int {
	id, err := strconv.Atoi(raw)
	if err != nil || id < 1 || id > surahCount {
		p.errors[httpconst.FieldSurahID] = httpconst.ErrorMessageProgressSurahIDInvalid
	}
	return id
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
