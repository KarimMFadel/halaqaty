package notifications_test

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

// The F-001 auth session repository satisfies the narrow invalid-token seam.
var _ notifications.DeviceTokenRemover = (*auth.SessionRepository)(nil)

type recordedRetry struct {
	notificationID uuid.UUID
	deviceTokenID  uuid.UUID
	nextAttemptAt  time.Time
	errorClass     string
	exhausted      bool
}

type recordedRemoval struct {
	userID string
	token  string
}

type fakeDispatchStore struct {
	claimIndex    int
	intents       []notifications.DispatchIntent
	expired       int64
	hasAttempts   bool
	gates         notifications.DispatchGates
	gatesErr      error
	targets       []notifications.DeviceTarget
	suppressed    []notifications.DeliveryState
	accepted      []uuid.UUID
	retries       []recordedRetry
	settled       []uuid.UUID
	settleState   notifications.DeliveryState
	claimable     bool
	suppressCalls int
	failAttemptID uuid.UUID
	attemptErr    error
	markerErr     error
	// alreadyTerminal simulates a guarded suppression that matched zero rows.
	alreadyTerminal bool
}

func (s *fakeDispatchStore) ExpireDueIntents(_ context.Context, _ time.Time, _ int) (int64, error) {
	s.claimIndex = 0
	return s.expired, nil
}

func (s *fakeDispatchStore) ExpireIntent(_ context.Context, id uuid.UUID, _ time.Time) (notifications.DeliveryState, bool, error) {
	s.settled = append(s.settled, id)
	if len(s.accepted) > 0 {
		return notifications.DeliveryAccepted, true, nil
	}
	return notifications.DeliveryExpired, true, nil
}
func (s *fakeDispatchStore) ClaimDueIntents(_ context.Context, _ time.Time, limit int) ([]notifications.DispatchIntent, error) {
	if !s.claimable {
		return nil, nil
	}
	if s.claimIndex >= len(s.intents) {
		return nil, nil
	}
	end := min(s.claimIndex+limit, len(s.intents))
	intents := s.intents[s.claimIndex:end]
	s.claimIndex = end
	return intents, nil
}

func (s *fakeDispatchStore) HasDeviceAttempts(_ context.Context, id uuid.UUID) (bool, error) {
	if id == s.failAttemptID && s.attemptErr != nil {
		return false, s.attemptErr
	}
	return s.hasAttempts, nil
}

func (s *fakeDispatchStore) MarkPushAttemptStarted(_ context.Context, _ uuid.UUID) error {
	if s.markerErr != nil {
		return s.markerErr
	}
	s.hasAttempts = true
	return nil
}

func TestAcceptedPushDoesNotDependOnInvalidTokenMarker(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, gates: notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Timezone: "UTC"}}, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "token"}}, markerErr: errors.New("marker unavailable")}
	d := newTestDispatcher(store, &fakePushSender{}, &fakeTokenRemover{}, nil, time.Now())
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(store.accepted) != 1 {
		t.Fatalf("accepted=%d", len(store.accepted))
	}
}

func (s *fakeDispatchStore) LoadDispatchGates(_ context.Context, _ uuid.UUID, _ notifications.EventType) (notifications.DispatchGates, error) {
	return s.gates, s.gatesErr
}

func (s *fakeDispatchStore) ListDueDeviceTargets(_ context.Context, _, _ uuid.UUID, _ time.Time) ([]notifications.DeviceTarget, error) {
	return s.targets, nil
}

func (s *fakeDispatchStore) SuppressIntent(_ context.Context, _, _ uuid.UUID, state notifications.DeliveryState) (bool, error) {
	s.suppressCalls++
	s.suppressed = append(s.suppressed, state)
	s.claimable = false // terminal suppression removes the intent from future claims
	return !s.alreadyTerminal, nil
}

func (s *fakeDispatchStore) RecordAccepted(_ context.Context, _, deviceTokenID uuid.UUID) error {
	s.hasAttempts = true
	s.accepted = append(s.accepted, deviceTokenID)
	return nil
}

func (s *fakeDispatchStore) RecordRetry(_ context.Context, notificationID, deviceTokenID uuid.UUID, nextAttemptAt time.Time, errorClass string, exhausted bool) error {
	s.hasAttempts = true
	s.retries = append(s.retries, recordedRetry{notificationID, deviceTokenID, nextAttemptAt, errorClass, exhausted})
	return nil
}

func (s *fakeDispatchStore) SettleNotification(_ context.Context, notificationID uuid.UUID) (notifications.DeliveryState, error) {
	s.settled = append(s.settled, notificationID)
	return s.settleState, nil
}

type fakePushSender struct {
	err  error
	sent []notifications.PushMessage
	hook func(message notifications.PushMessage) error
}

func (s *fakePushSender) Send(_ context.Context, message notifications.PushMessage) error {
	s.sent = append(s.sent, message)
	if s.hook != nil {
		return s.hook(message)
	}
	return s.err
}

type fakeTokenRemover struct {
	removed []recordedRemoval
}

func (r *fakeTokenRemover) DeleteDeviceToken(_ context.Context, userID, token string) error {
	r.removed = append(r.removed, recordedRemoval{userID, token})
	return nil
}

func testIntent() notifications.DispatchIntent {
	return notifications.DispatchIntent{
		PushExpiresAt: time.Now().Add(365 * 24 * time.Hour),
		ID:            uuid.New(),
		UserID:        uuid.New(),
		Type:          notifications.EventGroupMessage,
		SourceRef:     notifications.SourceRef{Type: notifications.SourceMessage, ID: uuid.New()},
		Title:         "New message",
		Body:          "Open the app to view it",
	}
}

func newTestDispatcher(store *fakeDispatchStore, sender *fakePushSender, remover *fakeTokenRemover, metrics *notifications.NotificationMetrics, now time.Time) *notifications.Dispatcher {
	return notifications.NewDispatcher(store, sender, remover, metrics,
		func() time.Time { return now },
		func(d time.Duration) time.Duration { return d }, // identity jitter
	)
}

func TestPushRetryDelayIsExponentialJitteredAndCapped(t *testing.T) {
	identity := func(d time.Duration) time.Duration { return d }
	for attempt, want := range map[int]time.Duration{1: time.Second, 2: 2 * time.Second, 3: 4 * time.Second, 4: 8 * time.Second, 5: 16 * time.Second} {
		if got := notifications.PushRetryDelay(attempt, identity); got != want {
			t.Errorf("PushRetryDelay(%d)=%s, want %s", attempt, got, want)
		}
	}
	if got := notifications.PushRetryDelay(12, identity); got != 30*time.Second {
		t.Errorf("PushRetryDelay(12)=%s, want 30s cap", got)
	}
	if got := notifications.PushRetryDelay(1, func(time.Duration) time.Duration { return -time.Second }); got != 0 {
		t.Errorf("negative jitter delay=%s, want clamped 0", got)
	}
	if got := notifications.PushRetryDelay(0, identity); got != time.Second {
		t.Errorf("PushRetryDelay(0)=%s, want first-attempt floor 1s", got)
	}
}

func TestClassifySendErrorIsSafeAndBounded(t *testing.T) {
	wrapped := fmt.Errorf("fcm send: %w", notifications.ErrInvalidDeviceToken)
	if got := notifications.ClassifySendError(wrapped); got != notifications.ErrorClassInvalidToken {
		t.Errorf("invalid token class=%q, want %q", got, notifications.ErrorClassInvalidToken)
	}
	if got := notifications.ClassifySendError(errors.New("provider exploded with sensitive detail")); got != notifications.ErrorClassTransientProvider {
		t.Errorf("transient class=%q, want %q", got, notifications.ErrorClassTransientProvider)
	}
}

func TestDispatchSuppressesPreferenceOffAtFirstAttempt(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: false,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedPreference {
		t.Fatalf("suppressed=%v, want one suppressed_preference", store.suppressed)
	}
	if len(sender.sent) != 0 {
		t.Fatalf("sender called %d times, want 0 for suppressed intent", len(sender.sent))
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchSuppressedPreference]; got != 1 {
		t.Fatalf("suppressed-preference metric=%d, want 1", got)
	}
}

func TestDispatchPreferenceReEnableDoesNotReplayOccurrence(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: false,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	// The user re-enables the type after the occurrence was suppressed.
	store.gates.PreferenceEnabled = true
	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 0 {
		t.Fatalf("sender called %d times after re-enable, want 0 (terminal suppression)", len(sender.sent))
	}
	if store.suppressCalls != 1 {
		t.Fatalf("suppress calls=%d, want exactly 1", store.suppressCalls)
	}
}

func TestDispatchQuietHoursSuppressesIncludingPreferenceOverride(t *testing.T) {
	intent := testIntent()
	intent.PreferenceOverride = true // account-closure notice bypasses preference, not quiet hours
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: true, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	metrics := &notifications.NotificationMetrics{}
	now := time.Date(2026, 10, 20, 23, 30, 0, 0, time.UTC)
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, now)

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedQuietHours {
		t.Fatalf("suppressed=%v, want one suppressed_quiet_hours", store.suppressed)
	}
	if len(sender.sent) != 0 {
		t.Fatalf("sender called during quiet hours")
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchSuppressedQuietHours]; got != 1 {
		t.Fatalf("suppressed-quiet-hours metric=%d, want 1", got)
	}
}

func TestDispatchPreferenceOverrideBypassesPreferenceGateOnly(t *testing.T) {
	intent := testIntent()
	intent.PreferenceOverride = true
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: false, // ignored for override rows
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token"}},
		settleState: notifications.DeliveryAccepted,
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || sender.sent[0].Token != "raw-token" {
		t.Fatalf("sent=%v, want one send to the device", sender.sent)
	}
	if len(store.accepted) != 1 || store.accepted[0] != tokenID {
		t.Fatalf("accepted=%v, want the device attempt accepted", store.accepted)
	}
}

func TestDispatchRetryDoesNotRecheckPreference(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		hasAttempts: true, // retry cycle: gates were evaluated at the first attempt
		gates:       notifications.DispatchGates{PreferenceEnabled: false, QuietHours: notifications.QuietHours{Enabled: false}},
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token", AttemptCount: 1}},
		settleState: notifications.DeliveryAccepted,
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent=%d, want retry send despite changed preference", len(sender.sent))
	}
}

func TestDispatchOrdinaryRetryStopsAtQuietHours(t *testing.T) {
	intent := testIntent()
	now := time.Date(2026, 10, 20, 21, 59, 59, 0, time.UTC)
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates:   notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Enabled: true, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"}},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "device"}},
	}
	sender := &fakePushSender{err: errors.New("provider unavailable")}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, func() time.Time { return now }, func(delay time.Duration) time.Duration { return delay })
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	store.hasAttempts = true
	now = now.Add(2 * time.Second)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	now = now.Add(10 * time.Hour)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || len(store.retries) != 1 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedQuietHours {
		t.Fatalf("sent=%d retries=%d suppressed=%v, want one failed send and terminal quiet-hours suppression", len(sender.sent), len(store.retries), store.suppressed)
	}
}

func TestDispatchOrdinaryChecksQuietHoursBetweenDevices(t *testing.T) {
	intent := testIntent()
	now := time.Date(2026, 10, 20, 21, 59, 59, 0, time.UTC)
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates:   notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Enabled: true, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"}},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "first"}, {DeviceTokenID: uuid.New(), Token: "second"}},
	}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { now = now.Add(2 * time.Second); return nil }}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, func() time.Time { return now }, func(delay time.Duration) time.Duration { return delay })
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || len(store.accepted) != 1 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedQuietHours {
		t.Fatalf("sent=%d accepted=%d suppressed=%v, want first accepted and remaining suppressed", len(sender.sent), len(store.accepted), store.suppressed)
	}
}

func TestDispatchOverrideRetryStopsAtQuietHours(t *testing.T) {
	intent := testIntent()
	intent.PreferenceOverride = true
	now := time.Date(2026, 10, 20, 21, 59, 59, 0, time.UTC)
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates:   notifications.DispatchGates{QuietHours: notifications.QuietHours{Enabled: true, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"}},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "device"}},
	}
	sender := &fakePushSender{err: errors.New("provider unavailable")}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, func() time.Time { return now }, func(delay time.Duration) time.Duration { return delay })
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	store.hasAttempts = true
	now = now.Add(2 * time.Second)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	now = now.Add(10 * time.Hour)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || len(store.retries) != 1 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedQuietHours {
		t.Fatalf("sent=%d retries=%d suppressed=%v, want one failed send and terminal quiet-hours suppression", len(sender.sent), len(store.retries), store.suppressed)
	}
}

func TestDispatchOverrideChecksQuietHoursBetweenDevices(t *testing.T) {
	intent := testIntent()
	intent.PreferenceOverride = true
	now := time.Date(2026, 10, 20, 21, 59, 59, 0, time.UTC)
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{intent}, claimable: true,
		gates:   notifications.DispatchGates{QuietHours: notifications.QuietHours{Enabled: true, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"}},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "first"}, {DeviceTokenID: uuid.New(), Token: "second"}},
	}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { now = now.Add(2 * time.Second); return nil }}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, func() time.Time { return now }, func(delay time.Duration) time.Duration { return delay })
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || len(store.accepted) != 1 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedQuietHours {
		t.Fatalf("sent=%d accepted=%d suppressed=%v, want first accepted and remaining suppressed", len(sender.sent), len(store.accepted), store.suppressed)
	}
}

func TestDispatchTransientFailureSchedulesJitteredBackoff(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	now := time.Date(2026, 10, 20, 12, 0, 0, 0, time.UTC)
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		hasAttempts: true,
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token", AttemptCount: 1}},
		settleState: notifications.DeliveryPendingAttempt,
	}
	sender := &fakePushSender{err: errors.New("fcm unavailable")}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, now)

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.retries) != 1 {
		t.Fatalf("retries=%v, want one scheduled retry", store.retries)
	}
	retry := store.retries[0]
	// Second failed attempt backs off 2s with identity jitter.
	if !retry.nextAttemptAt.Equal(now.Add(2 * time.Second)) {
		t.Fatalf("next_attempt_at=%s, want %s", retry.nextAttemptAt, now.Add(2*time.Second))
	}
	if retry.errorClass != notifications.ErrorClassTransientProvider || retry.exhausted {
		t.Fatalf("retry=(%q, exhausted=%t), want transient and not exhausted", retry.errorClass, retry.exhausted)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchRetried]; got != 1 {
		t.Fatalf("retried metric=%d, want 1", got)
	}
	if len(store.settled) != 1 {
		t.Fatalf("settle calls=%d, want 1", len(store.settled))
	}
}

func TestDispatchFifthFailureParksWithMetric(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		hasAttempts: true,
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token", AttemptCount: notifications.MaxPushAttempts - 1}},
		settleState: notifications.DeliveryExhausted,
	}
	sender := &fakePushSender{err: errors.New("fcm unavailable")}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.retries) != 1 || !store.retries[0].exhausted {
		t.Fatalf("retries=%v, want one exhausted (parked) record", store.retries)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchParked]; got != 1 {
		t.Fatalf("parked metric=%d, want 1", got)
	}
}

func TestDispatchInvalidTokenDeletesThroughRemoverSeam(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		hasAttempts: true,
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "stale-token"}},
		settleState: notifications.DeliveryPendingNoDevice,
	}
	sender := &fakePushSender{err: notifications.ErrInvalidDeviceToken}
	remover := &fakeTokenRemover{}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, remover, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(remover.removed) != 1 || remover.removed[0].userID != intent.UserID.String() || remover.removed[0].token != "stale-token" {
		t.Fatalf("removed=%v, want the stale token deleted for the owner", remover.removed)
	}
	if len(store.retries) != 0 {
		t.Fatalf("retries=%v, want no retry for an invalid token", store.retries)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchInvalidToken]; got != 1 {
		t.Fatalf("invalid-token metric=%d, want 1", got)
	}
}

func TestDispatchWithoutDevicesSettlesBackToPendingNoDevice(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
		targets:     nil, // token detached after wake-up
		settleState: notifications.DeliveryPendingNoDevice,
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 0 {
		t.Fatalf("sender called without devices")
	}
	if len(store.settled) != 1 || store.settleState != notifications.DeliveryPendingNoDevice {
		t.Fatalf("settled=%v state=%q, want pending_no_device hold", store.settled, store.settleState)
	}
}

func TestDispatchDueSweepsExpiredIntents(t *testing.T) {
	store := &fakeDispatchStore{expired: 3}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, &fakePushSender{}, &fakeTokenRemover{}, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchExpired]; got != 3 {
		t.Fatalf("expired metric=%d, want 3", got)
	}
}

func TestDispatchAcceptedRecordsProviderAcceptanceOnly(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		gates:       notifications.DispatchGates{Language: "en"},
		hasAttempts: true,
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token"}},
		settleState: notifications.DeliveryAccepted,
	}
	sender := &fakePushSender{}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.accepted) != 1 {
		t.Fatalf("accepted=%v, want one accepted attempt", store.accepted)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchAccepted]; got != 1 {
		t.Fatalf("accepted metric=%d, want 1", got)
	}
	message := sender.sent[0]
	if message.Title != intent.Title || message.Body != intent.Body || message.NotificationID != intent.ID ||
		message.Type != intent.Type || message.SourceRef != intent.SourceRef {
		t.Fatalf("push message=%+v, want generic projection with typed source reference", message)
	}
}

func TestDispatchSuppressionMetricCountsOnlyRealTransitions(t *testing.T) {
	intent := testIntent()
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: false,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
		alreadyTerminal: true, // guarded UPDATE matched zero rows (lost a race)
	}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, &fakePushSender{}, &fakeTokenRemover{}, metrics, time.Now())

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(store.suppressed) != 1 {
		t.Fatalf("suppressed=%v, want the suppression attempt recorded", store.suppressed)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchSuppressedPreference]; got != 0 {
		t.Fatalf("suppressed-preference metric=%d, want 0 for a no-op guarded update", got)
	}
}

// wedgedPushSender blocks until its context is canceled, simulating a stuck
// provider call that only the per-send timeout can cut short.
type wedgedPushSender struct{}

func (wedgedPushSender) Send(ctx context.Context, _ notifications.PushMessage) error {
	<-ctx.Done()
	return ctx.Err()
}

// The bounded per-send context turns a wedged provider call into a transient
// failure: the attempt is rescheduled through the normal retry path and the
// batch completes instead of stalling.
func TestDispatchSendTimeoutSchedulesTransientRetry(t *testing.T) {
	intent := testIntent()
	tokenID := uuid.New()
	store := &fakeDispatchStore{
		intents:     []notifications.DispatchIntent{intent},
		claimable:   true,
		hasAttempts: true,
		targets:     []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "wedged-token", AttemptCount: 1}},
		settleState: notifications.DeliveryPendingAttempt,
	}
	metrics := &notifications.NotificationMetrics{}
	d := notifications.NewDispatcher(store, wedgedPushSender{}, &fakeTokenRemover{}, metrics,
		func() time.Time { return time.Now() }, func(d time.Duration) time.Duration { return d })

	started := time.Now()
	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatalf("DispatchDue: %v", err)
	}
	// Completion is only possible because the per-send timeout fired: the
	// wedged sender never returns on its own.
	if elapsed := time.Since(started); elapsed > 30*time.Second {
		t.Fatalf("batch took %s, want the send cut short by the per-send timeout", elapsed)
	}
	if len(store.retries) != 1 {
		t.Fatalf("retries=%v, want one rescheduled attempt after the send timeout", store.retries)
	}
	if store.retries[0].errorClass != notifications.ErrorClassTransientProvider || store.retries[0].exhausted {
		t.Fatalf("retry=(%q, exhausted=%t), want transient and not exhausted",
			store.retries[0].errorClass, store.retries[0].exhausted)
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchRetried]; got != 1 {
		t.Fatalf("retried metric=%d, want 1", got)
	}
}

// recheckSeam records every invocation and can fail on demand, so tests can
// exercise the F-006 dispatch-time eligibility recheck wiring.
type recheckSeam struct {
	calls     []notifications.DispatchIntent
	resultErr error
	eligible  bool
}

func (s *recheckSeam) recheck(_ context.Context, intent notifications.DispatchIntent) (bool, error) {
	s.calls = append(s.calls, intent)
	if s.resultErr != nil {
		return false, s.resultErr
	}
	return s.eligible, nil
}

// The F-006 eligibility recheck runs immediately before the first-attempt
// gates: an ineligible stale reminder is suppressed terminally with the
// expired state, no push is sent, and history/unread stay untouched.
func TestDispatchReminderRecheckSuppressesIneligibleSource(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventSessionReminder
	intent.SourceEventID = "session.reminder:1b290a97-8f20-4376-a0e2-d7ca4f05b29a:2026-10-24:1:60"
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gatesErr:  errors.New("gates must not load after a recheck suppression"),
	}
	sender := &fakePushSender{}
	seam := &recheckSeam{eligible: false}
	metrics := &notifications.NotificationMetrics{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, metrics, time.Now())
	d.EligibilityRecheck = seam.recheck

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(seam.calls) != 1 || seam.calls[0].SourceEventID != intent.SourceEventID {
		t.Fatalf("recheck calls=%v, want exactly the reminder intent", seam.calls)
	}
	if len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliveryExpired {
		t.Fatalf("suppressed=%v, want one terminal DeliveryExpired suppression", store.suppressed)
	}
	if len(sender.sent) != 0 {
		t.Fatalf("sender called %d times for an ineligible stale reminder", len(sender.sent))
	}
	if got := metrics.Summary().Outcomes[notifications.DispatchExpired]; got != 1 {
		t.Fatalf("expired metric=%d, want 1", got)
	}
}

// The recheck seam applies on every claimed reminder lease, not just the
// first attempt: a cancellation between two bounded backoff attempts still
// suppresses the occurrence before its next stale send.
func TestDispatchReminderRecheckRunsOnRetryClaims(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventSessionReminder
	intent.SourceEventID = "session.reminder:1b290a97-8f20-4376-a0e2-d7ca4f05b29a:2026-10-24:1:60"
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	store.targets = []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "raw-token"}}
	store.settleState = notifications.DeliveryPendingNoDevice
	// Already one pending attempt: the claim must still recheck eligibility.
	store.hasAttempts = true
	seam := &recheckSeam{eligible: false}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	d.EligibilityRecheck = seam.recheck

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(seam.calls) != 1 {
		t.Fatalf("recheck calls=%d, want 1 on a retry claim", len(seam.calls))
	}
	if len(sender.sent) != 0 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliveryExpired {
		t.Fatalf("sent=%d suppressed=%v, want a terminal expiry suppression on the retry claim", len(sender.sent), store.suppressed)
	}
}

// A recheck seam failure is transient: the next cycle retries and the intent
// must not be terminally suppressed.
func TestDispatchReminderRecheckErrorRetriesNextCycle(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventSessionReminder
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	tokenID := uuid.New()
	store.targets = []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token"}}
	store.settleState = notifications.DeliveryAccepted
	seam := &recheckSeam{resultErr: errors.New("scheduling load failed")}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	d.EligibilityRecheck = seam.recheck

	if err := d.DispatchDue(context.Background(), 10); err == nil {
		t.Fatal("recheck error must be returned")
	}
	if len(store.suppressed) != 0 || len(sender.sent) != 0 {
		t.Fatalf("suppressed=%v sent=%v, want a transient rejection with no side effects", store.suppressed, sender.sent)
	}
	// Next cycle: the seam recovers and the occurrence dispatches.
	seam.resultErr = nil
	seam.eligible = true
	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent=%d, want the retry cycle to deliver", len(sender.sent))
	}
	if len(store.suppressed) != 0 {
		t.Fatalf("suppressed=%v, want no terminal suppression after recovery", store.suppressed)
	}
}

// A grade push is rechecked on every attempt, including retries: a student
// removed after grading gets no push, and a failed lookup is retried.
func TestDispatchGradeRecheckSuppressesOrRetries(t *testing.T) {
	for _, tc := range []struct {
		name           string
		seam           recheckSeam
		hasAttempts    bool
		wantErr        bool
		wantSuppressed int
		wantSent       int
		eventType      notifications.EventType
	}{
		{name: "ineligible", seam: recheckSeam{}, wantSuppressed: 1},
		{name: "ineligible on retry", seam: recheckSeam{}, hasAttempts: true, wantSuppressed: 1},
		{name: "failed lookup", seam: recheckSeam{resultErr: errors.New("database unavailable")}, wantErr: true},
		{name: "eligible", seam: recheckSeam{eligible: true}, wantSent: 1},
		{name: "ineligible excuse request", eventType: notifications.EventExcuseRequested, wantSuppressed: 1},
		{name: "ineligible excuse decision", eventType: notifications.EventExcuseDecided, wantSuppressed: 1},
	} {
		t.Run(tc.name, func(t *testing.T) {
			intent := testIntent()
			intent.Type = notifications.EventGradePosted
			if tc.eventType != "" {
				intent.Type = tc.eventType
			}
			store := &fakeDispatchStore{
				intents:     []notifications.DispatchIntent{intent},
				claimable:   true,
				hasAttempts: tc.hasAttempts,
				gates: notifications.DispatchGates{
					PreferenceEnabled: true,
					QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
				},
				targets:     []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "raw-token"}},
				settleState: notifications.DeliveryAccepted,
			}
			sender := &fakePushSender{}
			d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
			d.EligibilityRecheck = tc.seam.recheck
			if err := d.DispatchDue(context.Background(), 10); (err != nil) != tc.wantErr {
				t.Fatalf("dispatch error = %v, want error %v", err, tc.wantErr)
			}
			if len(store.suppressed) != tc.wantSuppressed || len(sender.sent) != tc.wantSent {
				t.Fatalf("suppressed=%v sent=%d, want %d suppressed and %d sent", store.suppressed, len(sender.sent), tc.wantSuppressed, tc.wantSent)
			}
		})
	}
}

// Other event types and an unset seam keep their previous dispatch behavior.
func TestDispatchRecheckSkipsOtherTypesAndAllowsNilSeam(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventCircleArchived
	store := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{intent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
	}
	sender := &fakePushSender{}
	tokenID := uuid.New()
	store.targets = []notifications.DeviceTarget{{DeviceTokenID: tokenID, Token: "raw-token"}}
	store.settleState = notifications.DeliveryAccepted
	seam := &recheckSeam{eligible: false}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	d.EligibilityRecheck = seam.recheck

	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(seam.calls) != 0 {
		t.Fatalf("other intents must not reach the recheck seam: %v", seam.calls)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent=%d, want the archive notification dispatched unchanged", len(sender.sent))
	}

	// Nil seam: a session reminder still dispatches through the plain gates.
	reminderIntent := testIntent()
	reminderIntent.Type = notifications.EventSessionReminder
	store2 := &fakeDispatchStore{
		intents:   []notifications.DispatchIntent{reminderIntent},
		claimable: true,
		gates: notifications.DispatchGates{
			PreferenceEnabled: true,
			QuietHours:        notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"},
		},
		targets:     []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "raw-token"}},
		settleState: notifications.DeliveryAccepted,
	}
	d2 := newTestDispatcher(store2, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	if err := d2.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 2 {
		t.Fatalf("sent=%d, want the nil-seam reminder delivered", len(sender.sent))
	}
}

func TestDispatchDueContinuesAfterOneIntentFails(t *testing.T) {
	first := testIntent()
	second := testIntent()
	failure := errors.New("source unavailable")
	store := &fakeDispatchStore{
		intents: []notifications.DispatchIntent{first, second}, claimable: true, failAttemptID: first.ID, attemptErr: failure,
		gates:   notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Enabled: false, StartLocal: "22:00", EndLocal: "07:00", Timezone: "UTC"}},
		targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "fixture-token"}}, settleState: notifications.DeliveryAccepted,
	}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	if err := d.DispatchDue(context.Background(), 10); !errors.Is(err, failure) {
		t.Fatalf("error = %v, want source failure", err)
	}
	if len(sender.sent) != 1 || sender.sent[0].NotificationID != second.ID {
		t.Fatalf("sent = %v, want later intent", sender.sent)
	}
}

func TestDispatchInvitationRecheckSuppressesRetry(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventCircleInvitation
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, hasAttempts: true}
	sender := &fakePushSender{}
	seam := &recheckSeam{eligible: false}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, &notifications.NotificationMetrics{}, time.Now())
	d.EligibilityRecheck = seam.recheck
	if err := d.DispatchDue(context.Background(), 10); err != nil {
		t.Fatal(err)
	}
	if len(seam.calls) != 1 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliveryExpired || len(sender.sent) != 0 {
		t.Fatalf("calls=%d suppressed=%v sent=%d; want recheck and expiry without send", len(seam.calls), store.suppressed, len(sender.sent))
	}
}

func TestDispatchDoesNotSendNextDeviceAfterPushExpiry(t *testing.T) {
	now := time.Now()
	intent := testIntent()
	intent.PushExpiresAt = now.Add(time.Second)
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, hasAttempts: true, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New()}, {DeviceTokenID: uuid.New()}}}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { now = now.Add(2 * time.Second); return nil }}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, nil, func() time.Time { return now }, nil)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent %d pushes, want one before expiry", len(sender.sent))
	}
}

func TestDispatchExpiryPreservesPriorDeviceAcceptance(t *testing.T) {
	now := time.Now()
	intent := testIntent()
	intent.PushExpiresAt = now.Add(time.Second)
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, hasAttempts: true, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New()}, {DeviceTokenID: uuid.New()}}}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { now = now.Add(2 * time.Second); return nil }}
	d := notifications.NewDispatcher(store, sender, &fakeTokenRemover{}, nil, func() time.Time { return now }, nil)
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(store.settled) != 1 || len(store.suppressed) != 0 {
		t.Fatalf("settled=%d expired suppressions=%v; want acceptance preserved", len(store.settled), store.suppressed)
	}
}

func TestDispatchIneligibleSourcesAreNotSent(t *testing.T) {
	for _, eventType := range []notifications.EventType{notifications.EventGroupMessage, notifications.EventPrivateMessage, notifications.EventStudentJoinedCircle, notifications.EventSessionStarted, notifications.EventSessionEnded, notifications.EventExcuseRequested, notifications.EventExcuseDecided, notifications.EventOwnershipTransferRequested} {
		t.Run(string(eventType), func(t *testing.T) {
			intent := testIntent()
			intent.Type = eventType
			store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, hasAttempts: true, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New()}}}
			sender := &fakePushSender{}
			d := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
			d.EligibilityRecheck = func(context.Context, notifications.DispatchIntent) (bool, error) { return false, nil }
			if err := d.DispatchDue(context.Background(), 1); err != nil {
				t.Fatal(err)
			}
			if len(sender.sent) != 0 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliveryExpired {
				t.Fatalf("sent=%d suppressed=%v; want suppression without push", len(sender.sent), store.suppressed)
			}
		})
	}
}

// Every rechecked type is checked again before each device, so a removal or an
// archive between two devices stops the remaining sends.
func TestDispatchRechecksEachDeviceAndFailsClosed(t *testing.T) {
	for _, eventType := range []notifications.EventType{
		notifications.EventQueueNextSoon, notifications.EventQueueYourTurn, notifications.EventGradePosted,
		notifications.EventGroupMessage, notifications.EventPrivateMessage, notifications.EventCircleInvitation,
		notifications.EventStudentJoinedCircle, notifications.EventSessionStarted, notifications.EventSessionEnded,
		notifications.EventSessionReminder,
	} {
		t.Run(string(eventType), func(t *testing.T) {
			intent := testIntent()
			intent.Type = eventType
			first := uuid.New()
			store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, gates: notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Timezone: "UTC"}}, targets: []notifications.DeviceTarget{{DeviceTokenID: first, Token: "one"}, {DeviceTokenID: uuid.New(), Token: "two"}}}
			eligible := true
			sender := &fakePushSender{hook: func(notifications.PushMessage) error { eligible = false; return nil }}
			dispatcher := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
			calls := 0
			dispatcher.EligibilityRecheck = func(context.Context, notifications.DispatchIntent) (bool, error) { calls++; return eligible, nil }
			if err := dispatcher.DispatchDue(context.Background(), 1); err != nil {
				t.Fatal(err)
			}
			if len(sender.sent) != 1 || sender.sent[0].Token != "one" || calls != 3 || len(store.accepted) != 1 || store.accepted[0] != first || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliveryExpired {
				t.Fatalf("sent=%v checks=%d accepted=%v suppressed=%v", sender.sent, calls, store.accepted, store.suppressed)
			}
		})
	}
	intent := testIntent()
	intent.Type = notifications.EventQueueNextSoon
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true}
	sender := &fakePushSender{}
	dispatcher := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
	if err := dispatcher.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 0 || len(store.suppressed) != 1 {
		t.Fatalf("missing resolver: sent=%d suppressed=%v", len(sender.sent), store.suppressed)
	}
}

func TestQueueFinalGateErrorDoesNotFreezePreference(t *testing.T) {
	intent := testIntent()
	intent.Type = notifications.EventQueueNextSoon
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, gates: notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Timezone: "UTC"}}, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "token"}}}
	sender := &fakePushSender{}
	d := newTestDispatcher(store, sender, &fakeTokenRemover{}, nil, time.Now())
	calls := 0
	d.EligibilityRecheck = func(context.Context, notifications.DispatchIntent) (bool, error) {
		calls++
		if calls == 2 {
			return false, errors.New("transient gate failure")
		}
		return true, nil
	}
	if err := d.DispatchDue(context.Background(), 1); err == nil {
		t.Fatal("expected gate error")
	}
	store.gates.PreferenceEnabled = false
	if err := d.DispatchDue(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 0 || len(store.suppressed) != 1 || store.suppressed[0] != notifications.DeliverySuppressedPreference {
		t.Fatalf("sent=%d suppressed=%v", len(sender.sent), store.suppressed)
	}
}

func TestInvalidTokenResultRecordsAttemptAfterCancellation(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	intent := testIntent()
	store := &fakeDispatchStore{intents: []notifications.DispatchIntent{intent}, claimable: true, gates: notifications.DispatchGates{PreferenceEnabled: true, QuietHours: notifications.QuietHours{Timezone: "UTC"}}, targets: []notifications.DeviceTarget{{DeviceTokenID: uuid.New(), Token: "invalid"}}}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { cancel(); return notifications.ErrInvalidDeviceToken }}
	remover := &fakeTokenRemover{}
	d := newTestDispatcher(store, sender, remover, nil, time.Now())
	_ = d.DispatchDue(ctx, 1)
	if !store.hasAttempts || len(remover.removed) != 1 {
		t.Fatalf("attempt=%v removed=%d", store.hasAttempts, len(remover.removed))
	}
}
