package notifications

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"math/rand"
	"time"

	"github.com/google/uuid"
)

const (
	// MaxPushAttempts is the per-device delivery-attempt ceiling before parking.
	MaxPushAttempts = 5
	// maxPushRetryDelay caps any single jittered retry delay.
	maxPushRetryDelay = 30 * time.Second
	// DefaultDispatchInterval is the periodic dispatch cadence used when Run
	// receives a non-positive interval.
	DefaultDispatchInterval = 5 * time.Second
	// DefaultDispatchLimit bounds one dispatch batch at MVP scale.
	DefaultDispatchLimit = 50
	// dispatchLeaseInterval is the fixed claim lease: a claimed intent is not
	// re-claimable until the lease expires, which prevents concurrent
	// double-dispatch across dispatcher instances and recovers rows orphaned
	// by a crash. It exceeds maxPushRetryDelay so normal retry scheduling
	// always shortens the lease.
	dispatchLeaseInterval = 60 * time.Second
	// pushSendTimeout bounds one provider send. A wedged FCM call must not
	// stall the batch. A
	// timeout surfaces as a transient failure and takes the normal retry
	// path; delivery stays at-least-once (a crash between provider
	// acceptance and persistence can still re-send on retry).
	pushSendTimeout = 10 * time.Second
	// dispatchWorkTimeout bounds the claim and all work to less than the lease.
	dispatchWorkTimeout = 45 * time.Second
)

// Safe error classes persisted for operational diagnosis; raw provider
// payloads are never stored or logged.
const (
	// ErrorClassInvalidToken marks a token the provider rejected as unregistered.
	ErrorClassInvalidToken = "invalid_token"
	// ErrorClassTransientProvider marks a retryable provider/transport failure.
	ErrorClassTransientProvider = "transient_provider_error"
)

// ErrInvalidDeviceToken is returned (wrapped) by a PushSender when FCM rejects
// the registration token as unregistered; the token is then deleted through
// the F-001 token-lifecycle seam and never retried.
var ErrInvalidDeviceToken = errors.New("notifications: device token rejected as unregistered")

// DeliveryState is the push-delivery state of one notification occurrence.
// It describes push projection only and never claims handset receipt or read.
type DeliveryState string

const (
	// DeliveryPendingNoDevice holds the intent until token registration or expiry.
	DeliveryPendingNoDevice DeliveryState = "pending_no_device"
	// DeliveryPendingAttempt marks the intent eligible for dispatch attempts.
	DeliveryPendingAttempt DeliveryState = "pending_attempt"
	// DeliveryAccepted means at least one device send was provider-accepted.
	DeliveryAccepted DeliveryState = "accepted_by_provider"
	// DeliverySuppressedPreference is terminal: the type was OFF at first dispatch.
	DeliverySuppressedPreference DeliveryState = "suppressed_preference"
	// DeliverySuppressedQuietHours is terminal: quiet hours blocked dispatch.
	DeliverySuppressedQuietHours DeliveryState = "suppressed_quiet_hours"
	// DeliveryExpired is terminal: the push expiry passed without acceptance.
	DeliveryExpired DeliveryState = "expired"
	// DeliveryExhausted is terminal: every device attempt was parked.
	DeliveryExhausted DeliveryState = "exhausted"
)

// DispatchIntent is one claimed durable notification ready for dispatch work.
type DispatchIntent struct {
	ID                 uuid.UUID
	UserID             uuid.UUID
	Type               EventType
	SourceEventID      string
	SourceRef          SourceRef
	Title              string
	Body               string
	PushExpiresAt      time.Time
	PreferenceOverride bool
}

// DeviceTarget is one registered device due a send for a notification.
// Token is the raw FCM registration value: it is used only for the send and
// the owner-scoped deletion seam, and is never logged or persisted here.
type DeviceTarget struct {
	DeviceTokenID uuid.UUID
	Token         string
	AttemptCount  int
}

// DispatchGates carries the current recipient settings: the type preference and
// quiet hours that gate a push, and the profile language its text is sent in.
type DispatchGates struct {
	PreferenceEnabled bool
	QuietHours        QuietHours
	Language          string
}

// PushMessage is the lock-screen-safe generic projection sent through FCM.
type PushMessage struct {
	Token          string
	Title          string
	Body           string
	NotificationID uuid.UUID
	Type           EventType
	SourceRef      SourceRef
}

// PushSender delivers one push. Implementations return a wrapped
// ErrInvalidDeviceToken for unregistered tokens; any other error is treated
// as transient and retried with bounded backoff. Real Firebase Admin wiring
// is feature task T014; tests inject fakes.
type PushSender interface {
	Send(ctx context.Context, message PushMessage) error
}

// DeviceTokenRemover deletes an invalid registration token through the F-001
// auth token-lifecycle boundary; auth.SessionRepository satisfies it.
type DeviceTokenRemover interface {
	DeleteDeviceToken(ctx context.Context, userID, token string) error
}

// DispatchStore is the persistence seam for durable dispatch state;
// *Repository implements it on PostgreSQL.
type DispatchStore interface {
	// ExpireDueIntents terminally expires pending intents past push_expires_at.
	ExpireDueIntents(ctx context.Context, now time.Time, limit int) (int64, error)
	// ExpireIntent closes an expired intent while retaining any accepted outcome.
	ExpireIntent(ctx context.Context, id uuid.UUID, now time.Time) (DeliveryState, bool, error)
	// ClaimDueIntents leases due pending_attempt intents in bounded batches.
	ClaimDueIntents(ctx context.Context, now time.Time, limit int) ([]DispatchIntent, error)
	// HasDeviceAttempts reports whether any per-device attempt row exists yet.
	HasDeviceAttempts(ctx context.Context, notificationID uuid.UUID) (bool, error)
	// MarkPushAttemptStarted retains the first preference verdict across token deletion.
	MarkPushAttemptStarted(ctx context.Context, notificationID uuid.UUID) error
	// LoadDispatchGates resolves the current type preference, quiet hours, and language.
	LoadDispatchGates(ctx context.Context, userID uuid.UUID, eventType EventType) (DispatchGates, error)
	// ListDueDeviceTargets returns registered devices whose attempt is due.
	ListDueDeviceTargets(ctx context.Context, notificationID, userID uuid.UUID, now time.Time) ([]DeviceTarget, error)
	// SuppressIntent terminally suppresses the occurrence and its device rows;
	// it reports whether the row actually transitioned (false when already
	// terminal), so metrics count only real suppressions.
	SuppressIntent(ctx context.Context, notificationID, userID uuid.UUID, state DeliveryState) (bool, error)
	// RecordAccepted marks one device attempt provider-accepted.
	RecordAccepted(ctx context.Context, notificationID, deviceTokenID uuid.UUID) error
	// RecordRetry reschedules one failed attempt, or parks it when exhausted.
	RecordRetry(ctx context.Context, notificationID, deviceTokenID uuid.UUID, nextAttemptAt time.Time, errorClass string, exhausted bool) error
	// SettleNotification recomputes the aggregate notification delivery state
	// from its per-device attempt rows and returns it.
	SettleNotification(ctx context.Context, notificationID uuid.UUID) (DeliveryState, error)
}

// Dispatcher projects durable notification intents to FCM with at most five
// attempts per device, jittered exponential backoff, terminal suppression and
// expiry states, invalid-token deletion, and a parking metric/log signal. It
// only processes rows already persisted by the creation path (persist-then-
// deliver) and never changes history, unread state, or source truth.
type Dispatcher struct {
	store   DispatchStore
	sender  PushSender
	remover DeviceTokenRemover
	metrics *NotificationMetrics
	now     func() time.Time
	jitter  func(time.Duration) time.Duration

	// EligibilityRecheck is an optional volatile-source gate: when claimed,
	// session reminders, circle invitations, chat messages, grades, and excuses (among
	// others; see rechecksEligibility) are rechecked against their source on every
	// attempt before the gates are evaluated and again before each device, so a cancellation, removal, or
	// supersession arriving between backoff attempts still suppresses the
	// occurrence. Returning false suppresses the intent terminally with
	// DeliveryExpired; an error leaves the intent for a later retry while
	// remaining intents continue. All other types dispatch unchanged while the
	// seam is nil or set.
	EligibilityRecheck func(ctx context.Context, intent DispatchIntent) (bool, error)
	// QueueWake retries held queue prompts after transient registration checks.
	QueueWake func(context.Context) error
}

// NewDispatcher constructs a dispatcher. now and jitter are injected to keep
// retry behavior deterministic in tests; nil selects the wall clock and the
// bounded ±10% default jitter.
func NewDispatcher(store DispatchStore, sender PushSender, remover DeviceTokenRemover, notificationMetrics *NotificationMetrics, now func() time.Time, jitter func(time.Duration) time.Duration) *Dispatcher {
	if now == nil {
		now = time.Now
	}
	if jitter == nil {
		jitter = defaultDispatchJitter
	}
	return &Dispatcher{store: store, sender: sender, remover: remover, metrics: notificationMetrics, now: now, jitter: jitter}
}

// DispatchDue expires stale intents, then claims and dispatches one bounded
// batch. Individual failures are returned after the remaining intents are tried.
func (d *Dispatcher) DispatchDue(ctx context.Context, limit int) error {
	if d.store == nil || d.sender == nil || d.remover == nil {
		return errors.New("notifications dispatcher requires store, sender, and token remover")
	}
	if limit < 1 {
		limit = DefaultDispatchLimit
	}
	now := d.now().UTC()
	expired, err := d.store.ExpireDueIntents(ctx, now, limit)
	if err != nil {
		return fmt.Errorf("expire due notification intents: %w", err)
	}
	d.metrics.RecordDispatchBatch(DispatchExpired, expired)
	var errs []error
	if d.QueueWake != nil {
		if err := d.QueueWake(ctx); err != nil {
			errs = append(errs, fmt.Errorf("wake queue intents: %w", err))
		}
	}
	for i := 0; i < limit; i++ {
		if err := ctx.Err(); err != nil {
			return errors.Join(append(errs, err)...)
		}
		workCtx, cancel := context.WithTimeout(ctx, dispatchWorkTimeout)
		intents, err := d.store.ClaimDueIntents(workCtx, d.now().UTC(), 1)
		if err != nil {
			cancel()
			return errors.Join(append(errs, fmt.Errorf("claim due notification intents: %w", err))...)
		}
		if len(intents) == 0 {
			cancel()
			break
		}
		err = d.dispatchIntent(workCtx, intents[0])
		cancel()
		if err != nil {
			errs = append(errs, fmt.Errorf("dispatch notification %s: %w", intents[0].ID, err))
		}
	}
	return errors.Join(errs...)
}

// Run drives periodic dispatch until ctx is canceled. Per-cycle failures are
// tolerated: durable intent rows are reclaimed by the next cycle. Cycle
// failures are logged (no tokens or provider payloads); expected cancellation
// during shutdown is not.
func (d *Dispatcher) Run(ctx context.Context, limit int, interval time.Duration) error {
	if interval <= 0 {
		interval = DefaultDispatchInterval
	}
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		if err := d.DispatchDue(ctx, limit); err != nil && ctx.Err() == nil {
			slog.WarnContext(ctx, "notification dispatch cycle failed", "error", err)
		}
		select {
		case <-ctx.Done():
			return nil
		case <-ticker.C:
		}
	}
}

// rechecksEligibility reports whether a push of this type depends on its source
// still being eligible when it is sent. The circle-archive notice and the answer
// to an ownership request or a join request do not: they report something that
// already happened.
func rechecksEligibility(eventType EventType) bool {
	switch eventType {
	case EventQueueNextSoon, EventQueueYourTurn, EventGradePosted, EventSessionReminder, EventSessionStarted, EventSessionEnded,
		EventCircleInvitation, EventStudentJoinedCircle, EventGroupMessage, EventPrivateMessage,
		EventExcuseRequested, EventExcuseDecided, EventOwnershipTransferRequested, EventCircleJoinRequested:
		return true
	default:
		return false
	}
}

// dispatchIntent applies the source-eligibility and first-attempt gates,
// sends to due devices, and settles the aggregate state from per-device
// outcomes.
func (d *Dispatcher) dispatchIntent(ctx context.Context, intent DispatchIntent) error {
	if !d.now().Before(intent.PushExpiresAt) {
		return d.expireIntent(ctx, intent)
	}
	hasAttempts, err := d.store.HasDeviceAttempts(ctx, intent.ID)
	if err != nil {
		return fmt.Errorf("check notification device attempts: %w", err)
	}
	queuePrompt := intent.Type == EventQueueNextSoon || intent.Type == EventQueueYourTurn
	if queuePrompt && d.EligibilityRecheck == nil {
		return d.suppress(ctx, intent, DeliveryExpired)
	}
	// Volatile source eligibility is rechecked on
	// every claimed attempt before gates are evaluated, so a cancellation or
	// supersession arriving between backoff attempts still suppresses the
	// occurrence before its next stale send. Suppression is terminal and is
	// never replayed by later changes.
	recheck := d.EligibilityRecheck != nil && rechecksEligibility(intent.Type)
	if recheck {
		eligible, err := d.EligibilityRecheck(ctx, intent)
		if err != nil {
			return fmt.Errorf("recheck source eligibility: %w", err)
		}
		if !eligible {
			return d.suppress(ctx, intent, DeliveryExpired)
		}
	}
	if !hasAttempts {
		// First push attempt for this occurrence: current gates are evaluated
		// here; retries consume the preference verdict.
		gates, err := d.store.LoadDispatchGates(ctx, intent.UserID, intent.Type)
		if err != nil {
			return fmt.Errorf("load dispatch gates: %w", err)
		}
		if !intent.PreferenceOverride && !gates.PreferenceEnabled {
			return d.suppress(ctx, intent, DeliverySuppressedPreference)
		}
		quiet, err := IsQuietHours(gates.QuietHours, d.now())
		if err != nil {
			return fmt.Errorf("evaluate quiet hours: %w", err)
		}
		if quiet {
			return d.suppress(ctx, intent, DeliverySuppressedQuietHours)
		}
	}
	targets, err := d.store.ListDueDeviceTargets(ctx, intent.ID, intent.UserID, d.now().UTC())
	if err != nil {
		return fmt.Errorf("list due device targets: %w", err)
	}
	for _, target := range targets {
		if err := ctx.Err(); err != nil {
			return err
		}
		if !d.now().Before(intent.PushExpiresAt) {
			return d.expireIntent(ctx, intent)
		}
		gates, err := d.store.LoadDispatchGates(ctx, intent.UserID, intent.Type)
		if err != nil {
			return fmt.Errorf("load dispatch gates: %w", err)
		}
		quiet, err := IsQuietHours(gates.QuietHours, d.now())
		if err != nil {
			return fmt.Errorf("evaluate quiet hours: %w", err)
		}
		if quiet {
			return d.suppress(ctx, intent, DeliverySuppressedQuietHours)
		}
		if recheck {
			eligible, err := d.EligibilityRecheck(ctx, intent)
			if err != nil {
				return fmt.Errorf("recheck source eligibility before device send: %w", err)
			}
			if !eligible {
				return d.suppress(ctx, intent, DeliveryExpired)
			}
		}
		if err := d.sendToDevice(ctx, intent, target, gates.Language); err != nil {
			return err
		}
	}
	if _, err := d.store.SettleNotification(ctx, intent.ID); err != nil {
		return fmt.Errorf("settle notification delivery state: %w", err)
	}
	return nil
}

func (d *Dispatcher) expireIntent(ctx context.Context, intent DispatchIntent) error {
	state, changed, err := d.store.ExpireIntent(ctx, intent.ID, d.now().UTC())
	if err != nil {
		return fmt.Errorf("expire notification intent: %w", err)
	}
	if changed && state == DeliveryExpired {
		d.metrics.RecordDispatch(DispatchExpired)
	}
	return nil
}

// suppress terminally marks the occurrence; history and unread state stay.
// The metric counts only rows that actually transitioned to the terminal
// suppression state.
func (d *Dispatcher) suppress(ctx context.Context, intent DispatchIntent, state DeliveryState) error {
	suppressed, err := d.store.SuppressIntent(ctx, intent.ID, intent.UserID, state)
	if err != nil {
		return fmt.Errorf("suppress notification intent: %w", err)
	}
	if !suppressed {
		return nil
	}
	switch state {
	case DeliverySuppressedPreference:
		d.metrics.RecordDispatch(DispatchSuppressedPreference)
	case DeliverySuppressedQuietHours:
		d.metrics.RecordDispatch(DispatchSuppressedQuietHours)
	default:
		// DeliveryExpired from the source-eligibility recheck.
		d.metrics.RecordDispatch(DispatchExpired)
	}
	return nil
}

// sendToDevice performs one bounded per-device attempt with the text in
// language, the recipient's profile language. Provider acceptance is
// recorded as acceptance only; invalid tokens are deleted through the F-001
// seam; transient failures reschedule or park at the five-attempt ceiling.
func (d *Dispatcher) sendToDevice(ctx context.Context, intent DispatchIntent, target DeviceTarget, language string) error {
	// The per-send context bounds the provider call; the parent ctx is what
	// detects shutdown cancellation below, so a send timeout takes the
	// transient retry path instead of aborting the batch.
	sendTimeout := min(pushSendTimeout, intent.PushExpiresAt.Sub(d.now()))
	sendCtx, cancelSend := context.WithTimeout(ctx, sendTimeout)
	title, body := localizedPushText(intent, language)
	sendErr := d.sender.Send(sendCtx, PushMessage{
		Token:          target.Token,
		Title:          title,
		Body:           body,
		NotificationID: intent.ID,
		Type:           intent.Type,
		SourceRef:      intent.SourceRef,
	})
	cancelSend()
	if sendErr == nil {
		outcomeCtx, cancelOutcome := context.WithTimeout(context.WithoutCancel(ctx), pushSendTimeout)
		err := d.store.RecordAccepted(outcomeCtx, intent.ID, target.DeviceTokenID)
		cancelOutcome()
		if err != nil {
			return fmt.Errorf("record accepted device attempt: %w", err)
		}
		d.metrics.RecordDispatch(DispatchAccepted)
		return nil
	}
	if errors.Is(sendErr, ErrInvalidDeviceToken) {
		outcomeCtx, cancelOutcome := context.WithTimeout(context.WithoutCancel(ctx), pushSendTimeout)
		defer cancelOutcome()
		if err := d.store.MarkPushAttemptStarted(outcomeCtx, intent.ID); err != nil {
			return fmt.Errorf("mark invalid-token attempt: %w", err)
		}
		if err := d.remover.DeleteDeviceToken(outcomeCtx, intent.UserID.String(), target.Token); err != nil {
			return fmt.Errorf("delete invalid device token: %w", err)
		}
		d.metrics.RecordDispatch(DispatchInvalidToken)
		slog.WarnContext(ctx, "deleted unregistered device token",
			"notification_id", intent.ID, "device_token_id", target.DeviceTokenID)
		return nil
	}
	if ctx.Err() != nil {
		return fmt.Errorf("dispatch canceled: %w", sendErr)
	}
	attempts := target.AttemptCount + 1
	exhausted := attempts >= MaxPushAttempts
	nextAttemptAt := d.now().UTC().Add(PushRetryDelay(attempts, d.jitter))
	if err := d.store.RecordRetry(ctx, intent.ID, target.DeviceTokenID, nextAttemptAt, ClassifySendError(sendErr), exhausted); err != nil {
		return fmt.Errorf("record failed device attempt: %w", err)
	}
	if exhausted {
		d.metrics.RecordDispatch(DispatchParked)
		slog.WarnContext(ctx, "notification device attempt exhausted; parked",
			"notification_id", intent.ID, "device_token_id", target.DeviceTokenID)
		return nil
	}
	d.metrics.RecordDispatch(DispatchRetried)
	return nil
}

// PushRetryDelay computes the jittered exponential backoff after the failed
// attempt n (1-based): 1/2/4/8/16 seconds, capped at 30 seconds.
func PushRetryDelay(attempt int, jitter func(time.Duration) time.Duration) time.Duration {
	if attempt < 1 {
		attempt = 1
	}
	delay := time.Duration(1) << (attempt - 1) * time.Second
	if jitter != nil {
		delay = jitter(delay)
	}
	if delay < 0 {
		delay = 0
	}
	if delay > maxPushRetryDelay {
		delay = maxPushRetryDelay
	}
	return delay
}

// ClassifySendError maps a provider failure to a safe bounded error class;
// raw provider messages are never persisted or logged.
func ClassifySendError(err error) string {
	if errors.Is(err, ErrInvalidDeviceToken) {
		return ErrorClassInvalidToken
	}
	return ErrorClassTransientProvider
}

// defaultDispatchJitter applies bounded ±10% jitter to avoid synchronized
// retry bursts while preserving the configured exponential schedule.
func defaultDispatchJitter(delay time.Duration) time.Duration {
	if delay <= 0 {
		return 0
	}
	delta := delay / 10
	if delta == 0 {
		return delay
	}
	return delay - delta + time.Duration(rand.Int63n(int64(2*delta)+1))
}
