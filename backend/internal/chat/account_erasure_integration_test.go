//go:build integration

package chat

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type erasureFixture struct {
	repo                    *Repository
	leaving, staying, group uuid.UUID
}

func newErasureFixture(t *testing.T) *erasureFixture {
	t.Helper()
	f := &erasureFixture{repo: newChatRepo(t)}
	f.leaving, f.staying = seedUser(t, f.repo, "leaving"), seedUser(t, f.repo, "staying")
	f.group = seedCircle(t, f.repo, "Erasure Circle", f.staying)
	joined := time.Now().UTC().Add(-time.Hour)
	seedMember(t, f.repo, f.group, f.leaving, "student", joined)
	seedMember(t, f.repo, f.group, f.staying, "teacher", joined)
	return f
}

func (f *erasureFixture) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := f.repo.pool.Exec(context.Background(), sql, args...); err != nil {
		t.Fatalf("%v\n%s", err, sql)
	}
}

// erase runs the chat part in its own transaction, then marks the account.
func (f *erasureFixture) erase(t *testing.T) {
	t.Helper()
	err := pgx.BeginFunc(context.Background(), f.repo.pool, func(tx pgx.Tx) error {
		return EraseMessagesAndUploads(context.Background(), tx, f.leaving.String())
	})
	if err != nil {
		t.Fatalf("EraseMessagesAndUploads: %v", err)
	}
	f.exec(t, `UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW() WHERE id = $1`, f.leaving)
}

func (f *erasureFixture) stayingGroupHistory(t *testing.T) []Message {
	t.Helper()
	page, err := f.repo.GroupHistoryPage(context.Background(), f.group, f.staying, nil, 50)
	if err != nil {
		t.Fatalf("group history: %v", err)
	}
	return page
}

// FR-046: nothing the person wrote is reachable by the people who could read it.
func TestEraseMessagesAndUploads_LeavesNoReadableText(t *testing.T) {
	ctx := context.Background()
	f := newErasureFixture(t)
	sent := time.Now().UTC().Add(-time.Minute)
	private := seedMessage(t, f.repo, f.leaving, &f.group, nil, sent, "secret group")
	pinned := seedMessage(t, f.repo, f.leaving, &f.group, nil, sent, "secret pinned")
	f.exec(t, `UPDATE messages SET is_pinned = TRUE, pinned_by = $2, pinned_at = NOW() WHERE id = $1`, pinned, f.staying)
	removed := seedMessage(t, f.repo, f.leaving, &f.group, nil, sent, "secret removed")
	f.exec(t, `UPDATE messages SET deleted_at = $2 WHERE id = $1`, removed, sent)
	seedMessage(t, f.repo, f.leaving, nil, &f.staying, sent, "secret direct")
	reply := seedMessage(t, f.repo, f.staying, &f.group, nil, sent, "public answer")
	f.exec(t, `UPDATE messages SET reply_to_id = $2 WHERE id = $1`, reply, private)
	directReply := seedMessage(t, f.repo, f.staying, nil, &f.leaving, sent, "public direct")
	f.exec(t, `UPDATE messages SET reply_to_id = (SELECT id FROM messages WHERE content = 'secret direct') WHERE id = $1`, directReply)
	if got := len(f.stayingGroupHistory(t)); got != 3 {
		t.Fatalf("seeded history shows %d messages, want 3", got)
	}

	f.erase(t)

	history := f.stayingGroupHistory(t)
	direct, err := f.repo.DMHistoryPage(ctx, f.staying, f.leaving, nil, 50)
	if err != nil {
		t.Fatal(err)
	}
	for name, page := range map[string][]Message{"group": history, "direct": direct} {
		if len(page) != 1 || page[0].SenderID != f.staying || page[0].Content == "" {
			t.Fatalf("%s history = %+v, want only the other person's message", name, page)
		}
		if err := f.repo.hydrateReplyPreviews(ctx, f.staying, page); err != nil {
			t.Fatal(err)
		}
		if preview := page[0].ReplyPreview; preview == nil || !preview.Deleted || preview.Preview != "" {
			t.Errorf("%s reply preview = %+v, want a deleted message without text", name, preview)
		}
	}
	found, err := f.repo.GroupSearchPage(ctx, f.group, f.staying, "secret", nil, 50)
	if err != nil || len(found) != 0 {
		t.Errorf("search = %v, %v; want nothing", found, err)
	}
	pins, err := f.repo.ListPinnedMessages(ctx, f.group, f.staying)
	if err != nil || len(pins) != 0 {
		t.Errorf("pins = %v, %v; want none", pins, err)
	}
	if left := countRows(t, f.repo, `SELECT count(*) FROM messages WHERE sender_id = $1
		AND (content IS NOT NULL OR search_vector <> ''::tsvector OR deleted_at IS NULL)`, f.leaving); left != 0 {
		t.Errorf("%d stored messages still have text or are active", left)
	}
	if kept := countRows(t, f.repo, `SELECT count(*) FROM messages WHERE id = $1 AND deleted_at = $2`, removed, sent); kept != 1 {
		t.Error("erasure moved the time an older deletion happened")
	}
}

func TestEraseMessagesAndUploads_FollowsTheCallersTransaction(t *testing.T) {
	f := newErasureFixture(t)
	seedMessage(t, f.repo, f.leaving, &f.group, nil, time.Now().UTC(), "still here")
	stop := errors.New("a later step failed")
	err := pgx.BeginFunc(context.Background(), f.repo.pool, func(tx pgx.Tx) error {
		if err := EraseMessagesAndUploads(context.Background(), tx, f.leaving.String()); err != nil {
			return err
		}
		return stop
	})
	if !errors.Is(err, stop) {
		t.Fatalf("transaction = %v, want %v", err, stop)
	}
	if got := f.stayingGroupHistory(t); len(got) != 1 || got[0].Content != "still here" {
		t.Fatalf("history after the rollback = %+v", got)
	}
}

// Files of sent, deleted, and never-sent uploads all go. Files of anybody whose
// account is not erased stay.
func TestUploadPurger_PurgesOnlyFilesOfErasedAccounts(t *testing.T) {
	ctx := context.Background()
	f := newErasureFixture(t)
	upload := func(owner uuid.UUID, state string) string {
		id := uuid.New()
		f.exec(t, `INSERT INTO chat_uploads (id, uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
			VALUES ($1, $2, $3, $4, 'image/png', 'family photo.png', 10, $5)`, id, owner, f.group, chatObjectKey(id), state)
		return chatObjectKey(id)
	}
	want := []string{upload(f.leaving, "attached"), upload(f.leaving, "staged"), upload(f.leaving, "revoked")}
	upload(f.staying, "attached")
	store := &perKeyFailStore{failing: map[string]error{}}
	purger := NewUploadPurger(f.repo, NewMediaStore(store, 5*time.Second))
	if ids, err := purger.ListErasedUploads(ctx, nil, 10); err != nil || len(ids) != 0 {
		t.Fatalf("uploads to purge before erasure = %v, %v; want none", ids, err)
	}

	f.erase(t)

	if left := countRows(t, f.repo, `SELECT count(*) FROM chat_uploads WHERE uploader_id = $1 AND (state <> 'revoked' OR original_file_name <> 'erased')`, f.leaving); left != 0 {
		t.Errorf("%d uploads keep a file name or can still be used", left)
	}
	ids, err := purger.ListErasedUploads(ctx, nil, 10)
	if err != nil || len(ids) != 3 {
		t.Fatalf("uploads to purge = %v, %v; want 3", ids, err)
	}
	if next, err := purger.ListErasedUploads(ctx, &ids[1], 10); err != nil || len(next) != 1 || next[0] != ids[2] {
		t.Errorf("page after the second upload = %v, %v; want the third", next, err)
	}

	outage := errors.New("storage unavailable")
	stuck := chatObjectKey(uuid.MustParse(ids[0]))
	store.failing[stuck] = outage
	for _, id := range ids {
		err := purger.PurgeUpload(ctx, id)
		if failed := chatObjectKey(uuid.MustParse(id)) == stuck; failed != errors.Is(err, outage) || !failed && err != nil {
			t.Errorf("PurgeUpload = %v, storage failing: %t", err, failed)
		}
	}
	if left, err := purger.ListErasedUploads(ctx, nil, 10); err != nil || !slices.Equal(left, ids[:1]) {
		t.Errorf("uploads left after one failure = %v, %v; want %v", left, err, ids[:1])
	}
	if owners, err := purger.AccountsWithErasedUploads(ctx); err != nil || !slices.Equal(owners, []string{f.leaving.String()}) {
		t.Errorf("accounts with files left = %v, %v", owners, err)
	}

	delete(store.failing, stuck)
	if err := purger.PurgeUpload(ctx, ids[0]); err != nil {
		t.Fatalf("retry: %v", err)
	}
	if owners, err := purger.AccountsWithErasedUploads(ctx); err != nil || len(owners) != 0 {
		t.Errorf("accounts with files left = %v, %v; want none", owners, err)
	}
	slices.Sort(want)
	slices.Sort(store.purged)
	if !slices.Equal(slices.Compact(store.purged), want) {
		t.Errorf("purged objects = %v, want %v", store.purged, want)
	}
}

// A wrong ID must never destroy the file of somebody whose account exists.
func TestUploadPurger_RefusesAnUploadOfAnOpenAccount(t *testing.T) {
	f := newErasureFixture(t)
	id := uuid.New()
	f.exec(t, `INSERT INTO chat_uploads (id, uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
		VALUES ($1, $2, $3, $4, 'image/png', 'keep.png', 10, 'attached')`, id, f.staying, f.group, chatObjectKey(id))
	store := &perKeyFailStore{}
	if err := NewUploadPurger(f.repo, NewMediaStore(store, 5*time.Second)).PurgeUpload(context.Background(), id.String()); err == nil || len(store.purged) != 0 {
		t.Fatalf("PurgeUpload = %v, purged %v; want a refusal", err, store.purged)
	}
}

// Without chat storage configured, files must be reported as left, not as gone.
func TestUploadPurger_FailsWithoutStorage(t *testing.T) {
	f := newErasureFixture(t)
	id := uuid.New()
	f.exec(t, `INSERT INTO chat_uploads (id, uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
		VALUES ($1, $2, $3, $4, 'image/png', 'left.png', 10, 'attached')`, id, f.leaving, f.group, chatObjectKey(id))
	f.erase(t)
	purger := NewUploadPurger(f.repo, nil)
	if err := purger.PurgeUpload(context.Background(), id.String()); err == nil {
		t.Fatal("a purge without storage reported success")
	}
	if left, err := purger.ListErasedUploads(context.Background(), nil, 10); err != nil || len(left) != 1 {
		t.Fatalf("uploads left = %v, %v; want one", left, err)
	}
}

// The marker sweep would write a new delete marker for every purged file.
func TestMediaReconciler_SkipsPurgedFiles(t *testing.T) {
	f := newErasureFixture(t)
	upload := uuid.New()
	seedReconcilableMedia(t, f.repo, f.group, f.leaving, uuid.New(), upload)
	f.erase(t)
	store := &perKeyFailStore{}
	media := NewMediaStore(store, 5*time.Second)
	if err := NewUploadPurger(f.repo, media).PurgeUpload(context.Background(), upload.String()); err != nil {
		t.Fatal(err)
	}
	worker := NewMediaReconciler(f.repo, media)
	if err := worker.SweepRecent(context.Background()); err != nil {
		t.Fatal(err)
	}
	if finished, err := worker.SweepAll(context.Background(), 10); !finished || err != nil || len(store.applied) != 0 {
		t.Fatalf("sweep = %v, %v, markers written: %v; want none", finished, err, store.applied)
	}
}
