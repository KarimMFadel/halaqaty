//go:build integration

package notifications_test

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestQueueRetryStopsWhenQuietHoursBecomeActive(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	userID := createNotificationTestUser(t, ctx, pool)
	if _, err := pool.Exec(ctx, `INSERT INTO profiles (user_id, timezone) VALUES ($1, 'UTC')`, userID); err != nil {
		t.Fatal(err)
	}
	repo := notifications.NewRepository(pool)
	disableQuietHours(t, ctx, repo, userID)
	authRepo := auth.NewSessionRepository(pool)
	if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: "quiet-retry-" + uuid.NewString(), Platform: "android"}); err != nil {
		t.Fatal(err)
	}
	now := time.Now().UTC().Add(time.Second)
	id, inserted, err := repo.Create(ctx, notifications.CreateInput{RecipientID: userID, Type: notifications.EventQueueNextSoon, SourceEventID: uuid.NewString(), SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()}, Title: "title", Body: "body", PushExpiresAt: now.Add(time.Hour)})
	if err != nil || !inserted {
		t.Fatalf("create: inserted=%v err=%v", inserted, err)
	}
	if _, err := repo.MarkRead(ctx, userID.String(), id); err != nil {
		t.Fatal(err)
	}
	var readAt time.Time
	if err := pool.QueryRow(ctx, `SELECT read_at FROM notifications WHERE id=$1`, id).Scan(&readAt); err != nil {
		t.Fatal(err)
	}
	sender := &fakePushSender{err: errors.New("temporary provider failure")}
	dispatcher := notifications.NewDispatcher(repo, sender, authRepo, nil, func() time.Time { return now }, func(d time.Duration) time.Duration { return d })
	dispatcher.EligibilityRecheck = func(context.Context, notifications.DispatchIntent) (bool, error) { return true, nil }
	if err := dispatcher.DispatchDue(ctx, 1); err != nil {
		t.Fatal(err)
	}
	var attemptState string
	var attempts int
	if err := pool.QueryRow(ctx, `SELECT state, attempt_count FROM notification_device_attempts WHERE notification_id=$1`, id).Scan(&attemptState, &attempts); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || attemptState != "pending" || attempts != 1 {
		t.Fatalf("first attempt: sent=%d state=%s attempts=%d", len(sender.sent), attemptState, attempts)
	}
	if err := repo.UpdatePreferences(ctx, userID.String(), nil, &notifications.QuietHoursUpdate{Enabled: true, StartLocal: now.Add(-time.Hour).Format("15:04"), EndLocal: now.Add(time.Hour).Format("15:04")}); err != nil {
		t.Fatal(err)
	}
	now = now.Add(5 * time.Second)
	if err := dispatcher.DispatchDue(ctx, 1); err != nil {
		t.Fatal(err)
	}
	var state string
	var after time.Time
	if err := pool.QueryRow(ctx, `SELECT delivery_state, read_at FROM notifications WHERE id=$1`, id).Scan(&state, &after); err != nil {
		t.Fatal(err)
	}
	if err := pool.QueryRow(ctx, `SELECT state, attempt_count FROM notification_device_attempts WHERE notification_id=$1`, id).Scan(&attemptState, &attempts); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || state != "suppressed_quiet_hours" || attemptState != "suppressed_quiet_hours" || attempts != 1 || !after.Equal(readAt) {
		t.Fatalf("retry: sent=%d state=%s device=%s attempts=%d read=%v want=%v", len(sender.sent), state, attemptState, attempts, after, readAt)
	}
	disableQuietHours(t, ctx, repo, userID)
	now = now.Add(time.Minute)
	if err := dispatcher.DispatchDue(ctx, 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 || deliveryStateOf(t, ctx, pool, id) != "suppressed_quiet_hours" {
		t.Fatalf("suppressed retry replayed after quiet hours: sends=%d", len(sender.sent))
	}
}
