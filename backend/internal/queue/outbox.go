package queue

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math/rand"
	"slices"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

const outboxRetryLimit = 5

// OutboxStore is the small persistence seam required by asynchronous delivery.
type OutboxStore interface {
	ClaimDueOutboxEvents(context.Context, int) ([]OutboxEvent, error)
	ClaimReplayOutboxEvents(context.Context, int) ([]OutboxEvent, error)
	MarkOutboxDelivered(context.Context, string) error
	RetryOutboxEvent(context.Context, string, time.Time) error
	ParkOutboxEvent(context.Context, string) error
}

// OutboxProjector performs one committed outbox operation. Client event
// projectors reconstruct visibility-filtered payloads from PostgreSQL. Metadata
// alone is never a client payload because it excludes grade, notes, and names.
type OutboxProjector interface {
	ProjectAndDeliver(context.Context, OutboxEvent) error
}

// ParkedOutboxAlerter receives retry-exhaustion notifications.
type ParkedOutboxAlerter interface {
	AlertOutboxParked(context.Context, OutboxEvent)
}

// OutboxDispatcher performs at-least-once delivery without changing
// committed queue truth when realtime delivery fails.
type OutboxDispatcher struct {
	store     OutboxStore
	projector OutboxProjector
	metrics   *metrics.QueueMetrics
	alerter   ParkedOutboxAlerter
	now       func() time.Time
	jitter    func(time.Duration) time.Duration
}

// NewOutboxDispatcher constructs a dispatcher. now and jitter are injected
// to keep retry behavior deterministic in tests.
func NewOutboxDispatcher(store OutboxStore, projector OutboxProjector, queueMetrics *metrics.QueueMetrics, alerter ParkedOutboxAlerter, now func() time.Time, jitter func(time.Duration) time.Duration) *OutboxDispatcher {
	if now == nil {
		now = time.Now
	}
	if jitter == nil {
		jitter = defaultOutboxJitter
	}
	return &OutboxDispatcher{store: store, projector: projector, metrics: queueMetrics, alerter: alerter, now: now, jitter: jitter}
}

// defaultOutboxJitter applies bounded +/-10% jitter to avoid synchronized
// retry bursts while preserving the configured exponential schedule.
func defaultOutboxJitter(delay time.Duration) time.Duration {
	if delay <= 0 {
		return 0
	}
	delta := delay / 10
	if delta == 0 {
		return delay
	}
	return delay - delta + time.Duration(rand.Int63n(int64(2*delta)+1))
}

// DispatchDue delivers the currently due client events.
func (d *OutboxDispatcher) DispatchDue(ctx context.Context, limit int) error {
	if d.store == nil || d.projector == nil {
		return fmt.Errorf("outbox dispatcher requires store and projector")
	}
	events, err := d.store.ClaimDueOutboxEvents(ctx, limit)
	if err != nil {
		return fmt.Errorf("claim due outbox events: %w", err)
	}
	for _, event := range events {
		if err := d.Dispatch(ctx, event); err != nil {
			return err
		}
	}
	return nil
}

// Replay processes pending and parked rows after startup recovery.
func (d *OutboxDispatcher) Replay(ctx context.Context, limit int) error {
	if d.store == nil || d.projector == nil {
		return fmt.Errorf("outbox dispatcher requires store and projector")
	}
	events, err := d.store.ClaimReplayOutboxEvents(ctx, limit)
	if err != nil {
		return fmt.Errorf("claim outbox replay: %w", err)
	}
	for _, event := range events {
		if err := d.Dispatch(ctx, event); err != nil {
			return err
		}
	}
	return nil
}

// Dispatch delivers one committed event or schedules its retry/parking.
func (d *OutboxDispatcher) Dispatch(ctx context.Context, event OutboxEvent) error {
	if d.store == nil || d.projector == nil {
		return fmt.Errorf("outbox dispatcher requires store and projector")
	}
	if err := d.projector.ProjectAndDeliver(ctx, event); err == nil {
		if err := d.store.MarkOutboxDelivered(ctx, event.EventID); err != nil {
			return fmt.Errorf("mark outbox event delivered: %w", err)
		}
		return nil
	}
	if event.AttemptCount >= outboxRetryLimit {
		if err := d.store.ParkOutboxEvent(ctx, event.EventID); err != nil {
			return fmt.Errorf("park exhausted outbox event: %w", err)
		}
		if d.metrics != nil {
			d.metrics.RecordOutboxParked()
		}
		if d.alerter != nil {
			d.alerter.AlertOutboxParked(ctx, event)
		}
		return nil
	}
	delay := time.Second << event.AttemptCount
	delay = d.jitter(delay)
	if delay < 0 {
		delay = 0
	}
	if err := d.store.RetryOutboxEvent(ctx, event.EventID, d.now().UTC().Add(delay)); err != nil {
		return fmt.Errorf("schedule outbox retry: %w", err)
	}
	return nil
}

// RealtimeOutboxProjector reconstructs redacted client events from committed
// queue state before delivering them through the authenticated session hub.
type RealtimeOutboxProjector struct {
	repo          *Repository
	hub           *realtime.Hub
	notifications notificationCreator
}

type notificationCreator interface {
	Create(context.Context, notifications.CreateInput) (uuid.UUID, bool, error)
}

// NewRealtimeOutboxProjector constructs the US1 queue-to-hub projector.
func NewRealtimeOutboxProjector(repo *Repository, hub *realtime.Hub, creators ...notificationCreator) *RealtimeOutboxProjector {
	projector := &RealtimeOutboxProjector{repo: repo, hub: hub}
	if len(creators) != 0 {
		projector.notifications = creators[0]
	}
	return projector
}

// SetNotificationCreator enables queue source notification projections.
func (p *RealtimeOutboxProjector) SetNotificationCreator(creator interface {
	Create(context.Context, notifications.CreateInput) (uuid.UUID, bool, error)
}) {
	p.notifications = creator
}

// QueueState supplies the visibility-filtered snapshot sent after an authorized
// session-topic subscription.
func (p *RealtimeOutboxProjector) QueueState(ctx context.Context, actorID, sessionID string) (map[string]any, error) {
	if p == nil || p.repo == nil {
		return nil, errors.New("queue realtime projector is not configured")
	}
	role, err := p.repo.QueueReaderRole(ctx, sessionID, actorID)
	if err != nil {
		return nil, err
	}
	if role == "" {
		return nil, errors.New("queue session topic unauthorized")
	}
	round, err := p.repo.CurrentRound(ctx, sessionID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	state, err := p.repo.LoadQueueState(ctx, round.ID, Viewer{UserID: actorID, IsManager: role == "teacher" || role == "supervisor"})
	if err != nil {
		return nil, err
	}
	payload, err := queueStateResponse(ctx, p.repo, state)
	if err != nil {
		return nil, err
	}
	entries, _ := payload["entries"].([]map[string]any)
	for _, entry := range entries {
		entry["queue_entry_id"] = entry["id"]
		delete(entry, "id")
	}
	return realtimeEnvelope(realtime.EventQueueState, projectedEventID(round.ID+":"+strconv.FormatInt(state.Round.Version, 10), actorID, realtime.EventQueueState), payload), nil
}

// ProjectAndDeliver projects one committed US1 outbox row through the hub.
func (p *RealtimeOutboxProjector) ProjectAndDeliver(ctx context.Context, event OutboxEvent) error {
	if p == nil || p.repo == nil || p.hub == nil {
		return errors.New("queue realtime projector is not configured")
	}
	if !isQueueEvent(event.EventType) {
		return nil
	}
	topic, err := realtime.NewSessionTopic(event.SessionID)
	if err != nil {
		return fmt.Errorf("build queue session topic: %w", err)
	}
	state, err := p.repo.LoadQueueState(ctx, event.RoundID, Viewer{IsManager: true})
	if err != nil {
		return fmt.Errorf("load queue event state: %w", err)
	}
	metadata, err := queueEventMetadata(event.EventMetadata)
	if err != nil {
		return err
	}
	if err := p.projectGradeNotification(ctx, event, metadata); err != nil {
		return err
	}
	payload, err := p.eventPayload(ctx, event, state, metadata)
	if err != nil {
		return err
	}
	envelope := realtimeEnvelope(event.EventType, event.EventID, payload)
	switch event.EventType {
	case realtime.EventQueueOptOutRequested, realtime.EventQueueRoundPrepared:
		err = p.deliverToRecipients(ctx, topic, event.SessionID, envelope, isManagerViewer)
	case realtime.EventQueueOptOutDeclined:
		studentID := metadataString(metadata, "student_id")
		err = p.deliverToRecipients(ctx, topic, event.SessionID, envelope, func(viewer Viewer, _ GradeVisibility) bool {
			return viewer.IsManager || viewer.UserID == studentID
		})
	case realtime.EventQueueGradeSubmitted:
		err = p.deliverGradeSubmitted(ctx, topic, event, state, envelope)
	case realtime.EventQueueReordered:
		if metadataString(metadata, "order_kind") == "preorder_students" {
			err = p.deliverToRecipients(ctx, topic, event.SessionID, envelope, isManagerViewer)
			break
		}
		fallthrough
	default:
		err = p.deliverToRecipients(ctx, topic, event.SessionID, envelope, anyViewer)
	}
	if err != nil {
		return err
	}
	if _, versioned := metadata["prompt_occurrences_version"]; !versioned {
		return nil
	}
	return p.deliverCapturedPrompts(ctx, topic, event)
}

// eventPayload builds the event's payload without the identity of an erased
// student. Delivery is still authorized by the stored student ID.
func (p *RealtimeOutboxProjector) eventPayload(ctx context.Context, event OutboxEvent, state QueueState, metadata map[string]any) (map[string]any, error) {
	payload, err := p.storedEventPayload(ctx, event, state, metadata)
	if err != nil {
		return nil, err
	}
	studentID, _ := payload["student_id"].(string)
	if studentID == "" {
		return payload, nil
	}
	names, err := p.repo.DisplayNames(ctx, []string{studentID})
	if err != nil {
		return nil, err
	}
	payload["student_id"], _ = studentIdentity(names, studentID)
	return payload, nil
}

func (p *RealtimeOutboxProjector) storedEventPayload(ctx context.Context, event OutboxEvent, state QueueState, metadata map[string]any) (map[string]any, error) {
	round := state.Round
	base := map[string]any{"session_id": event.SessionID, "round_id": event.RoundID, "version": event.RoundVersion}
	switch event.EventType {
	case realtime.EventQueueRoundStarted:
		if err := p.addRange(ctx, base, round.quranRange()); err != nil {
			return nil, err
		}
		base["round_number"] = round.RoundNumber
		base["round_type"] = round.Type
		base["lifecycle"] = round.Lifecycle
		base["grading_required"] = round.GradingRequired
	case realtime.EventQueueReordered:
		kind := metadataString(metadata, "order_kind")
		base["order_kind"] = kind
		base["ordered_ids"] = orderedQueueIDs(state, kind)
	case realtime.EventQueueAdvanced:
		base["selected_entry_id"] = selectedEntryID(event, round, metadata)
	case realtime.EventQueueEntryUpdated:
		entry, ok := queueEntry(state, event.ResourceID)
		if !ok {
			return nil, errors.New("queue entry update resource is unavailable")
		}
		base["queue_entry_id"] = entry.ID
		base["student_id"] = entry.StudentID
		base["old_status"] = metadataString(metadata, "old_status")
		base["new_status"] = metadataString(metadata, "new_status")
		base["position"] = entry.Position
		base["entry_version"] = entry.Version
	case realtime.EventQueueGradeSubmitted:
		entry, ok := queueEntry(state, event.ResourceID)
		if !ok {
			return nil, errors.New("queue grade submitted resource is unavailable")
		}
		base["queue_entry_id"] = entry.ID
		base["student_id"] = entry.StudentID
		base["grade"] = entry.Grade
		base["notes"] = entry.TeacherNotes
		base["position"] = entry.Position
		base["entry_version"] = entry.Version
	case realtime.EventQueuePolicyChanged:
		policy, err := p.repo.SessionPolicy(ctx, event.SessionID)
		if err != nil {
			return nil, err
		}
		base = map[string]any{"session_id": event.SessionID, "policy": policyResponse(policy.Policy)}
	case realtime.EventQueueRoundFinalized:
		base["round_id"] = event.RoundID
		base["reason"] = metadataString(metadata, "reason")
	case realtime.EventQueueRoundPrepared:
		base["round_number"] = round.RoundNumber
	case realtime.EventQueueOptOutRequested, realtime.EventQueueOptOutDeclined:
		base["request_id"] = stringOrEmpty(event.ResourceID)
		base["queue_entry_id"] = metadataString(metadata, "queue_entry_id")
		base["student_id"] = metadataString(metadata, "student_id")
	default:
		return nil, errors.New("unsupported queue event")
	}
	return base, nil
}

// addRange names the end Surah only when the range ends in another Surah.
func (p *RealtimeOutboxProjector) addRange(ctx context.Context, payload map[string]any, quranRange QuranRange) error {
	start, err := p.repo.SurahNames(ctx, quranRange.SurahID)
	if err != nil {
		return err
	}
	payload["surah_id"], payload["surah_name"] = quranRange.SurahID, start.Transliterated
	payload["from_ayah"], payload["to_ayah"] = quranRange.FromAyah, quranRange.ToAyah
	if quranRange.ToSurahID == nil {
		return nil
	}
	end, err := p.repo.SurahNames(ctx, *quranRange.ToSurahID)
	if err != nil {
		return err
	}
	payload["to_surah_id"], payload["to_surah_name"] = *quranRange.ToSurahID, end.Transliterated
	return nil
}

func stringOrEmpty(value *string) string {
	if value == nil {
		return ""
	}
	return *value
}

func (p *RealtimeOutboxProjector) deliverGradeSubmitted(ctx context.Context, topic realtime.Topic, event OutboxEvent, state QueueState, envelope map[string]any) error {
	entry, ok := queueEntry(state, event.ResourceID)
	if !ok {
		return errors.New("queue grade submitted resource is unavailable")
	}
	return p.deliverToRecipients(ctx, topic, event.SessionID, envelope, func(viewer Viewer, visibility GradeVisibility) bool {
		return canViewEntryDetails(visibility, viewer, entry.StudentID)
	})
}

// recipientFilter narrows the session's current recipients for one event, using
// the grade visibility read in the same snapshot.
type recipientFilter func(Viewer, GradeVisibility) bool

func anyViewer(Viewer, GradeVisibility) bool { return true }

func isManagerViewer(viewer Viewer, _ GradeVisibility) bool { return viewer.IsManager }

// deliverToRecipients sends one event to the topic's connections whose user is
// still a circle member, was not removed from the session, and satisfies allow,
// on a device that is still signed in. An archived circle has no recipients. The
// hub checks a topic only at subscribe time, so this is what stops later events
// on sockets that are already open.
func (p *RealtimeOutboxProjector) deliverToRecipients(ctx context.Context, topic realtime.Topic, sessionID string, envelope map[string]any, allow recipientFilter) error {
	eventID, _ := envelope["event_id"].(string)
	return p.hub.BroadcastAuthorized(ctx, topic, realtime.AuthorizedDelivery{
		EventID: eventID, Payload: envelope, Authorize: p.authorizeCurrentRecipients(sessionID, allow),
	})
}

// AuthorizeSessionRecipients builds the authorizer for one live session event
// that every current recipient may see, such as a raised hand.
func (p *RealtimeOutboxProjector) AuthorizeSessionRecipients(sessionID string) realtime.DeliveryAuthorizer {
	return p.authorizeCurrentRecipients(sessionID, anyViewer)
}

// authorizeCurrentRecipients builds the authorizer for one delivery. Recipients
// load once, on the first check, so they are read after the hub picks its
// targets and the query count does not grow with the audience. A failed read is
// an error, never a denial, so the delivery can be retried.
func (p *RealtimeOutboxProjector) authorizeCurrentRecipients(sessionID string, allow recipientFilter) realtime.DeliveryAuthorizer {
	var recipients *SessionRecipients
	return func(ctx context.Context, connection realtime.ConnectionIdentity) (bool, error) {
		if recipients == nil {
			current, err := p.repo.SessionRecipients(ctx, sessionID)
			if err != nil {
				return false, fmt.Errorf("reauthorize session delivery: %w", err)
			}
			recipients = &current
		}
		viewer, eligible := recipients.viewer(connection)
		return eligible && allow(viewer, recipients.GradeVisibility), nil
	}
}

// viewer returns the connection's current viewer. It reports false when the user
// may no longer receive the session's events or the connection's own backend
// session is not active.
func (r SessionRecipients) viewer(connection realtime.ConnectionIdentity) (Viewer, bool) {
	member, ok := r.members[connection.UserID]
	if !ok {
		return Viewer{}, false
	}
	// The identity carries the client's header value, so compare canonical IDs.
	backendSession, err := uuid.Parse(connection.SessionID)
	if err != nil || !slices.Contains(member.backendSessions, backendSession.String()) {
		return Viewer{}, false
	}
	return Viewer{UserID: connection.UserID, IsManager: member.role == "teacher" || member.role == "supervisor"}, true
}

func (p *RealtimeOutboxProjector) deliverCapturedPrompts(ctx context.Context, topic realtime.Topic, event OutboxEvent) error {
	var captured struct {
		Version     int                `json:"prompt_occurrences_version"`
		Occurrences []PromptOccurrence `json:"prompt_occurrences"`
	}
	if err := json.Unmarshal(event.EventMetadata, &captured); err != nil || captured.Version != 1 || captured.Occurrences == nil || event.SourceEventAt == nil {
		return ErrUnverifiablePrompt
	}
	for _, item := range captured.Occurrences {
		id := projectedEventID(event.EventID, item.EventType, item.RecipientID)
		fact, err := p.repo.ResolvePromptOccurrence(ctx, id)
		if errors.Is(err, ErrUnverifiablePrompt) {
			continue
		}
		if err != nil {
			return err
		}
		if fact.SessionID != event.SessionID || fact.RoundID != event.RoundID || fact.RoundVersion != event.RoundVersion {
			continue
		}
		eligible, err := p.repo.PromptOccurrenceEligible(ctx, id, fact.RecipientID, fact.SessionID, fact.EventType)
		if err != nil {
			return err
		}
		if p.notifications != nil {
			recipient, err := uuid.Parse(fact.RecipientID)
			if err != nil {
				return ErrUnverifiablePrompt
			}
			session, err := uuid.Parse(fact.SessionID)
			if err != nil {
				return ErrUnverifiablePrompt
			}
			input := queueTurnNoticeInput(id, fact.EventType, recipient, session, fact.SourceEventAt)
			input.SuppressPush = !eligible
			if err := p.notifyOpenAccount(ctx, input); err != nil {
				return fmt.Errorf("create captured queue notification: %w", err)
			}
		}
		payload := map[string]any{"session_id": fact.SessionID, "round_id": fact.RoundID, "queue_entry_id": fact.QueueEntryID, "version": fact.RoundVersion}
		if fact.EventType == realtime.EventQueueNextSoon {
			payload["position"] = fact.Position
		} else {
			payload["round_type"] = fact.RoundType
			if err := p.addRange(ctx, payload, fact.quranRange()); err != nil {
				return err
			}
		}
		envelope := realtimeEnvelope(fact.EventType, id, payload)
		envelope["occurred_at"] = fact.SourceEventAt.Format(time.RFC3339Nano)
		isRecipient := func(viewer Viewer, _ GradeVisibility) bool { return viewer.UserID == fact.RecipientID }
		if err := p.deliverToRecipients(ctx, topic, fact.SessionID, envelope, isRecipient); err != nil {
			return err
		}
	}
	return nil
}

func (p *RealtimeOutboxProjector) projectGradeNotification(ctx context.Context, event OutboxEvent, metadata map[string]any) error {
	if p.notifications == nil || event.EventType != realtime.EventQueueGradeSubmitted || metadataString(metadata, "graded") != "true" {
		return nil
	}
	studentID, err := uuid.Parse(metadataString(metadata, "student_id"))
	if err != nil {
		return fmt.Errorf("parse grade notification recipient: %w", err)
	}
	if event.ResourceID == nil {
		return errors.New("grade notification is missing its queue entry reference")
	}
	progressID, err := p.repo.ProgressIDForEntry(ctx, *event.ResourceID)
	if err != nil {
		return fmt.Errorf("load grade notification source reference: %w", err)
	}
	input := gradePostedNoticeInput(event.EventID, studentID, progressID, time.Now().UTC())
	if err := p.notifyOpenAccount(ctx, input); err != nil {
		return fmt.Errorf("create grade notification: %w", err)
	}
	return nil
}

// notifyOpenAccount stores a notice unless the recipient closed their account
// after the event.
func (p *RealtimeOutboxProjector) notifyOpenAccount(ctx context.Context, input notifications.CreateInput) error {
	open, err := p.repo.AccountOpen(ctx, input.RecipientID)
	if err != nil || !open {
		return err
	}
	_, _, err = p.notifications.Create(ctx, input)
	return err
}

func queueTurnNoticeInput(sourceEventID, eventType string, recipientID, sessionID uuid.UUID, now time.Time) notifications.CreateInput {
	typeID, title, body := notifications.EventQueueNextSoon, "You're next", "Your recitation turn is coming up."
	if eventType == realtime.EventQueueYourTurn {
		typeID, title, body = notifications.EventQueueYourTurn, "Your turn", "It's your turn to recite."
	}
	expires := now.Add(24 * time.Hour)
	return notifications.CreateInput{RecipientID: recipientID, Type: typeID, SourceEventID: sourceEventID,
		SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: sessionID}, Title: title, Body: body, CreatedAt: &now, PushExpiresAt: expires}
}

func gradePostedNoticeInput(sourceEventID string, studentID, progressID uuid.UUID, now time.Time) notifications.CreateInput {
	expires := now.Add(24 * time.Hour)
	return notifications.CreateInput{RecipientID: studentID, Type: notifications.EventGradePosted, SourceEventID: sourceEventID,
		SourceRef: notifications.SourceRef{Type: notifications.SourceRecitation, ID: progressID}, Title: "New grade", Body: "A recitation grade is ready to view.", CreatedAt: &now, PushExpiresAt: expires}
}

func isQueueEvent(eventType string) bool {
	switch eventType {
	case realtime.EventQueueRoundStarted, realtime.EventQueueReordered, realtime.EventQueueAdvanced,
		realtime.EventQueueEntryUpdated, realtime.EventQueuePolicyChanged, realtime.EventQueueOptOutRequested, realtime.EventQueueOptOutDeclined,
		realtime.EventQueueGradeSubmitted, realtime.EventQueueRoundFinalized, realtime.EventQueueRoundPrepared:
		return true
	default:
		return false
	}
}

func queueEventMetadata(raw json.RawMessage) (map[string]any, error) {
	var metadata map[string]any
	if err := json.Unmarshal(raw, &metadata); err != nil {
		return nil, fmt.Errorf("decode queue event metadata: %w", err)
	}
	return metadata, nil
}

func metadataString(metadata map[string]any, key string) string {
	value, _ := metadata[key].(string)
	return value
}

func selectedEntryID(event OutboxEvent, round Round, metadata map[string]any) string {
	if event.ResourceID != nil {
		return *event.ResourceID
	}
	if id := metadataString(metadata, "selected_entry_id"); id != "" {
		return id
	}
	if round.SelectedEntryID != nil {
		return *round.SelectedEntryID
	}
	return ""
}

func orderedQueueIDs(state QueueState, kind string) []string {
	if kind == "preorder_students" {
		ids := make([]string, 0, len(state.Preorder))
		for _, candidate := range state.Preorder {
			ids = append(ids, candidate.StudentID)
		}
		return ids
	}
	ids := make([]string, 0, len(state.Entries))
	for _, entry := range state.Entries {
		ids = append(ids, entry.ID)
	}
	return ids
}

func queueEntry(state QueueState, entryID *string) (QueueEntry, bool) {
	if entryID == nil {
		return QueueEntry{}, false
	}
	for _, entry := range state.Entries {
		if entry.ID == *entryID {
			return entry, true
		}
	}
	return QueueEntry{}, false
}

func realtimeEnvelope(eventType, eventID string, payload map[string]any) map[string]any {
	return map[string]any{"type": eventType, "event_id": eventID, "occurred_at": time.Now().UTC().Format(time.RFC3339Nano), "payload": payload}
}

func projectedEventID(parentID, eventType, recipient string) string {
	return uuid.NewSHA1(uuid.NameSpaceURL, []byte(parentID+"|"+eventType+"|"+recipient)).String()
}
