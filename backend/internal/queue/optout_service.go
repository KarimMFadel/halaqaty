package queue

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const (
	queueEventOptOutRequested = "queue.opt_out_requested"
	queueEventOptOutDeclined  = "queue.opt_out_declined"
)

// OptOutResult carries the committed opt-out request and the affected queue
// entry after a request or decision.
type OptOutResult struct {
	Request OptOutRequest
	Entry   QueueEntry
}

// OptOutAuditSink receives redacted opt-out lifecycle facts after the database
// transaction commits. ADR-012 keeps the MVP audit sink operational/structured;
// durable queryable audit storage is intentionally deferred.
type OptOutAuditSink interface {
	OptOutRequested(ctx context.Context, actorID, sessionID, entryID string)
	OptOutDecided(ctx context.Context, actorID, sessionID, requestID, decision string)
}

type noopOptOutAuditSink struct{}

func (noopOptOutAuditSink) OptOutRequested(context.Context, string, string, string) {}
func (noopOptOutAuditSink) OptOutDecided(context.Context, string, string, string, string) {
}

// OptOutService owns student opt-out requests and manager decisions.
type OptOutService struct {
	repo  *Repository
	audit OptOutAuditSink
}

// NewOptOutService constructs an unaudited opt-out service; production wiring
// must use NewOptOutServiceWithAudit.
func NewOptOutService(repo *Repository) *OptOutService {
	return NewOptOutServiceWithAudit(repo, nil)
}

// NewOptOutServiceWithAudit constructs an opt-out service with a redacted audit sink.
func NewOptOutServiceWithAudit(repo *Repository, audit OptOutAuditSink) *OptOutService {
	if audit == nil {
		audit = noopOptOutAuditSink{}
	}
	return &OptOutService{repo: repo, audit: audit}
}

// Request resolves the caller's own waiting entry and creates or replays an
// opt-out request under the session's opt-out policy. It locks the session,
// round, and entry in the order that starting a recitation uses, so a request
// that crosses a start ends either before it (and is declined by it) or after
// it (and is refused): once the recitation has started the answer is a
// conflict. A student whose request was declined may ask again while waiting. Under approval_required a pending
// request row is created (idempotent per entry). Under auto_approve the entry
// transitions directly to opted_out with an approved request row and no pending
// state. No memorization_progress or penalty rows are ever written.
func (s *OptOutService) Request(ctx context.Context, sessionID, studentID string) (OptOutResult, error) {
	var result OptOutResult
	err := s.repo.withOpenCircleTx(ctx, sessionID, func(tx *Tx) error {
		policy, err := tx.LockSessionPolicy(ctx, sessionID)
		if err != nil {
			return err
		}
		found, err := tx.FindOwnEntryForSession(ctx, sessionID, studentID)
		if err != nil {
			return err
		}
		round, err := tx.LockRound(ctx, found.QueueID)
		if err != nil {
			return err
		}
		entry, err := tx.LockEntry(ctx, found.ID)
		if err != nil {
			return err
		}
		existing, err := tx.FindOptOutRequestByEntryAndRequester(ctx, entry.ID, studentID)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return err
		}
		if existing.Status == OptOutRequestStatusPending || existing.Status == OptOutRequestStatusApproved {
			result = OptOutResult{Request: existing, Entry: entry}
			return nil
		}
		if isTerminalEntryStatus(entry.Status) {
			return &QueueError{Code: QueueErrorCodeEntryTerminal, Message: "entry has already reached a final state"}
		}
		if policy.Status != "active" || round.Lifecycle != RoundLifecycleActive {
			return &QueueError{Code: QueueErrorCodeRoundFinalized, Message: "round is finalized and no longer accepts changes"}
		}
		if entry.Status != EntryStatusWaiting {
			return &QueueError{Code: QueueErrorCodeEntryReciting, Message: "the recitation has started"}
		}

		switch policy.Policy.OptOut {
		case OptOutPolicyApprovalRequired:
			result, err = s.requestApprovalRequired(ctx, tx, sessionID, round, entry, studentID)
		case OptOutPolicyAutoApprove:
			result, err = s.requestAutoApprove(ctx, tx, sessionID, round, entry, studentID)
		default:
			err = validationError("invalid opt-out policy")
		}
		return err
	})
	if err != nil {
		return OptOutResult{}, err
	}
	return result, nil
}

func (s *OptOutService) requestApprovalRequired(ctx context.Context, tx *Tx, sessionID string, round Round, entry QueueEntry, studentID string) (OptOutResult, error) {
	pending, err := tx.FindPendingOptOutRequestByEntry(ctx, entry.ID)
	if err != nil {
		return OptOutResult{}, err
	}
	if pending != nil {
		return OptOutResult{Request: *pending, Entry: entry}, nil
	}

	request, err := tx.InsertOptOutRequest(ctx, entry.ID, studentID, OptOutRequestStatusPending, nil)
	if err != nil {
		return OptOutResult{}, err
	}
	tx.onCommit(func() { s.audit.OptOutRequested(ctx, studentID, sessionID, entry.ID) })

	if err := tx.insertOptOutEvent(ctx, queueEventOptOutRequested, round, entry, request.ID); err != nil {
		return OptOutResult{}, err
	}
	return OptOutResult{Request: request, Entry: entry}, nil
}

func (s *OptOutService) requestAutoApprove(ctx context.Context, tx *Tx, sessionID string, round Round, entry QueueEntry, studentID string) (OptOutResult, error) {
	existing, err := tx.FindOptOutRequestByEntryAndRequester(ctx, entry.ID, studentID)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return OptOutResult{}, err
	}
	if existing.Status == OptOutRequestStatusApproved {
		return OptOutResult{Request: existing, Entry: entry}, nil
	}

	updated, err := tx.TransitionEntry(ctx, entry.ID, entry.Status, entry.Version, EntryStatusOptedOut, nil, nil, &studentID)
	if err != nil {
		return OptOutResult{}, err
	}
	var roundVersion int64
	if round.SelectedEntryID != nil && *round.SelectedEntryID == entry.ID {
		cleared, err := tx.ClearRoundSelection(ctx, round.ID, entry.ID, round.Version)
		if err != nil {
			return OptOutResult{}, err
		}
		roundVersion = cleared.Version
	} else if err := tx.BumpRoundVersion(ctx, round.ID); err != nil {
		return OptOutResult{}, err
	} else {
		roundVersion = round.Version + 1
	}

	var request OptOutRequest
	if existing.ID != "" {
		request = existing
	} else {
		request, err = tx.InsertOptOutRequest(ctx, entry.ID, studentID, OptOutRequestStatusApproved, &studentID)
		if err != nil {
			return OptOutResult{}, err
		}
	}
	tx.onCommit(func() {
		s.audit.OptOutDecided(ctx, studentID, sessionID, request.ID, string(OptOutRequestStatusApproved))
	})

	if err := tx.InsertOutboxEvent(ctx, OutboxEvent{
		EventID:       uuid.NewString(),
		SessionID:     sessionID,
		RoundID:       entry.QueueID,
		EventType:     queueEventEntryUpdated,
		ResourceID:    &entry.ID,
		RoundVersion:  roundVersion,
		EventMetadata: json.RawMessage(fmt.Sprintf(`{"old_status":%q,"new_status":"opted_out"}`, entry.Status)),
	}); err != nil {
		return OptOutResult{}, err
	}
	return OptOutResult{Request: request, Entry: updated}, nil
}

// Decide applies a manager decision to one pending opt-out request. Approve
// transitions the entry to opted_out; decline terminally closes the request and
// leaves the entry waiting (CHK005). Finalized rounds and stale entry versions
// are rejected before any mutation; an already-decided request returns a clean
// invalid-transition conflict.
func (s *OptOutService) Decide(ctx context.Context, requestID, managerID string, decision OptOutRequestStatus, expectedEntryVersion int64) (OptOutResult, error) {
	return s.decide(ctx, "", requestID, managerID, decision, expectedEntryVersion)
}

// DecideForSession applies a manager decision after verifying the request
// belongs to the session addressed by the route.
func (s *OptOutService) DecideForSession(ctx context.Context, sessionID, requestID, managerID string, decision OptOutRequestStatus, expectedEntryVersion int64) (OptOutResult, error) {
	return s.decide(ctx, sessionID, requestID, managerID, decision, expectedEntryVersion)
}

func (s *OptOutService) decide(ctx context.Context, sessionID, requestID, managerID string, decision OptOutRequestStatus, expectedEntryVersion int64) (OptOutResult, error) {
	if decision != OptOutRequestStatusApproved && decision != OptOutRequestStatusDeclined {
		return OptOutResult{}, &QueueError{Code: QueueErrorCodeValidation, Message: "invalid decision"}
	}
	if err := ValidateExpectedVersion(expectedEntryVersion); err != nil {
		return OptOutResult{}, err
	}

	var result OptOutResult
	err := s.repo.WithTx(ctx, func(tx *Tx) error {
		ownerSession, roundID, entryID, err := tx.OptOutRequestScope(ctx, requestID)
		if err != nil {
			return err
		}
		if sessionID != "" && ownerSession != sessionID {
			return &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "opt-out request does not belong to this session"}
		}
		if err := tx.lockOpenCircle(ctx, ownerSession); err != nil {
			return err
		}
		if err := tx.LockSession(ctx, ownerSession); err != nil {
			return err
		}
		round, err := tx.LockRound(ctx, roundID)
		if err != nil {
			return err
		}
		entry, err := tx.LockEntry(ctx, entryID)
		if err != nil {
			return err
		}
		request, err := tx.LockOptOutRequest(ctx, requestID)
		if err != nil {
			return err
		}
		if round.SessionID != ownerSession || entry.QueueID != round.ID || request.QueueEntryID != entry.ID {
			return &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "opt-out request scope changed"}
		}
		if sessionID != "" && round.SessionID != sessionID {
			return &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "opt-out request does not belong to this session"}
		}
		if round.Lifecycle == RoundLifecycleFinalized {
			return &QueueError{Code: QueueErrorCodeRoundFinalized, Message: "round is finalized and no longer accepts changes"}
		}
		if request.Status != OptOutRequestStatusPending {
			return &QueueError{Code: QueueErrorCodeInvalidTransition, Message: "opt-out request is already decided"}
		}
		if entry.Version != expectedEntryVersion {
			return staleVersionError()
		}
		if decision == OptOutRequestStatusApproved && entry.Status != EntryStatusWaiting {
			return &QueueError{Code: QueueErrorCodeEntryReciting, Message: "only a waiting turn can be skipped"}
		}

		decided, err := tx.DecideOptOutRequest(ctx, requestID, decision, managerID)
		if err != nil {
			return err
		}
		tx.onCommit(func() { s.audit.OptOutDecided(ctx, managerID, round.SessionID, requestID, string(decision)) })

		var roundVersion int64
		if decision == OptOutRequestStatusApproved {
			if _, err := tx.TransitionEntry(ctx, entry.ID, entry.Status, entry.Version, EntryStatusOptedOut, nil, nil, &managerID); err != nil {
				return err
			}
			if round.SelectedEntryID != nil && *round.SelectedEntryID == entry.ID {
				cleared, err := tx.ClearRoundSelection(ctx, round.ID, entry.ID, round.Version)
				if err != nil {
					return err
				}
				roundVersion = cleared.Version
			} else if err := tx.BumpRoundVersion(ctx, round.ID); err != nil {
				return err
			} else {
				roundVersion = round.Version + 1
			}
			if err := tx.InsertOutboxEvent(ctx, OutboxEvent{
				EventID:       uuid.NewString(),
				SessionID:     round.SessionID,
				RoundID:       round.ID,
				EventType:     queueEventEntryUpdated,
				ResourceID:    &entry.ID,
				RoundVersion:  roundVersion,
				EventMetadata: json.RawMessage(fmt.Sprintf(`{"old_status":%q,"new_status":"opted_out"}`, entry.Status)),
			}); err != nil {
				return err
			}
		} else if err := tx.insertOptOutEvent(ctx, queueEventOptOutDeclined, round, entry, requestID); err != nil {
			return err
		}

		finalEntry, err := tx.LockEntry(ctx, entry.ID)
		if err != nil {
			return err
		}
		result = OptOutResult{Request: decided, Entry: finalEntry}
		return nil
	})
	if err != nil {
		return OptOutResult{}, err
	}
	return result, nil
}

// declinePendingOptOut declines the entry's pending request, if any, on behalf
// of the manager who starts its recitation. The caller holds the session,
// round, and entry locks.
func (t *Tx) declinePendingOptOut(ctx context.Context, round Round, entry QueueEntry, managerID string, audit OptOutAuditSink) error {
	pending, err := t.FindPendingOptOutRequestByEntry(ctx, entry.ID)
	if err != nil || pending == nil {
		return err
	}
	if _, err := t.DecideOptOutRequest(ctx, pending.ID, OptOutRequestStatusDeclined, managerID); err != nil {
		return err
	}
	t.onCommit(func() {
		audit.OptOutDecided(ctx, managerID, round.SessionID, pending.ID, string(OptOutRequestStatusDeclined))
	})
	return t.insertOptOutEvent(ctx, queueEventOptOutDeclined, round, entry, pending.ID)
}

// insertOptOutEvent records one event about an opt-out request that leaves its
// entry unchanged.
func (t *Tx) insertOptOutEvent(ctx context.Context, eventType string, round Round, entry QueueEntry, requestID string) error {
	return t.InsertOutboxEvent(ctx, OutboxEvent{
		EventID:      uuid.NewString(),
		SessionID:    round.SessionID,
		RoundID:      round.ID,
		EventType:    eventType,
		ResourceID:   &requestID,
		RoundVersion: round.Version,
		EventMetadata: mustEncodeOptOutMetadata(map[string]string{
			"request_id":     requestID,
			"queue_entry_id": entry.ID,
			"student_id":     entry.StudentID,
		}),
	})
}

func isTerminalEntryStatus(status EntryStatus) bool {
	return status == EntryStatusCompleted || status == EntryStatusSkipped || status == EntryStatusOptedOut
}

func mustEncodeOptOutMetadata(metadata map[string]string) json.RawMessage {
	raw, _ := json.Marshal(metadata)
	return raw
}
