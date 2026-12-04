//go:build integration

package chat

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// chatRepoMigrations is the full migration chain up to and including F-004,
// applied in production order so the repository runs against real schema.
var chatRepoMigrations = []string{
	"000010_auth_roles_profile.up.sql",
	"000011_auth_roles_profile_alignment.up.sql",
	"000012_auth_profiles_display_name.up.sql",
	"000013_create_circles.up.sql",
	"000014_circle_members_circle_fk.up.sql",
	"000015_circle_management.up.sql",
	"000016_live_sessions.up.sql",
	"000017_recitation_queue_system.up.sql",
	"000018_real_time_chat.up.sql",
	"000019_account_deletion_tombstone.up.sql",
}

// newChatRepo opens an isolated schema with the chat migration chain applied
// and returns a repository bound to that schema.
func newChatRepo(t *testing.T) *Repository {
	t.Helper()
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	schema := fmt.Sprintf("test_chat_repo_%d", time.Now().UnixNano())
	sep := "?"
	if strings.Contains(dbURL, sep) {
		sep = "&"
	}
	pool, err := pgxpool.New(ctx, dbURL+sep+"search_path="+schema)
	if err != nil {
		t.Fatalf("open pool: %v", err)
	}
	t.Cleanup(func() {
		_, _ = pool.Exec(context.Background(), "DROP SCHEMA IF EXISTS "+schema+" CASCADE")
		pool.Close()
	})
	if _, err := pool.Exec(ctx, "CREATE SCHEMA "+schema); err != nil {
		t.Fatalf("create schema: %v", err)
	}

	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("could not determine test file path")
	}
	migrationsDir := filepath.Join(filepath.Dir(thisFile), "..", "..", "migrations")
	for _, name := range chatRepoMigrations {
		sql, err := os.ReadFile(filepath.Join(migrationsDir, name))
		if err != nil {
			t.Fatalf("read migration %s: %v", name, err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("apply migration %s: %v", name, err)
		}
	}
	return NewRepository(pool)
}

func seedUser(t *testing.T, repo *Repository, label string) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO users (firebase_uid, email)
		VALUES ($1, $2)
		RETURNING id
	`, "firebase-chat-"+label, label+"-chat@example.com").Scan(&id); err != nil {
		t.Fatalf("seed user %s: %v", label, err)
	}
	return id
}

func seedCircle(t *testing.T, repo *Repository, name string, teacherID uuid.UUID) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ($1, $2, $3)
		RETURNING id
	`, name, teacherID, "HLQ-"+uuid.NewString()[:8]).Scan(&id); err != nil {
		t.Fatalf("seed circle %s: %v", name, err)
	}
	return id
}

func seedMember(t *testing.T, repo *Repository, circleID, userID uuid.UUID, role string, joinedAt time.Time) {
	t.Helper()
	if _, err := repo.pool.Exec(context.Background(), `
		INSERT INTO circle_members (circle_id, user_id, role, joined_at)
		VALUES ($1, $2, $3, $4)
	`, circleID, userID, role, joinedAt); err != nil {
		t.Fatalf("seed member %s in %s: %v", userID, circleID, err)
	}
}

func seedMessage(t *testing.T, repo *Repository, senderID uuid.UUID, circleID, dmRecipientID *uuid.UUID, sentAt time.Time, content string) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO messages (circle_id, dm_recipient_id, sender_id, idempotency_key, message_type, content, sent_at)
		VALUES ($1, $2, $3, $4, 'text', $5, $6)
		RETURNING id
	`, circleID, dmRecipientID, senderID, uuid.NewString(), content, sentAt).Scan(&id); err != nil {
		t.Fatalf("seed message %q: %v", content, err)
	}
	return id
}

func seedOutboxEvent(t *testing.T, repo *Repository, messageID uuid.UUID, eventType string, recipientID *uuid.UUID, availableAt time.Time) uuid.UUID {
	t.Helper()
	var id uuid.UUID
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO chat_event_outbox (message_id, event_type, recipient_id, available_at)
		VALUES ($1, $2, $3, $4)
		RETURNING event_id
	`, messageID, eventType, recipientID, availableAt).Scan(&id); err != nil {
		t.Fatalf("seed outbox event %s: %v", eventType, err)
	}
	return id
}

func countRows(t *testing.T, repo *Repository, query string, args ...any) int64 {
	t.Helper()
	var n int64
	if err := repo.pool.QueryRow(context.Background(), query, args...).Scan(&n); err != nil {
		t.Fatalf("count rows (%s): %v", query, err)
	}
	return n
}

// assertStrictlyDescending verifies the (sent_at, id) DESC page contract:
// strictly decreasing, no duplicates.
func assertStrictlyDescending(t *testing.T, msgs []Message) {
	t.Helper()
	seen := make(map[uuid.UUID]bool, len(msgs))
	for i, msg := range msgs {
		if seen[msg.ID] {
			t.Fatalf("message %s appears more than once", msg.ID)
		}
		seen[msg.ID] = true
		if i == 0 {
			continue
		}
		prev := msgs[i-1]
		if prev.SentAt.After(msg.SentAt) {
			continue
		}
		if prev.SentAt.Before(msg.SentAt) {
			t.Fatalf("page order broken at %d: %v precedes %v", i, prev.SentAt, msg.SentAt)
		}
		if bytes.Compare(prev.ID[:], msg.ID[:]) <= 0 {
			t.Fatalf("equal-timestamp tie-break broken at %d: %s must precede %s", i, prev.ID, msg.ID)
		}
	}
}

func TestRepository_SendTransaction_CommitsMessageAndOutboxTogether(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	sender := seedUser(t, repo, "tx-sender")
	circle := seedCircle(t, repo, "Tx Circle", sender)
	seedMember(t, repo, circle, sender, "teacher", time.Now().UTC().Add(-time.Hour))

	in := MessageInput{
		SenderID:       sender,
		CircleID:       &circle,
		Type:           MessageTypeText,
		Content:        "transactional hello",
		IdempotencyKey: "tx-commit-1",
	}
	var sent Message
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		msg, inserted, err := tx.InsertMessage(ctx, in)
		if err != nil {
			return err
		}
		if !inserted {
			return errors.New("first insert must report inserted=true")
		}
		sent = msg
		return tx.InsertOutboxEvent(ctx, msg.ID, "chat.message", nil)
	}); err != nil {
		t.Fatalf("send transaction: %v", err)
	}

	if sent.ID == uuid.Nil || sent.State != MessageStateActive || sent.SentAt.IsZero() {
		t.Fatalf("returned message projection incomplete: %+v", sent)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM messages WHERE sender_id = $1`, sender); n != 1 {
		t.Fatalf("committed message count: got %d want 1", n)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM chat_event_outbox WHERE message_id = $1`, sent.ID); n != 1 {
		t.Fatalf("committed outbox count: got %d want 1", n)
	}
}

func TestRepository_SendTransaction_ForcedFailureRollsBackBoth(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	sender := seedUser(t, repo, "rb-sender")
	circle := seedCircle(t, repo, "Rollback Circle", sender)
	seedMember(t, repo, circle, sender, "teacher", time.Now().UTC().Add(-time.Hour))

	forced := errors.New("forced failure")
	sendErr := repo.WithTx(ctx, func(tx *Tx) error {
		msg, _, err := tx.InsertMessage(ctx, MessageInput{
			SenderID:       sender,
			CircleID:       &circle,
			Type:           MessageTypeText,
			Content:        "doomed message",
			IdempotencyKey: "tx-rollback-1",
		})
		if err != nil {
			return err
		}
		if err := tx.InsertOutboxEvent(ctx, msg.ID, "chat.message", nil); err != nil {
			return err
		}
		return forced
	})
	if !errors.Is(sendErr, forced) {
		t.Fatalf("rollback transaction must surface forced error, got %v", sendErr)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM messages WHERE sender_id = $1`, sender); n != 0 {
		t.Fatalf("rolled-back message must not persist: got %d rows", n)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM chat_event_outbox`); n != 0 {
		t.Fatalf("rolled-back outbox event must not persist: got %d rows", n)
	}
}

func TestRepository_InsertMessage_IdempotentReplayReturnsExisting(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	sender := seedUser(t, repo, "idem-sender")
	circle := seedCircle(t, repo, "Idem Circle", sender)
	seedMember(t, repo, circle, sender, "teacher", time.Now().UTC().Add(-time.Hour))
	in := MessageInput{
		SenderID:       sender,
		CircleID:       &circle,
		Type:           MessageTypeText,
		Content:        "send me twice",
		IdempotencyKey: "idem-1",
	}

	var first, second Message
	var firstInserted, secondInserted bool
	send := func() error {
		return repo.WithTx(ctx, func(tx *Tx) error {
			msg, inserted, err := tx.InsertMessage(ctx, in)
			if err != nil {
				return err
			}
			if first.ID == uuid.Nil {
				first, firstInserted = msg, inserted
			} else {
				second, secondInserted = msg, inserted
			}
			return nil
		})
	}
	if err := send(); err != nil {
		t.Fatalf("first send: %v", err)
	}
	if err := send(); err != nil {
		t.Fatalf("retry send: %v", err)
	}

	if !firstInserted {
		t.Fatal("first insert must report inserted=true")
	}
	if secondInserted {
		t.Fatal("retry must report inserted=false")
	}
	if second.ID != first.ID {
		t.Fatalf("retry must return existing message id: got %s want %s", second.ID, first.ID)
	}
	if second.Content != first.Content {
		t.Fatalf("replayed message content: got %q want %q", second.Content, first.Content)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM messages WHERE sender_id = $1 AND idempotency_key = $2`, sender, in.IdempotencyKey); n != 1 {
		t.Fatalf("idempotent message count: got %d want 1", n)
	}
}

func TestRepository_GroupHistoryPage_KeysetPaginationIsDeterministic(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "keyset-teacher")
	circle := seedCircle(t, repo, "Keyset Circle", teacher)
	seedMember(t, repo, circle, teacher, "teacher", time.Now().UTC().Add(-time.Hour))

	// Five messages sharing one sent_at force the (sent_at, id) tie-break.
	sentAt := time.Now().UTC().Add(-time.Minute).Truncate(time.Microsecond)
	all := make([]uuid.UUID, 0, 5)
	for i := 0; i < 5; i++ {
		all = append(all, seedMessage(t, repo, teacher, &circle, nil, sentAt, fmt.Sprintf("page-%d", i)))
	}

	var flattened []Message
	before := (*uuid.UUID)(nil)
	for page := 0; page < 3; page++ {
		msgs, err := repo.GroupHistoryPage(ctx, circle, teacher, before, 2)
		if err != nil {
			t.Fatalf("page %d: %v", page, err)
		}
		wantLen := 2
		if page == 2 {
			wantLen = 1
		}
		if len(msgs) != wantLen {
			t.Fatalf("page %d length: got %d want %d", page, len(msgs), wantLen)
		}
		flattened = append(flattened, msgs...)
		before = &msgs[len(msgs)-1].ID
	}

	assertStrictlyDescending(t, flattened)
	if len(flattened) != 5 {
		t.Fatalf("pagination must cover all messages exactly once: got %d", len(flattened))
	}

	// Exhausting the cursor must yield an empty terminal page.
	msgs, err := repo.GroupHistoryPage(ctx, circle, teacher, before, 2)
	if err != nil {
		t.Fatalf("terminal page: %v", err)
	}
	if len(msgs) != 0 {
		t.Fatalf("terminal page must be empty, got %d messages", len(msgs))
	}
}

func TestRepository_GroupHistoryPage_MembershipPeriodFilter(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "period-teacher")
	student := seedUser(t, repo, "period-student")
	outsider := seedUser(t, repo, "period-outsider")
	circle := seedCircle(t, repo, "Period Circle", teacher)

	joinedAt := time.Now().UTC().Add(-30 * time.Minute).Truncate(time.Microsecond)
	seedMember(t, repo, circle, teacher, "teacher", joinedAt.Add(-time.Hour))
	seedMember(t, repo, circle, student, "student", joinedAt)

	seedMessage(t, repo, teacher, &circle, nil, joinedAt.Add(-10*time.Minute), "before-join")
	seedMessage(t, repo, teacher, &circle, nil, joinedAt, "at-join")
	seedMessage(t, repo, teacher, &circle, nil, joinedAt.Add(10*time.Minute), "after-join")
	deleted := seedMessage(t, repo, teacher, &circle, nil, joinedAt.Add(11*time.Minute), "deleted-after-join")
	if _, err := repo.pool.Exec(ctx, `UPDATE messages SET deleted_at = NOW() WHERE id = $1`, deleted); err != nil {
		t.Fatalf("soft-delete fixture: %v", err)
	}

	studentPage, err := repo.GroupHistoryPage(ctx, circle, student, nil, 50)
	if err != nil {
		t.Fatalf("student page: %v", err)
	}
	if got := messageContents(studentPage); fmt.Sprint(got) != fmt.Sprint([]string{"after-join", "at-join"}) {
		t.Fatalf("student must see only messages at/after joined_at, excluding deleted: got %v", got)
	}

	teacherPage, err := repo.GroupHistoryPage(ctx, circle, teacher, nil, 50)
	if err != nil {
		t.Fatalf("teacher page: %v", err)
	}
	if got := messageContents(teacherPage); len(got) != 3 || got[0] != "after-join" || got[1] != "at-join" || got[2] != "before-join" {
		t.Fatalf("teacher joined before all messages and must see them DESC: got %v", got)
	}

	outsiderPage, err := repo.GroupHistoryPage(ctx, circle, outsider, nil, 50)
	if err != nil {
		t.Fatalf("outsider page: %v", err)
	}
	if len(outsiderPage) != 0 {
		t.Fatalf("non-member must see no messages, got %d", len(outsiderPage))
	}
}

func messageContents(msgs []Message) []string {
	contents := make([]string, 0, len(msgs))
	for _, msg := range msgs {
		contents = append(contents, msg.Content)
	}
	return contents
}

func TestRepository_HistoryPages_UnknownCursor(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	a := seedUser(t, repo, "cursor-a")
	b := seedUser(t, repo, "cursor-b")
	teacher := seedUser(t, repo, "cursor-teacher")
	circle := seedCircle(t, repo, "Cursor Circle", teacher)
	seedMember(t, repo, circle, teacher, "teacher", time.Now().UTC().Add(-time.Hour))
	unknown := uuid.New()

	cases := []struct {
		name string
		run  func() error
	}{
		{
			name: "group page",
			run: func() error {
				_, err := repo.GroupHistoryPage(ctx, circle, teacher, &unknown, 10)
				return err
			},
		},
		{
			name: "dm page",
			run: func() error {
				_, err := repo.DMHistoryPage(ctx, a, b, &unknown, 10)
				return err
			},
		},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if err := tc.run(); !errors.Is(err, ErrInvalidCursor) {
				t.Fatalf("unknown cursor: got %v want ErrInvalidCursor", err)
			}
		})
	}
}

// TestRepository_HistoryPages_ForeignCursorRejected pins the conversation
// binding of pagination cursors: a cursor from another conversation the caller
// can legitimately see must be rejected as invalid instead of silently
// shifting the page, while a same-conversation cursor still pages correctly.
func TestRepository_HistoryPages_ForeignCursorRejected(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "foreign-teacher")
	peer := seedUser(t, repo, "foreign-peer")
	otherPeer := seedUser(t, repo, "foreign-other-peer")
	circle := seedCircle(t, repo, "Foreign Circle", teacher)
	otherCircle := seedCircle(t, repo, "Foreign Other Circle", teacher)
	seedMember(t, repo, circle, teacher, "teacher", time.Now().UTC().Add(-time.Hour))
	seedMember(t, repo, otherCircle, teacher, "teacher", time.Now().UTC().Add(-time.Hour))

	base := time.Now().UTC().Add(-time.Hour).Truncate(time.Microsecond)
	seedMessage(t, repo, teacher, &circle, nil, base, "group-first")
	second := seedMessage(t, repo, teacher, &circle, nil, base.Add(time.Minute), "group-second")
	foreign := seedMessage(t, repo, teacher, &otherCircle, nil, base.Add(2*time.Minute), "group-foreign")

	page, err := repo.GroupHistoryPage(ctx, circle, teacher, &second, 10)
	if err != nil {
		t.Fatalf("same-conversation group cursor: %v", err)
	}
	if got := messageContents(page); fmt.Sprint(got) != fmt.Sprint([]string{"group-first"}) {
		t.Fatalf("same-conversation group page: got %v want [group-first]", got)
	}
	if _, err := repo.GroupHistoryPage(ctx, circle, teacher, &foreign, 10); !errors.Is(err, ErrInvalidCursor) {
		t.Fatalf("foreign group cursor: got %v want ErrInvalidCursor", err)
	}

	seedMessage(t, repo, teacher, nil, &peer, base, "dm-first")
	dmSecond := seedMessage(t, repo, peer, nil, &teacher, base.Add(time.Minute), "dm-second")
	dmForeign := seedMessage(t, repo, teacher, nil, &otherPeer, base.Add(2*time.Minute), "dm-foreign")

	dmPage, err := repo.DMHistoryPage(ctx, teacher, peer, &dmSecond, 10)
	if err != nil {
		t.Fatalf("same-pair cursor: %v", err)
	}
	if got := messageContents(dmPage); fmt.Sprint(got) != fmt.Sprint([]string{"dm-first"}) {
		t.Fatalf("same-pair page: got %v want [dm-first]", got)
	}
	if _, err := repo.DMHistoryPage(ctx, teacher, peer, &dmForeign, 10); !errors.Is(err, ErrInvalidCursor) {
		t.Fatalf("foreign dm cursor: got %v want ErrInvalidCursor", err)
	}
}

func TestRepository_DMHistoryPage_UnorderedPairBothDirections(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	a := seedUser(t, repo, "dm-a")
	b := seedUser(t, repo, "dm-b")
	c := seedUser(t, repo, "dm-c")
	base := time.Now().UTC().Add(-time.Hour).Truncate(time.Microsecond)

	seedMessage(t, repo, a, nil, &b, base, "a-to-b")
	seedMessage(t, repo, b, nil, &a, base.Add(time.Minute), "b-to-a")
	seedMessage(t, repo, a, nil, &c, base.Add(2*time.Minute), "a-to-c-decoy")

	forward, err := repo.DMHistoryPage(ctx, a, b, nil, 50)
	if err != nil {
		t.Fatalf("forward pair page: %v", err)
	}
	if got := messageContents(forward); fmt.Sprint(got) != fmt.Sprint([]string{"b-to-a", "a-to-b"}) {
		t.Fatalf("pair history must contain both directions DESC: got %v", got)
	}

	reverse, err := repo.DMHistoryPage(ctx, b, a, nil, 50)
	if err != nil {
		t.Fatalf("reverse pair page: %v", err)
	}
	if got := messageContents(reverse); fmt.Sprint(got) != fmt.Sprint([]string{"b-to-a", "a-to-b"}) {
		t.Fatalf("pair history must be direction-agnostic: got %v", got)
	}
}

func TestRepository_InsertMessageRead_IdempotentFact(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	sender := seedUser(t, repo, "read-sender")
	reader := seedUser(t, repo, "read-reader")
	circle := seedCircle(t, repo, "Read Circle", sender)
	seedMember(t, repo, circle, sender, "teacher", time.Now().UTC().Add(-time.Hour))
	messageID := seedMessage(t, repo, sender, &circle, nil, time.Now().UTC().Add(-time.Minute), "read me")

	results := make([]bool, 0, 2)
	for i := 0; i < 2; i++ {
		if err := repo.WithTx(ctx, func(tx *Tx) error {
			inserted, err := tx.InsertMessageRead(ctx, messageID, reader)
			if err != nil {
				return err
			}
			results = append(results, inserted)
			return nil
		}); err != nil {
			t.Fatalf("read insert %d: %v", i+1, err)
		}
	}

	if len(results) != 2 || !results[0] || results[1] {
		t.Fatalf("read inserts must be [true false], got %v", results)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM message_reads WHERE message_id = $1 AND user_id = $2`, messageID, reader); n != 1 {
		t.Fatalf("unique read fact: got %d rows want 1", n)
	}
}

func TestRepository_Upload_AttachOnceOnly(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	uploader := seedUser(t, repo, "upload-uploader")
	circle := seedCircle(t, repo, "Upload Circle", uploader)

	staged, err := repo.InsertUpload(ctx, Upload{
		UploaderID:            uploader,
		AuthorizationCircleID: circle,
		ObjectKey:             "chat/upload-circle/photo.png",
		MIMEType:              "image/png",
		OriginalFileName:      "photo.png",
		SizeBytes:             2048,
	})
	if err != nil {
		t.Fatalf("stage upload: %v", err)
	}
	if staged.ID == uuid.Nil || staged.State != UploadStateStaged {
		t.Fatalf("staged upload projection: %+v", staged)
	}

	var attached Upload
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		upload, err := tx.AttachUpload(ctx, staged.ID)
		if err != nil {
			return err
		}
		attached = upload
		return nil
	}); err != nil {
		t.Fatalf("attach upload: %v", err)
	}
	if attached.State != UploadStateAttached {
		t.Fatalf("attached state: got %q want attached", attached.State)
	}

	err = repo.WithTx(ctx, func(tx *Tx) error {
		_, err := tx.AttachUpload(ctx, staged.ID)
		return err
	})
	if !errors.Is(err, ErrUploadNotStaged) {
		t.Fatalf("second attach must be rejected, got %v", err)
	}

	var state string
	if err := repo.pool.QueryRow(ctx, `SELECT state FROM chat_uploads WHERE id = $1`, staged.ID).Scan(&state); err != nil {
		t.Fatalf("reread upload state: %v", err)
	}
	if state != "attached" {
		t.Fatalf("persisted state after double attach: got %q want attached", state)
	}
}

func TestRepository_ClaimOutboxEvents_ClaimsDueAndIncrementsAttempts(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	sender := seedUser(t, repo, "claim-sender")
	circle := seedCircle(t, repo, "Claim Circle", sender)
	seedMember(t, repo, circle, sender, "teacher", time.Now().UTC().Add(-time.Hour))
	due := time.Now().UTC().Add(-time.Minute)
	future := time.Now().UTC().Add(time.Minute)
	m1 := seedMessage(t, repo, sender, &circle, nil, due, "claim-1")
	m2 := seedMessage(t, repo, sender, &circle, nil, due, "claim-2")
	e1 := seedOutboxEvent(t, repo, m1, "chat.message", nil, due)
	e2 := seedOutboxEvent(t, repo, m2, "chat.message", nil, due)
	seedOutboxEvent(t, repo, m2, "chat.message_read", &sender, future)

	claimed, err := repo.ClaimOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatalf("claim outbox: %v", err)
	}
	if len(claimed) != 2 {
		t.Fatalf("claim must return the two due events, got %d", len(claimed))
	}
	claimedIDs := map[uuid.UUID]bool{}
	for _, event := range claimed {
		claimedIDs[event.EventID] = true
		if event.AttemptCount != 1 {
			t.Fatalf("claim must increment attempt_count to 1, got %d", event.AttemptCount)
		}
		if event.State != OutboxStatePending {
			t.Fatalf("claimed state: got %q want pending", event.State)
		}
	}
	if !claimedIDs[e1] || !claimedIDs[e2] {
		t.Fatalf("claim returned wrong events: got %v want %s and %s", claimedIDs, e1, e2)
	}

	// The claim leases rows by pushing available_at forward, so an immediate
	// reclaim must find nothing (SKIP LOCKED mutual exclusion, sequentially).
	reclaimed, err := repo.ClaimOutboxEvents(ctx, 10)
	if err != nil {
		t.Fatalf("reclaim outbox: %v", err)
	}
	if len(reclaimed) != 0 {
		t.Fatalf("immediate reclaim must be empty, got %d events", len(reclaimed))
	}
}

func TestRepository_InsertModerationAudit_AppendOnly(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "audit-teacher")
	student := seedUser(t, repo, "audit-student")
	circle := seedCircle(t, repo, "Audit Circle", teacher)
	seedMember(t, repo, circle, teacher, "teacher", time.Now().UTC().Add(-time.Hour))
	seedMember(t, repo, circle, student, "student", time.Now().UTC().Add(-time.Hour))
	messageID := seedMessage(t, repo, student, &circle, nil, time.Now().UTC().Add(-time.Minute), "to be moderated")

	var audit ModerationAudit
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		recorded, err := tx.InsertModerationAudit(ctx, ModerationAudit{
			MessageID: messageID,
			CircleID:  circle,
			ActorID:   teacher,
			Action:    ModerationActionTeacherDelete,
		})
		if err != nil {
			return err
		}
		audit = recorded
		return nil
	}); err != nil {
		t.Fatalf("insert moderation audit: %v", err)
	}

	if audit.ID == uuid.Nil || audit.OccurredAt.IsZero() || audit.Action != ModerationActionTeacherDelete {
		t.Fatalf("audit projection incomplete: %+v", audit)
	}
	if n := countRows(t, repo, `SELECT COUNT(*) FROM message_moderation_audits WHERE message_id = $1`, messageID); n != 1 {
		t.Fatalf("moderation audit count: got %d want 1", n)
	}
}

// TestRepository_UploadQueries pins the T044 upload SQL against the real
// schema: the rolling-hour budget counts only recent staged and attached
// rows, DM eligibility resolves qualifying role pairs in both directions
// while teacher-teacher and archived-only pairs never qualify, message
// renewal loads only messages with attached uploads, and the attach lock
// loads the locked row or denies non-enumeratingly.
func TestRepository_UploadQueries(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "uq-teacher")
	student := seedUser(t, repo, "uq-student")
	supervisor := seedUser(t, repo, "uq-supervisor")
	otherTeacher := seedUser(t, repo, "uq-other")
	joinedAt := time.Now().UTC().Add(-time.Hour)

	qualifying := seedCircle(t, repo, "UQ Qualifying", teacher)
	seedMember(t, repo, qualifying, teacher, "teacher", joinedAt)
	seedMember(t, repo, qualifying, student, "student", joinedAt)
	teacherOnly := seedCircle(t, repo, "UQ Teacher Teacher", otherTeacher)
	seedMember(t, repo, teacherOnly, otherTeacher, "teacher", joinedAt)
	seedMember(t, repo, teacherOnly, teacher, "teacher", joinedAt)
	archived := seedCircle(t, repo, "UQ Archived", otherTeacher)
	seedMember(t, repo, archived, supervisor, "supervisor", joinedAt)
	seedMember(t, repo, archived, student, "student", joinedAt)
	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived = TRUE WHERE id = $1`, archived); err != nil {
		t.Fatalf("archive circle: %v", err)
	}

	if id, ok, err := repo.FindQualifyingDMCircle(ctx, teacher, student); err != nil || !ok || id != qualifying {
		t.Fatalf("teacher-student eligibility: got (%s, %v, %v) want (%s, true, nil)", id, ok, err, qualifying)
	}
	if _, ok, err := repo.FindQualifyingDMCircle(ctx, student, teacher); err != nil || !ok {
		t.Fatalf("reverse direction must qualify: got (%v, %v)", ok, err)
	}
	if _, ok, err := repo.FindQualifyingDMCircle(ctx, teacher, otherTeacher); err != nil || ok {
		t.Fatalf("teacher-teacher must never qualify: got (%v, %v)", ok, err)
	}
	if _, ok, err := repo.FindQualifyingDMCircle(ctx, supervisor, student); err != nil || ok {
		t.Fatalf("archived-only supervisor-student must not qualify: got (%v, %v)", ok, err)
	}

	seedVoiceUpload := func(key string, id uuid.UUID) Upload {
		t.Helper()
		upload, err := repo.InsertUpload(ctx, Upload{
			ID:                    id,
			UploaderID:            teacher,
			AuthorizationCircleID: qualifying,
			ObjectKey:             key,
			MIMEType:              "audio/ogg",
			OriginalFileName:      "note.ogg",
			SizeBytes:             1024,
			DurationSeconds:       30,
		})
		if err != nil {
			t.Fatalf("seed upload %s: %v", key, err)
		}
		return upload
	}

	// The caller-pinned identity must survive staging so the object key
	// derivation chat/<upload id> stays exact.
	pinned := uuid.New()
	if staged := seedVoiceUpload("chat/uq/pinned.ogg", pinned); staged.ID != pinned || staged.State != UploadStateStaged {
		t.Fatalf("pinned staged upload: got (%s, %q) want (%s, staged)", staged.ID, staged.State, pinned)
	}
	old := seedVoiceUpload("chat/uq/old.ogg", uuid.Nil)
	if _, err := repo.pool.Exec(ctx, `UPDATE chat_uploads SET created_at = NOW() - INTERVAL '2 hours' WHERE id = $1`, old.ID); err != nil {
		t.Fatalf("backdate staged upload: %v", err)
	}
	revoked := seedVoiceUpload("chat/uq/revoked.ogg", uuid.Nil)
	if _, err := repo.pool.Exec(ctx, `UPDATE chat_uploads SET state = 'revoked', updated_at = NOW() WHERE id = $1`, revoked.ID); err != nil {
		t.Fatalf("revoke staged upload: %v", err)
	}
	attachable := seedVoiceUpload("chat/uq/attach.ogg", uuid.Nil)
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		_, err := tx.AttachUpload(ctx, attachable.ID)
		return err
	}); err != nil {
		t.Fatalf("attach upload: %v", err)
	}

	// Recent staged and attached rows count; the window excludes the old row
	// and the state filter excludes the revoked row (FR-022).
	count, err := repo.CountRecentUploads(ctx, teacher, time.Now().UTC().Add(-time.Hour))
	if err != nil {
		t.Fatalf("count recent uploads: %v", err)
	}
	if count != 2 {
		t.Fatalf("rolling-hour budget: got %d want 2 (staged + attached only)", count)
	}

	// Renewal join: text messages and unknown ids are invisible; a message
	// with its attached upload loads both projections.
	textMessage := seedMessage(t, repo, teacher, &qualifying, nil, time.Now().UTC(), "plain text")
	if _, _, err := repo.FindMessageUpload(ctx, textMessage); !errors.Is(err, ErrMessageNotVisible) {
		t.Fatalf("text message renewal: got %v want ErrMessageNotVisible", err)
	}
	if _, _, err := repo.FindMessageUpload(ctx, uuid.New()); !errors.Is(err, ErrMessageNotVisible) {
		t.Fatalf("unknown message renewal: got %v want ErrMessageNotVisible", err)
	}
	var mediaMessage uuid.UUID
	if err := repo.pool.QueryRow(ctx, `
		INSERT INTO messages (dm_recipient_id, sender_id, idempotency_key, message_type, upload_id)
		VALUES ($1, $2, $3, 'voice', $4)
		RETURNING id
	`, student, teacher, "uq-media-"+uuid.NewString()[:8], attachable.ID).Scan(&mediaMessage); err != nil {
		t.Fatalf("seed media message: %v", err)
	}
	msg, upload, err := repo.FindMessageUpload(ctx, mediaMessage)
	if err != nil {
		t.Fatalf("load media message upload: %v", err)
	}
	if msg.Type != MessageTypeVoice || msg.UploadID == nil || *msg.UploadID != attachable.ID {
		t.Fatalf("media message projection: got type %q upload %v", msg.Type, msg.UploadID)
	}
	if upload.ID != attachable.ID || upload.State != UploadStateAttached || upload.DurationSeconds != 30 {
		t.Fatalf("attached upload projection: got (%s, %q, %d)", upload.ID, upload.State, upload.DurationSeconds)
	}

	// The attach lock loads the locked staged row; a missing upload denies
	// non-enumeratingly.
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		locked, err := tx.LoadUploadForUpdate(ctx, pinned)
		if err != nil {
			return err
		}
		if locked.ID != pinned || locked.State != UploadStateStaged {
			t.Fatalf("locked upload: got (%s, %q)", locked.ID, locked.State)
		}
		return nil
	}); err != nil {
		t.Fatalf("lock upload for attach: %v", err)
	}
	if err := repo.WithTx(ctx, func(tx *Tx) error {
		_, err := tx.LoadUploadForUpdate(ctx, uuid.New())
		return err
	}); !errors.Is(err, ErrUploadNotAttachable) {
		t.Fatalf("missing upload lock: got %v want ErrUploadNotAttachable", err)
	}
}

func TestClosedActorChatMembershipLookups(t *testing.T) {
	ctx := context.Background()
	repo := newChatRepo(t)
	actor := seedUser(t, repo, "closed")
	peer := seedUser(t, repo, "peer")
	circle := seedCircle(t, repo, "closed actor circle", actor)
	seedMember(t, repo, circle, actor, "teacher", time.Now().Add(-time.Hour))
	seedMember(t, repo, circle, peer, "student", time.Now().Add(-time.Hour))
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name, query   string
		first, second uuid.UUID
	}{
		{"group mutation", lockActiveCircleMemberQuery, circle, actor},
		{"pin actor", lockCirclePinActorQuery, circle, actor},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			active, err := repo.pool.Query(ctx, tc.query, tc.first, tc.second)
			if err != nil {
				t.Fatal(err)
			}
			if !active.Next() {
				t.Fatalf("active actor denied: %v", active.Err())
			}
			active.Close()
			if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			rows, err := repo.pool.Query(ctx, tc.query, tc.first, tc.second)
			if err != nil {
				t.Fatal(err)
			}
			defer rows.Close()
			if rows.Next() {
				t.Fatal("closed actor retained chat authorization")
			}
			if err := rows.Err(); err != nil {
				t.Fatal(err)
			}
		})
	}
}

func TestClosedChatActorCannotReadOrAuthorizeDirect(t *testing.T) {
	ctx := context.Background()
	repo := newChatRepo(t)
	actor := seedUser(t, repo, "closed-read")
	peer := seedUser(t, repo, "peer-read")
	circle := seedCircle(t, repo, "closed read circle", actor)
	seedMember(t, repo, circle, actor, "teacher", time.Now().Add(-time.Hour))
	seedMember(t, repo, circle, peer, "student", time.Now().Add(-time.Hour))
	group := seedMessage(t, repo, peer, &circle, nil, time.Now(), "hello")
	direct := seedMessage(t, repo, peer, nil, &actor, time.Now(), "hello")
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name, query string
		args        []any
	}{
		{"group history", groupHistoryPageQuery, []any{circle, actor, nil, nil, 10}},
		{"group search", groupSearchPageQuery, []any{circle, actor, "hello", nil, 10}},
		{"group read", lockVisibleGroupMessageForReadQuery, []any{circle, actor, group}},
		{"direct read", lockEligibleDirectMessageForReadQuery, []any{actor, peer, direct}},
		{"direct history", dmHistoryPageQuery, []any{actor, peer, nil, nil, 10}},
		{"direct reply", lockVisibleDirectReplyTargetQuery, []any{actor, peer, direct}},
		{"direct preview", findVisibleDirectReplyPreviewQuery, []any{direct, actor, peer}},
		{"direct lock", lockQualifyingDMCircleQuery, []any{actor, peer}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			active, err := repo.pool.Query(ctx, tc.query, tc.args...)
			if err != nil {
				t.Fatal(err)
			}
			if !active.Next() {
				t.Fatalf("active actor denied: %v", active.Err())
			}
			active.Close()
			if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			rows, err := repo.pool.Query(ctx, tc.query, tc.args...)
			if err != nil {
				t.Fatal(err)
			}
			defer rows.Close()
			if rows.Next() {
				t.Fatal("closed actor retained chat access")
			}
			if err := rows.Err(); err != nil {
				t.Fatal(err)
			}
		})
	}
	if _, err := NewDirectService(repo, nil).History(ctx, actor, peer, nil, 10); !errors.Is(err, ErrDMNotEligible) {
		t.Fatalf("closed actor authorization = %v", err)
	}
}

func TestClosedActorCannotChangeGroupPin(t *testing.T) {
	ctx := context.Background()
	repo := newChatRepo(t)
	actor := seedUser(t, repo, "closed-pin")
	circle := seedCircle(t, repo, "closed pin circle", actor)
	seedMember(t, repo, circle, actor, "teacher", time.Now().Add(-time.Hour))
	msg := seedMessage(t, repo, actor, &circle, nil, time.Now(), "hello")
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
		t.Fatal(err)
	}
	for _, query := range []string{pinVisibleGroupMessageQuery, unpinVisibleGroupMessageQuery} {
		if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, actor); err != nil {
			t.Fatal(err)
		}
		if query == unpinVisibleGroupMessageQuery {
			if _, err := repo.pool.Exec(ctx, `UPDATE messages SET is_pinned=true, pinned_by=$2::uuid, pinned_at=NOW() WHERE id=$1::uuid`, msg, actor); err != nil {
				t.Fatal(err)
			}
		}
		active, err := repo.pool.Query(ctx, query, circle, actor, msg)
		if err != nil {
			t.Fatal(err)
		}
		if !active.Next() {
			t.Fatalf("active actor could not change pin: %v", active.Err())
		}
		active.Close()
		if query == pinVisibleGroupMessageQuery {
			if _, err := repo.pool.Exec(ctx, `UPDATE messages SET is_pinned=false, pinned_by=NULL, pinned_at=NULL WHERE id=$1::uuid`, msg); err != nil {
				t.Fatal(err)
			}
		} else if _, err := repo.pool.Exec(ctx, `UPDATE messages SET is_pinned=true, pinned_by=$2::uuid, pinned_at=NOW() WHERE id=$1::uuid`, msg, actor); err != nil {
			t.Fatal(err)
		}
		if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
			t.Fatal(err)
		}
		rows, err := repo.pool.Query(ctx, query, circle, actor, msg)
		if err != nil {
			t.Fatal(err)
		}
		if rows.Next() {
			t.Error("closed actor changed a pin")
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		rows.Close()
	}
}

func TestClosedSenderCannotListReadReceipts(t *testing.T) {
	ctx := context.Background()
	repo := newChatRepo(t)
	actor := seedUser(t, repo, "closed-receipts")
	peer := seedUser(t, repo, "receipt-peer")
	circle := seedCircle(t, repo, "receipt circle", actor)
	seedMember(t, repo, circle, actor, "teacher", time.Now().Add(-time.Hour))
	seedMember(t, repo, circle, peer, "student", time.Now().Add(-time.Hour))
	group := seedMessage(t, repo, actor, &circle, nil, time.Now(), "group")
	direct := seedMessage(t, repo, actor, nil, &peer, time.Now(), "direct")
	if _, err := repo.pool.Exec(ctx, `INSERT INTO message_reads (message_id, user_id) VALUES ($1::uuid,$3::uuid),($2::uuid,$3::uuid)`, group, direct, peer); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		query   string
		message uuid.UUID
	}{{groupMessageReadReceiptsQuery, group}, {directMessageReadReceiptsQuery, direct}} {
		if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, actor); err != nil {
			t.Fatal(err)
		}
		active, err := repo.pool.Query(ctx, tc.query, tc.message, actor)
		if err != nil {
			t.Fatal(err)
		}
		if !active.Next() {
			t.Fatalf("active sender could not read receipts: %v", active.Err())
		}
		active.Close()
		if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
			t.Fatal(err)
		}
		rows, err := repo.pool.Query(ctx, tc.query, tc.message, actor)
		if err != nil {
			t.Fatal(err)
		}
		if rows.Next() {
			t.Error("closed sender received read receipts")
		}
		if err := rows.Err(); err != nil {
			t.Fatal(err)
		}
		rows.Close()
	}
}
