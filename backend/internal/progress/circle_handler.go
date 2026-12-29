package progress

import (
	"net/http"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// ListFormerStaffCircles serves GET /api/v1/progress/former-circles.
func (h *Handler) ListFormerStaffCircles(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(_ *params, callerID string) (FormerCircleList, error) {
		return h.access.FormerCircles(r.Context(), callerID)
	})
}

// GetCircleProgress serves GET /api/v1/circles/{circleId}/progress.
func (h *Handler) GetCircleProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (CircleSummary, error) {
		circle, err := h.circleScope(r, params, callerID)
		if err != nil {
			return CircleSummary{}, err
		}
		return h.reader.CircleSummary(r.Context(), circle)
	})
}

// GetCircleSurahInsights serves GET /api/v1/circles/{circleId}/surah-insights.
func (h *Handler) GetCircleSurahInsights(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (SurahInsights, error) {
		circle, err := h.circleScope(r, params, callerID)
		if err != nil {
			return SurahInsights{}, err
		}
		return h.reader.SurahInsights(r.Context(), circle)
	})
}

// GetCircleUserProgress serves GET /api/v1/circles/{circleId}/progress/{userId}.
func (h *Handler) GetCircleUserProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (QuranMap, error) {
		scope, err := h.studentScope(r, params, callerID, params.view())
		if err != nil {
			return QuranMap{}, err
		}
		return h.reader.Map(r.Context(), scope)
	})
}

// GetCircleUserSessions serves GET /api/v1/circles/{circleId}/progress/{userId}/sessions.
func (h *Handler) GetCircleUserSessions(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (SessionHistoryPage, error) {
		page := params.page()
		scope, err := h.studentScope(r, params, callerID, params.view())
		if err != nil {
			return SessionHistoryPage{}, err
		}
		return h.reader.SessionHistory(r.Context(), scope, SessionFilter{}, page)
	})
}

// GetCircleUserSurahProgress serves GET /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}.
func (h *Handler) GetCircleUserSurahProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (SurahDetail, error) {
		surahID, page := params.surahID(r.PathValue("surahId")), params.page()
		scope, err := h.studentScope(r, params, callerID, params.view())
		if err != nil {
			return SurahDetail{}, err
		}
		return h.reader.SurahDetail(r.Context(), scope, surahID, page)
	})
}

// GetCircleUserStats serves GET /api/v1/circles/{circleId}/progress/{userId}/stats.
// It ignores any scope parameter: statistics never include other circles.
func (h *Handler) GetCircleUserStats(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (Stats, error) {
		filter := params.statsFilter()
		scope, err := h.studentScope(r, params, callerID, ViewCircle)
		if err != nil {
			return Stats{}, err
		}
		return h.reader.Stats(r.Context(), scope, filter)
	})
}

// CreateSurahAssessment serves POST /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}/assessments.
func (h *Handler) CreateSurahAssessment(w http.ResponseWriter, r *http.Request) {
	var request struct {
		Outcome AssessmentOutcome `json:"outcome"`
	}
	if !phttp.DecodeJSONBody(w, r, &request) {
		return
	}
	serve(w, r, http.StatusCreated, func(params *params, callerID string) (Assessment, error) {
		command := AssessmentCommand{
			TeacherID: callerID, CircleID: params.pathCircleID(r), StudentID: params.pathUserID(r), SurahID: params.surahID(r.PathValue("surahId")),
			Outcome: request.Outcome, IdempotencyKey: params.idempotencyKey(r.Header.Get(httpconst.HeaderIdempotencyKey)),
		}
		if params.invalid() {
			return Assessment{}, errInvalidParams
		}
		return h.assessor.Assess(r.Context(), command)
	})
}

// ListSessionRecitations serves GET /api/v1/circles/{circleId}/sessions/{sessionId}/recitations.
func (h *Handler) ListSessionRecitations(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (SessionRecitationList, error) {
		circleID, sessionID := params.pathCircleID(r), params.pathSessionID(r)
		if params.invalid() {
			return SessionRecitationList{}, errInvalidParams
		}
		circle, err := h.access.ResolveActiveCircle(r.Context(), callerID, circleID)
		if err != nil {
			return SessionRecitationList{}, err
		}
		return h.reader.SessionRecitations(r.Context(), circle, sessionID)
	})
}

// ListCircleAssignments serves GET /api/v1/circles/{circleId}/assignments.
func (h *Handler) ListCircleAssignments(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (StudentAssignmentList, error) {
		circleID := params.pathCircleID(r)
		if params.invalid() {
			return StudentAssignmentList{}, errInvalidParams
		}
		return h.assignments.ListCircle(r.Context(), callerID, circleID)
	})
}

// UpdateStudentAssignment serves PATCH /api/v1/circles/{circleId}/assignments/{userId}.
func (h *Handler) UpdateStudentAssignment(w http.ResponseWriter, r *http.Request) {
	var parts map[queue.RoundType]*AssignedRange
	if !phttp.DecodeJSONBody(w, r, &parts) {
		return
	}
	serve(w, r, http.StatusOK, func(params *params, callerID string) (StudentAssignment, error) {
		command := AssignmentCommand{StaffID: callerID, CircleID: params.pathCircleID(r), StudentID: params.pathUserID(r), Parts: params.assignmentParts(parts)}
		if params.invalid() {
			return StudentAssignment{}, errInvalidParams
		}
		return h.assignments.Update(r.Context(), command)
	})
}

// studentScope runs after the endpoint has parsed its own parameters, so that
// every invalid field is reported together and before any access check.
func (h *Handler) studentScope(r *http.Request, params *params, callerID string, view View) (Scope, error) {
	access := StudentAccess{CallerID: callerID, CircleID: params.pathCircleID(r), StudentID: params.pathUserID(r), View: view}
	if params.invalid() {
		return Scope{}, errInvalidParams
	}
	return h.access.ResolveStudent(r.Context(), access)
}

// circleScope answers a malformed circle ID like a missing circle, since the
// contract defines no 400 for the circle lists.
func (h *Handler) circleScope(r *http.Request, params *params, callerID string) (CircleScope, error) {
	circleID := params.pathCircleID(r)
	if params.invalid() {
		return CircleScope{}, ErrForbidden
	}
	return h.access.ResolveCircle(r.Context(), callerID, circleID)
}
