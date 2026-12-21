package queue

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

// ErrUnverifiablePrompt identifies missing, legacy, or inconsistent prompt facts.
var ErrUnverifiablePrompt = errors.New("unverifiable queue prompt occurrence")

// PromptOccurrence contains authenticated original facts for one queue prompt.
type PromptOccurrence struct {
	EventType     string     `json:"event_type"`
	RecipientID   string     `json:"recipient_id"`
	QueueEntryID  string     `json:"queue_entry_id"`
	Position      int        `json:"position,omitempty"`
	RoundType     RoundType  `json:"round_type,omitempty"`
	SurahID       int        `json:"surah_id,omitempty"`
	FromAyah      int        `json:"from_ayah,omitempty"`
	ToSurahID     *int       `json:"to_surah_id,omitempty"`
	ToAyah        int        `json:"to_ayah,omitempty"`
	SessionID     string     `json:"-"`
	RoundID       string     `json:"-"`
	RoundVersion  int64      `json:"-"`
	SourceEventAt time.Time  `json:"-"`
	InvalidatedAt *time.Time `json:"-"`
}

func (p PromptOccurrence) quranRange() QuranRange {
	return QuranRange{SurahID: p.SurahID, FromAyah: p.FromAyah, ToSurahID: p.ToSurahID, ToAyah: p.ToAyah}
}

func validatePromptFacts(raw json.RawMessage, ordinal int, parent, id, kind, recipient, entry string) (PromptOccurrence, error) {
	var metadata struct {
		Version     int               `json:"prompt_occurrences_version"`
		Occurrences []json.RawMessage `json:"prompt_occurrences"`
	}
	if json.Unmarshal(raw, &metadata) != nil || metadata.Version != 1 || metadata.Occurrences == nil || ordinal < 0 || ordinal >= len(metadata.Occurrences) {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	var fact PromptOccurrence
	decoder := json.NewDecoder(bytes.NewReader(metadata.Occurrences[ordinal]))
	decoder.DisallowUnknownFields()
	if decoder.Decode(&fact) != nil {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	for _, value := range []string{parent, id, recipient, entry} {
		parsed, err := uuid.Parse(value)
		if err != nil || parsed.String() != value {
			return PromptOccurrence{}, ErrUnverifiablePrompt
		}
	}
	if fact.EventType != kind || fact.RecipientID != recipient || fact.QueueEntryID != entry || projectedEventID(parent, kind, recipient) != id {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	switch kind {
	case "queue.next_soon":
		if fact.Position < 1 || fact.RoundType != "" || fact.SurahID != 0 || fact.FromAyah != 0 || fact.ToSurahID != nil || fact.ToAyah != 0 {
			return PromptOccurrence{}, ErrUnverifiablePrompt
		}
	case "queue.your_turn":
		if fact.Position != 0 || (fact.RoundType != RoundTypeNewMemorization && fact.RoundType != RoundTypeRevision && fact.RoundType != RoundTypeOldRevision && fact.RoundType != RoundTypeTest) || fact.quranRange().Validate() != nil {
			return PromptOccurrence{}, ErrUnverifiablePrompt
		}
	default:
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	return fact, nil
}

// ResolvePromptOccurrence authenticates a projected ID against indexed immutable facts.
func (r *Repository) ResolvePromptOccurrence(ctx context.Context, id string) (PromptOccurrence, error) {
	parsed, err := uuid.Parse(id)
	if err != nil || parsed.String() != id {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	var parent, kind, recipient, entry, session, round string
	var ordinal int
	var version int64
	var source *time.Time
	var invalidated *time.Time
	var metadata json.RawMessage
	err = r.pool.QueryRow(ctx, resolvePromptOccurrenceQuery, id).Scan(&parent, &ordinal, &kind, &recipient, &entry, &invalidated, &session, &round, &version, &source, &metadata)
	if errors.Is(err, pgx.ErrNoRows) {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	if err != nil {
		return PromptOccurrence{}, fmt.Errorf("resolve queue prompt: %w", err)
	}
	if source == nil {
		return PromptOccurrence{}, ErrUnverifiablePrompt
	}
	fact, err := validatePromptFacts(metadata, ordinal, parent, id, kind, recipient, entry)
	if err != nil {
		return PromptOccurrence{}, err
	}
	fact.SessionID, fact.RoundID, fact.RoundVersion, fact.SourceEventAt, fact.InvalidatedAt = session, round, version, source.UTC(), invalidated
	return fact, nil
}

// PromptOccurrenceEligible rechecks an authenticated prompt against current queue and membership state.
func (r *Repository) PromptOccurrenceEligible(ctx context.Context, id, recipient, session, kind string) (bool, error) {
	fact, err := r.ResolvePromptOccurrence(ctx, id)
	if errors.Is(err, ErrUnverifiablePrompt) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if fact.RecipientID != recipient || fact.SessionID != session || fact.EventType != kind || fact.InvalidatedAt != nil {
		return false, nil
	}
	var eligible bool
	if err := r.pool.QueryRow(ctx, promptOccurrenceEligibleQuery, id, recipient, session, kind).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check queue prompt eligibility: %w", err)
	}
	return eligible, nil
}

// GradeNotificationEligible rechecks, before a grade push is sent, that the
// recipient is the graded student, is still a member of a circle that is not
// archived, and was not removed from the session.
func (r *Repository) GradeNotificationEligible(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceRecitation || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	var eligible bool
	if err := r.pool.QueryRow(ctx, gradeNotificationEligibleQuery, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check grade notification eligibility: %w", err)
	}
	return eligible, nil
}

func (t *Tx) promptNext(ctx context.Context, roundID string) (*PromptOccurrence, error) {
	var fact PromptOccurrence
	err := t.tx.QueryRow(ctx, currentPromptNextQuery, roundID).Scan(&fact.QueueEntryID, &fact.RecipientID, &fact.Position)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("load next queue prompt: %w", err)
	}
	fact.EventType = "queue.next_soon"
	return &fact, nil
}

func (t *Tx) rememberPromptNext(ctx context.Context, roundID string) error {
	if t.promptBefore == nil {
		t.promptBefore = make(map[string]*PromptOccurrence)
	}
	if _, ok := t.promptBefore[roundID]; ok {
		return nil
	}
	fact, err := t.promptNext(ctx, roundID)
	if err != nil {
		return err
	}
	t.promptBefore[roundID] = fact
	return nil
}

func (t *Tx) capturePrompts(ctx context.Context, event OutboxEvent) (json.RawMessage, time.Time, []PromptOccurrence, error) {
	var source time.Time
	if err := t.tx.QueryRow(ctx, promptSourceTimeQuery).Scan(&source); err != nil {
		return nil, source, nil, fmt.Errorf("capture prompt source time: %w", err)
	}
	metadata, err := queueEventMetadata(event.EventMetadata)
	if err != nil {
		return nil, source, nil, err
	}
	if metadata == nil {
		return nil, source, nil, validationError("invalid outbox metadata")
	}
	facts := make([]PromptOccurrence, 0, 2)
	before, tracked := t.promptBefore[event.RoundID]
	if tracked {
		after, err := t.promptNext(ctx, event.RoundID)
		if err != nil {
			return nil, source, nil, err
		}
		if before != nil && (after == nil || before.QueueEntryID != after.QueueEntryID) {
			if _, err := t.tx.Exec(ctx, invalidatePromptOccurrenceQuery, before.QueueEntryID, source); err != nil {
				return nil, source, nil, fmt.Errorf("invalidate next queue prompt: %w", err)
			}
		}
		if after != nil && (before == nil || before.QueueEntryID != after.QueueEntryID) {
			facts = append(facts, *after)
		}
		t.promptBefore[event.RoundID] = after
	}
	if event.EventType == queueEventEntryUpdated && metadataString(metadata, "new_status") == string(EntryStatusReciting) && event.ResourceID != nil {
		fact := PromptOccurrence{EventType: "queue.your_turn"}
		if err := t.tx.QueryRow(ctx, promptEntryFactsQuery, *event.ResourceID, event.RoundID).Scan(&fact.QueueEntryID, &fact.RecipientID, &fact.RoundType, &fact.SurahID, &fact.FromAyah, &fact.ToSurahID, &fact.ToAyah); err != nil {
			return nil, source, nil, fmt.Errorf("capture current queue turn: %w", err)
		}
		facts = append(facts, fact)
	}
	metadata["prompt_occurrences_version"] = 1
	metadata["prompt_occurrences"] = facts
	raw, err := json.Marshal(metadata)
	return raw, source.UTC(), facts, err
}
