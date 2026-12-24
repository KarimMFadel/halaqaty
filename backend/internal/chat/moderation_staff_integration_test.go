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

// F-022: staff remove a reported file; when the store fails the message stays.
func TestRemoveForStaffInTx_HidesTheFile(t *testing.T) {
	f := newErasureFixture(t)
	message, upload := uuid.New(), uuid.New()
	key := seedReconcilableMedia(t, f.repo, f.group, f.leaving, message, upload)
	store := &perKeyFailStore{failing: map[string]error{key: errors.New("store is down")}}
	service := NewModerationService(f.repo, NewMediaStore(store, time.Second))
	remove := func() (deleted bool, err error) {
		err = pgx.BeginFunc(context.Background(), f.repo.pool, func(tx pgx.Tx) error {
			return service.RemoveForStaffInTx(context.Background(), tx, f.staying, message)
		})
		if scanErr := f.repo.pool.QueryRow(context.Background(), `SELECT deleted_at IS NOT NULL FROM messages WHERE id = $1`, message).Scan(&deleted); scanErr != nil {
			t.Fatal(scanErr)
		}
		return deleted, err
	}
	if deleted, err := remove(); err == nil || deleted {
		t.Fatalf("while the store is down: deleted=%v err=%v", deleted, err)
	}
	delete(store.failing, key)
	if deleted, err := remove(); err != nil || !deleted {
		t.Fatalf("deleted=%v err=%v", deleted, err)
	}
	if !slices.Contains(store.applied, key) {
		t.Fatalf("hidden files = %v", store.applied)
	}
}
