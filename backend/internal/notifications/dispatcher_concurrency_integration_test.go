//go:build integration

package notifications_test

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// seedClaimableIntent inserts one due pending_attempt row directly, so claim
// races do not depend on the registration wake-up path.
func seedClaimableIntent(t *testing.T, ctx context.Context, pool *pgxpool.Pool, userID uuid.UUID, sourceEventID string) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	err := pool.QueryRow(ctx, `
INSERT INTO notifications (
    user_id, type, source_event_id, source_ref_type, source_ref_id,
    title, body, push_expires_at, delivery_state, next_attempt_at
) VALUES ($1, 'group_message', $2, 'message', $3, 'New message', 'Open the app to view it',
          NOW() + INTERVAL '1 hour', 'pending_attempt', NOW() - INTERVAL '1 minute')
RETURNING id`, userID, sourceEventID, uuid.New()).Scan(&id)
	if err != nil {
		t.Fatal(err)
	}
	return id
}

// T015 concurrency: N workers claiming from M due intents never receive the
// same intent twice (FOR UPDATE SKIP LOCKED + lease) and collectively claim
// every due intent exactly once.
func TestConcurrentClaimDueIntentsAreDisjointAndComplete(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DELETE FROM users WHERE id = $1", userID); err != nil {
			t.Errorf("delete claim-race integration user: %v", err)
		}
	})
	repo := notifications.NewRepository(pool)

	const intentCount = 12
	seeded := make(map[uuid.UUID]struct{}, intentCount)
	for i := 0; i < intentCount; i++ {
		seeded[seedClaimableIntent(t, ctx, pool, userID, fmt.Sprintf("race-claim-%d", i))] = struct{}{}
	}

	const workers = 4
	const batch = 2
	start := make(chan struct{})
	claimed := make(chan uuid.UUID, intentCount*workers)
	var wg sync.WaitGroup
	for w := 0; w < workers; w++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			<-start
			for {
				intents, err := repo.ClaimDueIntents(ctx, time.Now().UTC(), batch)
				if err != nil {
					t.Errorf("claim batch: %v", err)
					return
				}
				if len(intents) == 0 {
					return
				}
				for _, intent := range intents {
					claimed <- intent.ID
				}
			}
		}()
	}
	close(start)
	wg.Wait()
	close(claimed)

	seen := make(map[uuid.UUID]int, intentCount)
	for id := range claimed {
		seen[id]++
	}
	if len(seen) != intentCount {
		t.Fatalf("distinct claimed intents=%d, want %d", len(seen), intentCount)
	}
	for id := range seeded {
		if seen[id] != 1 {
			t.Fatalf("intent %s claimed %d times, want exactly once", id, seen[id])
		}
	}
	// Everything due was claimed and leased: a further claim returns nothing.
	intents, err := repo.ClaimDueIntents(ctx, time.Now().UTC(), intentCount)
	if err != nil {
		t.Fatal(err)
	}
	if len(intents) != 0 {
		t.Fatalf("post-drain claim returned %d intents, want none (all leased)", len(intents))
	}
}

// T015 concurrency: an expiry sweep racing a claim leaves the row in exactly
// one guarded terminal outcome — the loser observes the winner's state and no
// transition resurrects the intent into claimability.
func TestClaimVersusExpireRaceLeavesSingleTerminalOutcome(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DELETE FROM users WHERE id = $1", userID); err != nil {
			t.Errorf("delete expire-race integration user: %v", err)
		}
	})
	repo := notifications.NewRepository(pool)

	const rounds = 25
	for round := 0; round < rounds; round++ {
		intentID := seedClaimableIntent(t, ctx, pool, userID, fmt.Sprintf("race-expire-%d", round))
		claimNow := time.Now().UTC()
		// The deadline sits between the two racing clocks: the claim still
		// sees the row as due, the sweep sees it as expired.
		expireNow := claimNow.Add(2 * time.Second)
		if _, err := pool.Exec(ctx,
			"UPDATE notifications SET push_expires_at = $2 WHERE id = $1", intentID, claimNow.Add(time.Second)); err != nil {
			t.Fatal(err)
		}

		start := make(chan struct{})
		var claimed int
		var expired int64
		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			<-start
			intents, err := repo.ClaimDueIntents(ctx, claimNow, 10)
			if err != nil {
				t.Errorf("racing claim: %v", err)
				return
			}
			claimed = len(intents)
		}()
		go func() {
			defer wg.Done()
			<-start
			swept, err := repo.ExpireDueIntents(ctx, expireNow, 10)
			if err != nil {
				t.Errorf("racing expiry sweep: %v", err)
				return
			}
			expired = swept
		}()
		close(start)
		wg.Wait()

		// The deadline is past for the sweep clock, so expiry always applies
		// (whether the claim leased the row first is the race). The intent may
		// have been claimed zero or one time — never more.
		// Assumes package-level serialization: no t.Parallel and one shared DB.
		if expired != 1 {
			t.Fatalf("round %d: swept=%d, want the expired row swept exactly once", round, expired)
		}
		if claimed > 1 {
			t.Fatalf("round %d: claimed=%d, want at most one claim", round, claimed)
		}
		if state := deliveryStateOf(t, ctx, pool, intentID); state != "expired" {
			t.Fatalf("round %d: final state=%q, want terminal expired", round, state)
		}
		// No resurrection: the terminal row is never claimable again, even
		// after any lease could have lapsed.
		intents, err := repo.ClaimDueIntents(ctx, expireNow.Add(2*time.Minute), 10)
		if err != nil {
			t.Fatal(err)
		}
		if len(intents) != 0 {
			t.Fatalf("round %d: terminal intent reclaimed %v, want none", round, intents)
		}
		// Clean the round's row so the next round's sweep count stays exact.
		if _, err := pool.Exec(ctx, "DELETE FROM notifications WHERE id = $1", intentID); err != nil {
			t.Fatal(err)
		}
	}
}

// Two dispatchers must not reserve a batch behind a slow provider send.
func TestConcurrentDispatchersCanProcessAnotherIntentDuringSlowSend(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DELETE FROM users WHERE id = $1", userID); err != nil {
			t.Errorf("delete user: %v", err)
		}
	})
	repo := notifications.NewRepository(pool)
	authRepo := auth.NewSessionRepository(pool)
	disableQuietHours(t, ctx, repo, userID)
	if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: "slow-" + uuid.NewString(), Platform: "web"}); err != nil {
		t.Fatal(err)
	}
	seedClaimableIntent(t, ctx, pool, userID, "slow-1-"+uuid.NewString())
	seedClaimableIntent(t, ctx, pool, userID, "slow-2-"+uuid.NewString())
	started, release := make(chan struct{}), make(chan struct{})
	firstSender := &fakePushSender{hook: func(notifications.PushMessage) error { close(started); <-release; return nil }}
	secondSender := &fakePushSender{}
	first := notifications.NewDispatcher(repo, firstSender, authRepo, nil, nil, nil)
	second := notifications.NewDispatcher(repo, secondSender, authRepo, nil, nil, nil)
	done := make(chan error, 1)
	go func() { done <- first.DispatchDue(ctx, 2) }()
	<-started
	err := second.DispatchDue(ctx, 1)
	close(release)
	firstErr := <-done
	if err != nil || firstErr != nil {
		t.Fatalf("dispatch errors: second=%v first=%v", err, firstErr)
	}
	if len(firstSender.sent) != 1 || len(secondSender.sent) != 1 || firstSender.sent[0].NotificationID == secondSender.sent[0].NotificationID {
		t.Fatalf("expected one distinct send per dispatcher: first=%d second=%d", len(firstSender.sent), len(secondSender.sent))
	}
}

// Each global sweep runs in its own migrated schema, never the shared tables.
func newIsolatedDispatchPool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	ctx := context.Background()
	admin := newDispatchIntegrationPool(t)
	var extensionExists bool
	if err := admin.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pgcrypto')").Scan(&extensionExists); err != nil {
		t.Fatal(err)
	}
	if !extensionExists {
		t.Fatal("pgcrypto must already be installed for isolated migration tests")
	}
	schema := "dispatch_test_" + strings.ReplaceAll(uuid.NewString(), "-", "")
	quoted := pgx.Identifier{schema}.Sanitize()
	if _, err := admin.Exec(ctx, "CREATE SCHEMA "+quoted); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		if _, err := admin.Exec(context.Background(), "DROP SCHEMA "+quoted+" CASCADE"); err != nil {
			t.Errorf("drop isolated schema: %v", err)
		}
	})
	config, err := pgxpool.ParseConfig(os.Getenv("DATABASE_URL"))
	if err != nil {
		t.Fatal(err)
	}
	config.ConnConfig.RuntimeParams["search_path"] = schema
	pool, err := pgxpool.NewWithConfig(ctx, config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	paths, err := filepath.Glob("../../migrations/*.up.sql")
	if err != nil || len(paths) == 0 {
		t.Fatalf("find migrations: %v", err)
	}
	for _, path := range paths {
		sql, err := os.ReadFile(path)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("apply migration %s: %v", path, err)
		}
	}
	return pool
}
func TestExpirySweepPreservesConcurrentlyAcceptedNotification(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() {
		if _, err := pool.Exec(context.Background(), "DELETE FROM users WHERE id = $1", userID); err != nil {
			t.Errorf("delete user: %v", err)
		}
	})
	id := seedClaimableIntent(t, ctx, pool, userID, "expiry-accept-"+uuid.NewString())
	if _, err := pool.Exec(ctx, "UPDATE notifications SET push_expires_at = NOW() - INTERVAL '1 second' WHERE id = $1", id); err != nil {
		t.Fatal(err)
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, "UPDATE notifications SET delivery_state = 'accepted_by_provider' WHERE id = $1", id); err != nil {
		t.Fatal(err)
	}
	done := make(chan error, 1)
	go func() { _, err := notifications.NewRepository(pool).ExpireDueIntents(ctx, time.Now(), 1); done <- err }()
	deadline := time.Now().Add(5 * time.Second)
	for {
		var waiting bool
		if err := pool.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock' AND query LIKE '%FOR UPDATE%' AND query LIKE '%notifications%')").Scan(&waiting); err != nil {
			t.Fatal(err)
		}
		if waiting {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("expiry sweep did not block on the accepted row")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryAccepted) {
		t.Fatalf("state=%s, want accepted_by_provider", got)
	}
}

func TestExpirySweepPreservesAcceptedDeviceWithPendingRetry(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	id := seedClaimableIntent(t, ctx, pool, userID, "accepted-expiry-"+uuid.NewString())
	authRepo := auth.NewSessionRepository(pool)
	for _, token := range []string{"accepted-" + uuid.NewString(), "pending-" + uuid.NewString()} {
		if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: token, Platform: "web"}); err != nil {
			t.Fatal(err)
		}
	}
	rows, err := pool.Query(ctx, "SELECT id FROM device_tokens WHERE user_id = $1 ORDER BY id", userID)
	if err != nil {
		t.Fatal(err)
	}
	var ids []uuid.UUID
	for rows.Next() {
		var id uuid.UUID
		if err := rows.Scan(&id); err != nil {
			t.Fatal(err)
		}
		ids = append(ids, id)
	}
	rows.Close()
	if len(ids) != 2 {
		t.Fatalf("got %d device tokens", len(ids))
	}
	repo := notifications.NewRepository(pool)
	if err := repo.RecordAccepted(ctx, id, ids[0]); err != nil {
		t.Fatal(err)
	}
	if err := repo.RecordRetry(ctx, id, ids[1], time.Now(), notifications.ErrorClassTransientProvider, false); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, "UPDATE notifications SET push_expires_at = NOW() - INTERVAL '1 second' WHERE id = $1", id); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.ExpireDueIntents(ctx, time.Now(), 10); err != nil {
		t.Fatal(err)
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryAccepted) {
		t.Fatalf("state=%s, want accepted_by_provider", got)
	}
}

func TestDispatchExpiryAfterFirstAcceptedDevicePreservesAcceptance(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	repo := notifications.NewRepository(pool)
	authRepo := auth.NewSessionRepository(pool)
	disableQuietHours(t, ctx, repo, userID)
	for _, token := range []string{"first-" + uuid.NewString(), "second-" + uuid.NewString()} {
		if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: token, Platform: "web"}); err != nil {
			t.Fatal(err)
		}
	}
	id := seedClaimableIntent(t, ctx, pool, userID, "send-expiry-"+uuid.NewString())
	now := time.Now().UTC()
	if _, err := pool.Exec(ctx, "UPDATE notifications SET push_expires_at = $2 WHERE id = $1", id, now.Add(time.Second)); err != nil {
		t.Fatal(err)
	}
	sender := &fakePushSender{hook: func(notifications.PushMessage) error { now = now.Add(2 * time.Second); return nil }}
	dispatcher := notifications.NewDispatcher(repo, sender, authRepo, nil, func() time.Time { return now }, nil)
	if err := dispatcher.DispatchDue(ctx, 1); err != nil {
		t.Fatal(err)
	}
	if len(sender.sent) != 1 {
		t.Fatalf("sent %d pushes, want one", len(sender.sent))
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryAccepted) {
		t.Fatalf("state=%s, want accepted_by_provider", got)
	}
}

func TestRecordAcceptedAfterExpiryRestoresAcceptedOutcome(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	repo := notifications.NewRepository(pool)
	authRepo := auth.NewSessionRepository(pool)
	id := seedClaimableIntent(t, ctx, pool, userID, "late-accept-"+uuid.NewString())
	if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: "late-" + uuid.NewString(), Platform: "web"}); err != nil {
		t.Fatal(err)
	}
	var tokenID uuid.UUID
	if err := pool.QueryRow(ctx, "SELECT id FROM device_tokens WHERE user_id = $1", userID).Scan(&tokenID); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, "UPDATE notifications SET push_expires_at = NOW() - INTERVAL '1 second' WHERE id = $1", id); err != nil {
		t.Fatal(err)
	}
	resume := make(chan struct{})
	done := make(chan error, 1)
	go func() { <-resume; done <- repo.RecordAccepted(ctx, id, tokenID) }()
	if _, err := repo.ExpireDueIntents(ctx, time.Now(), 10); err != nil {
		close(resume)
		<-done
		t.Fatal(err)
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryExpired) {
		close(resume)
		<-done
		t.Fatalf("initial state=%s", got)
	}
	close(resume)
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryAccepted) {
		t.Fatalf("state=%s, want accepted", got)
	}
}

func TestSourceSuppressionPreservesPriorAcceptedDevice(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	repo := notifications.NewRepository(pool)
	authRepo := auth.NewSessionRepository(pool)
	id := seedClaimableIntent(t, ctx, pool, userID, "source-ineligible-"+uuid.NewString())
	if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: "source-" + uuid.NewString(), Platform: "web"}); err != nil {
		t.Fatal(err)
	}
	var tokenID uuid.UUID
	if err := pool.QueryRow(ctx, "SELECT id FROM device_tokens WHERE user_id = $1", userID).Scan(&tokenID); err != nil {
		t.Fatal(err)
	}
	if err := repo.RecordAccepted(ctx, id, tokenID); err != nil {
		t.Fatal(err)
	}
	if err := authRepo.UpsertDeviceToken(ctx, auth.DeviceToken{UserID: userID.String(), SessionID: testsupport.DeviceSession(t, pool, userID.String()), Token: "pending-" + uuid.NewString(), Platform: "web"}); err != nil {
		t.Fatal(err)
	}
	var pendingTokenID uuid.UUID
	if err := pool.QueryRow(ctx, "SELECT id FROM device_tokens WHERE user_id = $1 AND id <> $2", userID, tokenID).Scan(&pendingTokenID); err != nil {
		t.Fatal(err)
	}
	if err := repo.RecordRetry(ctx, id, pendingTokenID, time.Now(), notifications.ErrorClassTransientProvider, false); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.SuppressIntent(ctx, id, userID, notifications.DeliveryExpired); err != nil {
		t.Fatal(err)
	}
	if got := deliveryStateOf(t, ctx, pool, id); got != string(notifications.DeliveryAccepted) {
		t.Fatalf("state=%s, want accepted", got)
	}
}

func TestQueueReplayRejectsMismatchedSessionReference(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() { _, _ = pool.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID) })
	repo := notifications.NewRepository(pool)
	input := notifications.CreateInput{RecipientID: userID, Type: notifications.EventQueueNextSoon, SourceEventID: uuid.NewString(), SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()}, Title: "title", Body: "body", PushExpiresAt: time.Now().Add(time.Hour)}
	id, _, err := repo.Create(ctx, input)
	if err != nil {
		t.Fatal(err)
	}
	input.SourceRef.ID = uuid.New()
	input.SuppressPush = true
	if _, _, err := repo.Create(ctx, input); err == nil {
		t.Fatal("mismatched session replay accepted")
	}
	var state string
	if err := pool.QueryRow(ctx, "SELECT delivery_state FROM notifications WHERE id=$1", id).Scan(&state); err != nil {
		t.Fatal(err)
	}
	if state != "pending_no_device" {
		t.Fatalf("mismatched replay changed state to %s", state)
	}
}

func TestQueueReplayWaitsForConcurrentAcceptance(t *testing.T) {
	pool := newIsolatedDispatchPool(t)
	ctx := context.Background()
	userID := createNotificationTestUser(t, ctx, pool)
	t.Cleanup(func() { _, _ = pool.Exec(context.Background(), "DELETE FROM users WHERE id=$1", userID) })
	repo := notifications.NewRepository(pool)
	input := notifications.CreateInput{RecipientID: userID, Type: notifications.EventQueueNextSoon, SourceEventID: uuid.NewString(), SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()}, Title: "title", Body: "body", PushExpiresAt: time.Now().Add(time.Hour)}
	id, _, err := repo.Create(ctx, input)
	if err != nil {
		t.Fatal(err)
	}
	var tokenID uuid.UUID
	if err := pool.QueryRow(ctx, "INSERT INTO device_tokens(user_id,token,platform) VALUES ($1,$2,'android') RETURNING id", userID, uuid.NewString()).Scan(&tokenID); err != nil {
		t.Fatal(err)
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, "SELECT id FROM notifications WHERE id=$1 FOR UPDATE", id); err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(ctx, "INSERT INTO notification_device_attempts(notification_id,device_token_id,state,attempt_count) VALUES ($1,$2,'accepted_by_provider',1)", id, tokenID); err != nil {
		t.Fatal(err)
	}
	input.SuppressPush = true
	done := make(chan error, 1)
	go func() { _, _, err := repo.Create(ctx, input); done <- err }()
	deadline := time.Now().Add(5 * time.Second)
	for {
		var waiting bool
		if err := pool.QueryRow(ctx, "SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE datname=current_database() AND wait_event_type='Lock' AND pid<>pg_backend_pid())").Scan(&waiting); err != nil {
			t.Fatal(err)
		}
		if waiting {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("replay did not wait on locked notification")
		}
		time.Sleep(10 * time.Millisecond)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-done; err != nil {
		t.Fatal(err)
	}
	var state string
	if err := pool.QueryRow(ctx, "SELECT delivery_state FROM notifications WHERE id=$1", id).Scan(&state); err != nil {
		t.Fatal(err)
	}
	if state != "accepted_by_provider" {
		t.Fatalf("state=%s", state)
	}
}
