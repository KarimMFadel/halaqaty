package queue

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

const idempotencyKeyHeader = "Idempotency-Key"

// Handler exposes the F-003 queue-management REST operations.
type Handler struct {
	repo     *Repository
	rounds   *RoundService
	turns    *TurnService
	policies *PolicyService
	optOuts  *OptOutService
}

// NewHandler constructs the queue REST handler over the queue services.
func NewHandler(repo *Repository, rounds *RoundService, turns *TurnService, policies *PolicyService, optOuts *OptOutService) *Handler {
	return &Handler{repo: repo, rounds: rounds, turns: turns, policies: policies, optOuts: optOuts}
}

type roundRequest struct {
	RoundType       RoundType `json:"round_type"`
	SurahID         int       `json:"surah_id"`
	FromAyah        int       `json:"from_ayah"`
	ToSurahID       *int      `json:"to_surah_id"`
	ToAyah          int       `json:"to_ayah"`
	GradingRequired bool      `json:"grading_required"`
	StudentOrder    []string  `json:"student_order"`
	ExpectedVersion int64     `json:"expected_version"`
}

func (r roundRequest) quranRange() QuranRange {
	return QuranRange{SurahID: r.SurahID, FromAyah: r.FromAyah, ToSurahID: r.ToSurahID, ToAyah: r.ToAyah}.normalized()
}

type versionRequest struct {
	ExpectedVersion int64 `json:"expected_version"`
}

type reorderRequest struct {
	OrderedIDs      []string `json:"ordered_ids"`
	RoundID         *string  `json:"round_id"`
	ExpectedVersion int64    `json:"expected_version"`
}

type moveRequest struct {
	NewPosition     int   `json:"new_position"`
	ExpectedVersion int64 `json:"expected_version"`
}

type entryStatusRequest struct {
	Status               EntryStatus  `json:"status"`
	ExpectedEntryVersion int64        `json:"expected_entry_version"`
	Grade                *Grade       `json:"grade"`
	Notes                optionalNote `json:"notes"`
	RecitedRange         *QuranRange  `json:"recited_range"`
}

// optionalNote distinguishes an absent notes field from an explicit JSON
// null: the contract makes null mean "clear the existing note" during an
// audited correction, while absence means "leave the note unchanged".
type optionalNote struct {
	set   bool
	value *string
}

// UnmarshalJSON records presence; absent fields never invoke this method.
func (n *optionalNote) UnmarshalJSON(data []byte) error {
	n.set = true
	if string(data) == "null" {
		n.value = nil
		return nil
	}
	var text string
	if err := json.Unmarshal(data, &text); err != nil {
		return err
	}
	n.value = &text
	return nil
}

// correctionNotes maps the decoded note onto the Correct service contract:
// absent → nil (unchanged), explicit null → empty string (clear), text → text.
func (r entryStatusRequest) correctionNotes() *string {
	if !r.Notes.set {
		return nil
	}
	if r.Notes.value == nil {
		empty := ""
		return &empty
	}
	return r.Notes.value
}

type policyPatchRequest struct {
	Population      *PopulationPolicy   `json:"population"`
	Finalization    *FinalizationPolicy `json:"unfinished_finalization"`
	OptOut          *OptOutPolicy       `json:"opt_out"`
	GradeVisibility *GradeVisibility    `json:"grade_visibility"`
	GradeCorrection *GradeCorrection    `json:"grade_correction"`
	ExpectedVersion int64               `json:"expected_version"`
}

type optOutDecisionRequest struct {
	Decision             OptOutRequestStatus `json:"decision"`
	ExpectedEntryVersion int64               `json:"expected_entry_version"`
}

// GetQueue returns the current queue projection allowed for the caller. A student
// removed from the session may no longer read it.
func (h *Handler) GetQueue(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, manager, ok := h.authorizeRole(w, r, false, h.repo.QueueReaderRole)
	if !ok {
		return
	}
	round, err := h.repo.CurrentRound(r.Context(), sessionID)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	h.writeState(w, r, round.ID, Viewer{UserID: actorID, IsManager: manager}, http.StatusOK)
}

// CreateRound prepares a round and returns its current visibility-filtered state.
func (h *Handler) CreateRound(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	var req roundRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateRoundRequest(w, req) {
		return
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.create_round", func(ctx context.Context) (string, int64, error) {
		var err error
		round, err = h.rounds.Prepare(ctx, prepareInput(sessionID, actorID, req))
		return round.ID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		if receipt != nil && receipt.ResourceID != nil {
			round, err := h.repo.Round(r.Context(), *receipt.ResourceID)
			if err != nil {
				writeQueueError(w, err)
				return
			}
			if !sameRoundRequest(round, req) {
				phttp.WriteError(w, httpconst.ErrorCodeQueueDuplicateCommand, httpconst.ErrorMessageQueueDuplicateCommand, http.StatusConflict)
				return
			}
			h.writeState(w, r, *receipt.ResourceID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
		}
		return
	}
	h.writeState(w, r, round.ID, Viewer{UserID: actorID, IsManager: true}, http.StatusCreated)
}

// ResetQueue finalizes the displayed active round and prepares its successor.
func (h *Handler) ResetQueue(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	var req roundRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateRoundRequest(w, req) || !validateVersion(w, req.ExpectedVersion) {
		return
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.reset", func(ctx context.Context) (string, int64, error) {
		var err error
		round, err = h.rounds.Reset(ctx, prepareInput(sessionID, actorID, req), req.ExpectedVersion)
		return round.ID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		h.replayState(w, r, receipt, actorID)
		return
	}
	h.writeState(w, r, round.ID, Viewer{UserID: actorID, IsManager: true}, http.StatusCreated)
}

// FinishRound finalizes the named active round and starts the lowest prepared
// one. A repeat with the same key answers with the current round; the same
// key for another round is a conflict.
func (h *Handler) FinishRound(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	roundID, ok := pathUUID(w, r, "roundId", httpconst.FieldRoundID)
	if !ok {
		return
	}
	var req versionRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedVersion) {
		return
	}
	var current Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.finish", func(ctx context.Context) (string, int64, error) {
		var err error
		current, err = h.rounds.Finish(ctx, sessionID, roundID, actorID, req.ExpectedVersion)
		// The receipt names the finished round, so a replay can tell whether
		// the key was used for this round.
		return roundID, current.Version, err
	})
	if !ok {
		return
	}
	if replay {
		if receipt.ResourceID == nil || *receipt.ResourceID != roundID {
			writeQueueError(w, &QueueError{Code: QueueErrorCodeDuplicateCommand, Message: "idempotency key was used for another round"})
			return
		}
		var err error
		if current, err = h.repo.CurrentRound(r.Context(), sessionID); err != nil {
			writeQueueError(w, err)
			return
		}
	}
	h.writeState(w, r, current.ID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

// Advance selects the next waiting entry without changing audio permission.
func (h *Handler) Advance(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	var req versionRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedVersion) {
		return
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.advance", func(ctx context.Context) (string, int64, error) {
		var err error
		round, err = h.repo.CurrentRound(ctx, sessionID)
		if err == nil {
			round, err = h.turns.Advance(ctx, round.ID, req.ExpectedVersion)
		}
		return round.ID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		h.replayState(w, r, receipt, actorID)
		return
	}
	h.writeState(w, r, round.ID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

// Reorder replaces the pre-activation candidate order.
func (h *Handler) Reorder(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	var req reorderRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedVersion) {
		return
	}
	if req.RoundID != nil {
		if _, err := uuid.Parse(*req.RoundID); err != nil {
			writeQueueValidation(w, httpconst.ErrorCodeValidationFailed, httpconst.ErrorMessageValidationFailed, httpconst.FieldRoundID)
			return
		}
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.reorder", func(ctx context.Context) (string, int64, error) {
		var err error
		round, err = h.repo.LowestPreparedRound(ctx, sessionID)
		if errors.Is(err, pgx.ErrNoRows) {
			err = &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "queue order is no longer editable"}
		}
		if err == nil && req.RoundID != nil && *req.RoundID != round.ID {
			err = &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "queue order is no longer editable"}
		}
		if err == nil {
			round, err = h.rounds.Reorder(ctx, round.ID, actorID, req.ExpectedVersion, req.OrderedIDs)
		}
		return round.ID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		h.replayState(w, r, receipt, actorID)
		return
	}
	h.writeState(w, r, round.ID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

// MoveEntry changes one waiting entry's durable position.
func (h *Handler) MoveEntry(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	entryID, ok := pathUUID(w, r, "entryId", httpconst.FieldUserID)
	if !ok {
		return
	}
	var req moveRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedVersion) || req.NewPosition < 1 {
		if req.NewPosition < 1 {
			writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldNewPosition)
		}
		return
	}
	roundID, err := h.repo.EntryQueueIDForSession(r.Context(), sessionID, entryID)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.move", func(ctx context.Context) (string, int64, error) {
		if _, err := h.rounds.Move(ctx, entryID, req.ExpectedVersion, req.NewPosition); err != nil {
			return "", 0, err
		}
		var err error
		round, err = h.repo.Round(ctx, roundID)
		return roundID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		h.replayState(w, r, receipt, actorID)
		return
	}
	h.writeState(w, r, roundID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

// UpdateEntryStatus starts or skips an entry without changing media permission.
func (h *Handler) UpdateEntryStatus(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	entryID, ok := pathUUID(w, r, "entryId", httpconst.FieldUserID)
	if !ok {
		return
	}
	var req entryStatusRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedEntryVersion) {
		return
	}
	roundID, err := h.repo.EntryQueueIDForSession(r.Context(), sessionID, entryID)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	switch req.Status {
	case EntryStatusReciting, EntryStatusSkipped:
		if req.Grade != nil || req.Notes.set {
			writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidGrade, httpconst.ErrorMessageQueueInvalidGrade, httpconst.FieldGrade)
			return
		}
		if !validateNoRecitedRange(w, req) {
			return
		}
	case EntryStatusCompleted:
		if req.RecitedRange != nil && !validateRange(w, *req.RecitedRange, httpconst.FieldRecitedRange) {
			return
		}
		if req.Notes.value != nil && ValidateNoteLength(*req.Notes.value) != nil {
			writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldNote)
			return
		}
	default:
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidEnum, httpconst.ErrorMessageQueueInvalidEnum, httpconst.FieldStatus)
		return
	}
	var round Round
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.update_entry_status", func(ctx context.Context) (string, int64, error) {
		var err error
		switch req.Status {
		case EntryStatusReciting:
			_, err = h.turns.Start(ctx, entryID, req.ExpectedEntryVersion, actorID)
		case EntryStatusSkipped:
			_, err = h.turns.Skip(ctx, entryID, req.ExpectedEntryVersion, actorID)
		case EntryStatusCompleted:
			_, err = h.turns.Complete(ctx, entryID, req.ExpectedEntryVersion, actorID, req.Grade, req.Notes.value, req.RecitedRange)
		}
		if err != nil {
			return "", 0, err
		}
		round, err = h.repo.Round(ctx, roundID)
		return roundID, round.Version, err
	})
	if !ok {
		return
	}
	if replay {
		h.replayState(w, r, receipt, actorID)
		return
	}
	h.writeState(w, r, roundID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

// GradeEntry corrects the grade and/or note of a completed entry.
func (h *Handler) GradeEntry(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	entryID, ok := pathUUID(w, r, "entryId", httpconst.FieldUserID)
	if !ok {
		return
	}
	var req entryStatusRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedEntryVersion) {
		return
	}
	if req.Status != "" {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidEnum, httpconst.ErrorMessageQueueInvalidEnum, httpconst.FieldStatus)
		return
	}
	if !validateNoRecitedRange(w, req) {
		return
	}
	if req.Grade == nil && !req.Notes.set {
		// GradeRequest carries minProperties 2: expected_entry_version plus
		// at least one of grade or notes.
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidGrade, httpconst.ErrorMessageQueueInvalidGrade, httpconst.FieldGrade)
		return
	}
	if req.Notes.value != nil && ValidateNoteLength(*req.Notes.value) != nil {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldNote)
		return
	}
	correctionNotes := req.correctionNotes()
	roundID, err := h.repo.EntryQueueIDForSession(r.Context(), sessionID, entryID)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	var entry QueueEntry
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.grade_entry", func(ctx context.Context) (string, int64, error) {
		var err error
		entry, err = h.turns.Correct(ctx, entryID, req.ExpectedEntryVersion, actorID, req.Grade, correctionNotes)
		return entryID, entry.Version, err
	})
	if !ok {
		return
	}
	if replay {
		if receipt == nil || receipt.ResourceID == nil {
			phttp.RecordError(w, errReceiptWithoutResource)
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
			return
		}
		state, err := h.repo.LoadQueueState(r.Context(), roundID, Viewer{UserID: actorID, IsManager: true})
		if err != nil {
			writeQueueError(w, err)
			return
		}
		for _, candidate := range state.Entries {
			if candidate.ID == *receipt.ResourceID {
				h.writeQueueEntry(w, r, candidate, http.StatusOK)
				return
			}
		}
		writeQueueError(w, pgx.ErrNoRows)
		return
	}
	h.writeQueueEntry(w, r, entry, http.StatusOK)
}

func (h *Handler) writeQueueEntry(w http.ResponseWriter, r *http.Request, entry QueueEntry, status int) {
	ctx := r.Context()
	names, err := h.repo.DisplayNames(ctx, []string{entry.StudentID})
	if err != nil {
		writeQueueError(w, err)
		return
	}
	studentID, studentName := studentIdentity(names, entry.StudentID)
	phttp.WriteJSON(w, status, map[string]any{
		"id":           entry.ID,
		"student_id":   studentID,
		"student_name": studentName,
		"position":     entry.Position,
		"status":       entry.Status,
		"grade":        entry.Grade,
		"grade_notes":  entry.TeacherNotes,
		"version":      entry.Version,
	})
}

// UpdatePolicy applies the requested policy dimensions and returns QueuePolicy.
func (h *Handler) UpdatePolicy(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	var req policyPatchRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedVersion) {
		return
	}
	var updated QueuePolicy
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.update_policy", func(ctx context.Context) (string, int64, error) {
		current, err := h.repo.SessionPolicy(ctx, sessionID)
		if err != nil {
			return "", 0, err
		}
		next := current.Policy
		if req.Population != nil {
			next.Population = *req.Population
		}
		if req.Finalization != nil {
			next.Finalization = *req.Finalization
		}
		if req.OptOut != nil {
			next.OptOut = *req.OptOut
		}
		if req.GradeVisibility != nil {
			next.GradeVisibility = *req.GradeVisibility
		}
		if req.GradeCorrection != nil {
			next.GradeCorrection = *req.GradeCorrection
		}
		updated, err = h.policies.Update(ctx, sessionID, actorID, req.ExpectedVersion, next)
		return sessionID, updated.Version, err
	})
	if !ok {
		return
	}
	if replay {
		if receipt != nil && receipt.ResourceID != nil {
			policy, err := h.repo.SessionPolicy(r.Context(), *receipt.ResourceID)
			if err != nil {
				writeQueueError(w, err)
				return
			}
			phttp.WriteJSON(w, http.StatusOK, policyResponse(policy.Policy))
		}
		return
	}
	phttp.WriteJSON(w, http.StatusOK, policyResponse(updated))
}

// RequestOptOut creates or replays a student opt-out request under the
// session's opt-out policy. Managers are forbidden; the caller resolves their
// own entry by session and student identity.
func (h *Handler) RequestOptOut(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, manager, ok := h.authorize(w, r, false)
	if !ok {
		return
	}
	if manager {
		phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
		return
	}

	entry, err := h.repo.FindOwnEntryForSession(r.Context(), sessionID, actorID)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	status := http.StatusCreated
	if _, err := h.repo.FindOptOutRequestByEntryAndRequester(r.Context(), entry.ID, actorID); err == nil {
		status = http.StatusOK
	}

	var result OptOutResult
	receipt, replay, ok := h.runCommand(w, r, sessionID, actorID, "queue.request_opt_out", func(ctx context.Context) (string, int64, error) {
		var err error
		result, err = h.optOuts.Request(ctx, sessionID, actorID)
		return result.Request.ID, result.Entry.Version, err
	})
	if !ok {
		return
	}
	if replay {
		if receipt == nil || receipt.ResourceID == nil {
			phttp.WriteError(w, httpconst.ErrorCodeQueueDuplicateCommand, httpconst.ErrorMessageQueueDuplicateCommand, http.StatusConflict)
			return
		}
		// The first request, even if it was declined since (F-020 FR-008).
		result, err := h.repo.OwnOptOutResult(r.Context(), *receipt.ResourceID, actorID)
		if err != nil {
			writeQueueError(w, err)
			return
		}
		h.writeOptOutResult(w, r, result, http.StatusOK)
		return
	}
	h.writeOptOutResult(w, r, result, status)
}

// DecideOptOutRequest allows a teacher or supervisor to approve or decline one
// pending opt-out request.
func (h *Handler) DecideOptOutRequest(w http.ResponseWriter, r *http.Request) {
	sessionID, actorID, _, ok := h.authorize(w, r, true)
	if !ok {
		return
	}
	requestID, ok := pathUUID(w, r, "requestId", "request_id")
	if !ok {
		return
	}
	var req optOutDecisionRequest
	if !phttp.DecodeJSONBody(w, r, &req) || !validateVersion(w, req.ExpectedEntryVersion) {
		return
	}
	if req.Decision != OptOutRequestStatusApproved && req.Decision != OptOutRequestStatusDeclined {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidEnum, httpconst.ErrorMessageQueueInvalidEnum, httpconst.FieldDecision)
		return
	}

	result, err := h.optOuts.DecideForSession(r.Context(), sessionID, requestID, actorID, req.Decision, req.ExpectedEntryVersion)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	h.writeOptOutResult(w, r, result, http.StatusOK)
}

func (h *Handler) writeOptOutResult(w http.ResponseWriter, r *http.Request, result OptOutResult, status int) {
	response, err := optOutResultResponse(r.Context(), h.repo, result)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	phttp.WriteJSON(w, status, response)
}

func optOutResultResponse(ctx context.Context, repo *Repository, result OptOutResult) (map[string]any, error) {
	names, err := repo.DisplayNames(ctx, []string{result.Entry.StudentID})
	if err != nil {
		return nil, err
	}
	studentID, studentName := studentIdentity(names, result.Entry.StudentID)
	var decidedAt *string
	if result.Request.DecidedAt != nil {
		formatted := result.Request.DecidedAt.UTC().Format(time.RFC3339Nano)
		decidedAt = &formatted
	}
	return map[string]any{
		"request": map[string]any{
			"id":             result.Request.ID,
			"queue_entry_id": result.Request.QueueEntryID,
			"status":         result.Request.Status,
			"requested_at":   result.Request.RequestedAt.UTC().Format(time.RFC3339Nano),
			"decided_at":     decidedAt,
		},
		"entry": map[string]any{
			"id":           result.Entry.ID,
			"student_id":   studentID,
			"student_name": studentName,
			"position":     result.Entry.Position,
			"status":       result.Entry.Status,
			"version":      result.Entry.Version,
		},
	}, nil
}

func (h *Handler) replayState(w http.ResponseWriter, r *http.Request, receipt *CommandReceipt, actorID string) {
	if receipt == nil || receipt.ResourceID == nil {
		phttp.RecordError(w, errReceiptWithoutResource)
		phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		return
	}
	h.writeState(w, r, *receipt.ResourceID, Viewer{UserID: actorID, IsManager: true}, http.StatusOK)
}

func (h *Handler) authorize(w http.ResponseWriter, r *http.Request, managerRequired bool) (string, string, bool, bool) {
	return h.authorizeRole(w, r, managerRequired, h.repo.SessionRole)
}

// authorizeRole authorizes the caller by the role loadRole returns for the
// session and user; an empty role is forbidden.
func (h *Handler) authorizeRole(w http.ResponseWriter, r *http.Request, managerRequired bool, loadRole func(context.Context, string, string) (string, error)) (string, string, bool, bool) {
	sessionID, ok := pathUUID(w, r, "sessionId", "session_id")
	if !ok {
		return "", "", false, false
	}
	principal, ok := auth.CurrentPrincipal(r.Context())
	if !ok || principal.UserID == "" {
		phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
		return "", "", false, false
	}
	role, err := loadRole(r.Context(), sessionID, principal.UserID)
	if err != nil {
		writeQueueError(w, err)
		return "", "", false, false
	}
	manager := role == "teacher" || role == "supervisor"
	if role == "" || (managerRequired && !manager) {
		phttp.WriteError(w, httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden, http.StatusForbidden)
		return "", "", false, false
	}
	return sessionID, principal.UserID, manager, true
}

func (h *Handler) writeState(w http.ResponseWriter, r *http.Request, roundID string, viewer Viewer, status int) {
	state, err := h.repo.LoadQueueState(r.Context(), roundID, viewer)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	response, err := queueStateResponse(r.Context(), h.repo, state)
	if err != nil {
		writeQueueError(w, err)
		return
	}
	phttp.WriteJSON(w, status, response)
}

// studentIdentity returns a student's ID and name for a response, from the
// result of Repository.DisplayNames. Both are null for an erased person (FR-056).
func studentIdentity(names map[string]string, studentID string) (id, name any) {
	displayName, shown := names[studentID]
	if !shown {
		return nil, nil
	}
	return studentID, displayName
}

func queueStateResponse(ctx context.Context, repo *Repository, state QueueState) (map[string]any, error) {
	ids := make([]string, 0, len(state.Entries)+len(state.Preorder))
	for _, entry := range state.Entries {
		ids = append(ids, entry.StudentID)
	}
	for _, candidate := range state.Preorder {
		ids = append(ids, candidate.StudentID)
	}
	if state.NextPrepared != nil {
		for _, candidate := range state.NextPrepared.Preorder {
			ids = append(ids, candidate.StudentID)
		}
	}
	names, err := repo.DisplayNames(ctx, ids)
	if err != nil {
		return nil, err
	}
	policy, err := repo.SessionPolicy(ctx, state.Round.SessionID)
	if err != nil {
		return nil, err
	}
	entries := make([]map[string]any, 0, len(state.Entries))
	for _, entry := range state.Entries {
		studentID, studentName := studentIdentity(names, entry.StudentID)
		item := map[string]any{"id": entry.ID, "student_id": studentID, "student_name": studentName, "position": entry.Position, "status": entry.Status, "grade": entry.Grade, "grade_notes": entry.TeacherNotes, "version": entry.Version}
		if entry.OptOut != nil {
			item["opt_out_request"] = map[string]any{"id": entry.OptOut.RequestID, "status": entry.OptOut.Status}
		}
		if entry.SkippedByFinish {
			item["skipped_by_finish"] = true
		}
		entries = append(entries, item)
	}
	response := map[string]any{"session_id": state.Round.SessionID, "lifecycle": state.Round.Lifecycle, "selected_entry_id": state.Round.SelectedEntryID, "policy": policyResponse(policy.Policy), "entries": entries}
	if err := addRoundFields(ctx, repo, response, state.Round, state.Preorder, names); err != nil {
		return nil, err
	}
	if state.NextPrepared != nil {
		next := map[string]any{}
		if err := addRoundFields(ctx, repo, next, state.NextPrepared.Round, state.NextPrepared.Preorder, names); err != nil {
			return nil, err
		}
		response["next_prepared_round"] = next
	}
	return response, nil
}

// addRoundFields adds what QueueState and NextPreparedRound share: the round's
// identity, range with Surah names, and candidate order.
func addRoundFields(ctx context.Context, repo *Repository, target map[string]any, round Round, candidates []PreorderCandidate, names map[string]string) error {
	preorder := make([]map[string]any, 0, len(candidates))
	for _, candidate := range candidates {
		preorder = append(preorder, map[string]any{"student_id": candidate.StudentID, "student_name": names[candidate.StudentID], "position": candidate.Position})
	}
	start, err := repo.SurahNames(ctx, round.SurahID)
	if err != nil {
		return err
	}
	target["round_id"], target["round_number"], target["round_type"], target["version"] = round.ID, round.RoundNumber, round.Type, round.Version
	target["surah_id"], target["surah_name_arabic"], target["surah_name_transliterated"] = round.SurahID, start.Arabic, start.Transliterated
	target["from_ayah"], target["to_ayah"], target["grading_required"], target["preorder"] = round.FromAyah, round.ToAyah, round.GradingRequired, preorder
	if round.ToSurahID != nil {
		end, err := repo.SurahNames(ctx, *round.ToSurahID)
		if err != nil {
			return err
		}
		target["to_surah_id"], target["to_surah_name_arabic"], target["to_surah_name_transliterated"] = *round.ToSurahID, end.Arabic, end.Transliterated
	}
	return nil
}

func policyResponse(policy QueuePolicy) map[string]any {
	return map[string]any{"population": policy.Population, "unfinished_finalization": policy.Finalization, "opt_out": policy.OptOut, "grade_visibility": policy.GradeVisibility, "grade_correction": policy.GradeCorrection, "version": policy.Version}
}

func (h *Handler) runCommand(w http.ResponseWriter, r *http.Request, sessionID, actorID, command string, operation func(context.Context) (string, int64, error)) (*CommandReceipt, bool, bool) {
	key := r.Header.Get(idempotencyKeyHeader)
	if key == "" {
		_, _, err := operation(r.Context())
		if err != nil {
			writeQueueError(w, err)
			return nil, false, false
		}
		return nil, false, true
	}
	if err := ValidateIdempotencyKey(key); err != nil {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldIdempotencyKey)
		return nil, false, false
	}
	var receipt *CommandReceipt
	var replay bool
	err := h.repo.withOpenCircleTx(r.Context(), sessionID, func(tx *Tx) error {
		existing, inserted, err := tx.ReserveCommandReceipt(r.Context(), sessionID, actorID, key, command)
		if err != nil {
			return err
		}
		if !inserted {
			if existing.ResourceID == nil || existing.ResultVersion == nil {
				return &QueueError{Code: QueueErrorCodeDuplicateCommand, Message: "idempotency key has no committed result"}
			}
			receipt = existing
			replay = true
			return nil
		}
		resourceID, version, err := operation(contextWithQueueTx(r.Context(), tx))
		if err != nil {
			return err
		}
		if err := tx.UpdateCommandReceiptResult(r.Context(), sessionID, actorID, key, &resourceID, &version); err != nil {
			return err
		}
		receipt = &CommandReceipt{SessionID: sessionID, ActorID: actorID, IdempotencyKey: key, Command: command, ResourceID: &resourceID, ResultVersion: &version}
		return nil
	})
	if err != nil {
		writeQueueError(w, err)
		return nil, false, false
	}
	return receipt, replay, true
}

func sameRoundRequest(round Round, req roundRequest) bool {
	return round.Type == req.RoundType && round.quranRange().sameAs(req.quranRange()) &&
		round.GradingRequired == req.GradingRequired
}

func prepareInput(sessionID, actorID string, req roundRequest) PrepareRoundInput {
	return PrepareRoundInput{SessionID: sessionID, Type: req.RoundType, SurahID: req.SurahID, FromAyah: req.FromAyah, ToSurahID: req.ToSurahID, ToAyah: req.ToAyah, GradingRequired: req.GradingRequired, CreatedBy: actorID, Preorder: req.StudentOrder}
}

func validateRoundRequest(w http.ResponseWriter, req roundRequest) bool {
	switch req.RoundType {
	case RoundTypeNewMemorization, RoundTypeRevision, RoundTypeOldRevision, RoundTypeTest:
	default:
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidEnum, httpconst.ErrorMessageQueueInvalidEnum, httpconst.FieldRoundType)
		return false
	}
	return validateRange(w, req.quranRange(), httpconst.FieldSurahID)
}

func validateRange(w http.ResponseWriter, quranRange QuranRange, field string) bool {
	if quranRange.Validate() != nil {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, field)
		return false
	}
	return true
}

// errReceiptWithoutResource is a replayed command whose stored receipt names no
// resource to answer with.
var errReceiptWithoutResource = errors.New("command receipt has no resource")

// validateNoRecitedRange refuses a recited range outside turn completion.
func validateNoRecitedRange(w http.ResponseWriter, req entryStatusRequest) bool {
	if req.RecitedRange != nil {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldRecitedRange)
		return false
	}
	return true
}

func validateVersion(w http.ResponseWriter, version int64) bool {
	if version < 1 {
		writeQueueValidation(w, httpconst.ErrorCodeQueueInvalidRange, httpconst.ErrorMessageQueueInvalidRange, httpconst.FieldExpectedVersion)
		return false
	}
	return true
}

// pathUUID returns the canonical form so audit records and session lock keys
// for one resource always use the same ID.
func pathUUID(w http.ResponseWriter, r *http.Request, name, field string) (string, bool) {
	id, err := uuid.Parse(r.PathValue(name))
	if err != nil {
		writeQueueValidation(w, httpconst.ErrorCodeValidationFailed, httpconst.ErrorMessageValidationFailed, field)
		return "", false
	}
	return id.String(), true
}

func writeQueueValidation(w http.ResponseWriter, code, message, field string) {
	phttp.WriteJSON(w, http.StatusUnprocessableEntity, phttp.ErrorEnvelope{Error: phttp.ErrorBody{Code: code, Message: message, Fields: map[string]string{field: message}}})
}

func writeQueueError(w http.ResponseWriter, err error) {
	var queueErr *QueueError
	if errors.As(err, &queueErr) {
		code, message := queueErrorResponse(queueErr.Code)
		status := http.StatusConflict
		switch queueErr.Code {
		case QueueErrorCodeValidation:
			status = http.StatusUnprocessableEntity
		case QueueErrorCodeOwnGrade:
			status = http.StatusForbidden
		}
		phttp.WriteError(w, code, message, status)
		return
	}
	if errors.Is(err, pgx.ErrNoRows) {
		phttp.WriteError(w, httpconst.ErrorCodeNotFound, httpconst.ErrorCodeNotFound, http.StatusNotFound)
		return
	}
	phttp.RecordError(w, err)
	phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
}

func queueErrorResponse(code QueueErrorCode) (string, string) {
	switch code {
	case QueueErrorCodeStaleVersion:
		return httpconst.ErrorCodeQueueVersionConflict, httpconst.ErrorMessageQueueVersionConflict
	case QueueErrorCodeInvalidTransition:
		return httpconst.ErrorCodeQueueInvalidTransition, httpconst.ErrorMessageQueueInvalidTransition
	case QueueErrorCodeNoWaitingEntry:
		return httpconst.ErrorCodeQueueNoWaitingEntry, httpconst.ErrorMessageQueueNoWaitingEntry
	case QueueErrorCodeEntryReciting:
		return httpconst.ErrorCodeQueueEntryReciting, httpconst.ErrorMessageQueueEntryReciting
	case QueueErrorCodeEntryTerminal:
		return httpconst.ErrorCodeQueueEntryTerminal, httpconst.ErrorMessageQueueEntryTerminal
	case QueueErrorCodeRoundFinalized:
		return httpconst.ErrorCodeQueueRoundFinalized, httpconst.ErrorMessageQueueRoundFinalized
	case QueueErrorCodeDuplicateCommand:
		return httpconst.ErrorCodeQueueDuplicateCommand, httpconst.ErrorMessageQueueDuplicateCommand
	case QueueErrorCodeCircleArchived:
		return httpconst.ErrorCodeConflict, httpconst.ErrorMessageCircleArchived
	case QueueErrorCodeOwnGrade:
		return httpconst.ErrorCodeForbidden, httpconst.ErrorMessageForbidden
	default:
		return httpconst.ErrorCodeQueueInvalidRange, strings.TrimSpace(httpconst.ErrorMessageQueueInvalidRange)
	}
}
