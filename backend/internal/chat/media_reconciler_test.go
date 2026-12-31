package chat

import (
	"context"
	"errors"
	"fmt"
	"sync"
	"testing"
	"testing/synctest"
	"time"

	"github.com/google/uuid"
)

// mediaSourceStub holds media messages in memory and selects them as the
// queries do.
type mediaSourceStub struct {
	mu       sync.Mutex
	messages []mediaStubMessage
	listErr  error
}

type mediaStubMessage struct {
	id      uuid.UUID
	sent    time.Time
	deleted time.Time
	purged  bool
}

func (s *mediaSourceStub) ListRecentMediaMessageIDs(_ context.Context, since time.Time) ([]string, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.listErr != nil {
		return nil, s.listErr
	}
	var ids []string
	for _, m := range s.messages {
		if !m.purged && (!m.sent.Before(since) || !m.deleted.Before(since)) {
			ids = append(ids, m.id.String())
		}
	}
	return ids, nil
}

func (s *mediaSourceStub) FindMediaReconciliationMessageIDs(_ context.Context, after *uuid.UUID, limit int) ([]uuid.UUID, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	var ids []uuid.UUID
	for _, m := range s.messages {
		if !m.purged && (after == nil || m.id.String() > after.String()) && len(ids) < limit {
			ids = append(ids, m.id)
		}
	}
	return ids, nil
}

func (s *mediaSourceStub) FindMediaReconciliationTarget(_ context.Context, id uuid.UUID) (MediaReconciliationTarget, error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, m := range s.messages {
		if m.id == id && !m.purged {
			return MediaReconciliationTarget{ObjectKey: chatObjectKey(id), Deleted: !m.deleted.IsZero()}, nil
		}
	}
	return MediaReconciliationTarget{}, ErrMessageNotVisible
}

// checkedStore records every check by object key. A nil gate never blocks.
type checkedStore struct {
	ObjectStore
	mu     sync.Mutex
	checks map[string]int
	err    error
	gate   chan struct{}
}

func (s *checkedStore) check(ctx context.Context, key string) error {
	if s.gate != nil {
		select {
		case <-s.gate:
		case <-ctx.Done():
			return ctx.Err()
		}
	}
	s.mu.Lock()
	defer s.mu.Unlock()
	s.checks[key]++
	return s.err
}

func (s *checkedStore) ApplyDeleteMarker(ctx context.Context, key string) error {
	return s.check(ctx, key)
}

func (s *checkedStore) RemoveLatestDeleteMarker(ctx context.Context, key string) error {
	return s.check(ctx, key)
}

// take returns the number of checks since the last call, in total and for id.
func (s *checkedStore) take(id uuid.UUID) (total, one int) {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, n := range s.checks {
		total += n
	}
	one = s.checks[chatObjectKey(id)]
	s.checks = map[string]int{}
	return total, one
}

func (s *checkedStore) fail(err error) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.err = err
}

func newMediaWorker(old int) (*MediaReconciler, *mediaSourceStub, *checkedStore) {
	source := &mediaSourceStub{}
	for i := range old {
		source.messages = append(source.messages, mediaStubMessage{
			id:   uuid.MustParse(fmt.Sprintf("00000000-0000-4000-8000-%012d", i)),
			sent: time.Now().Add(-30 * 24 * time.Hour),
		})
	}
	store := &checkedStore{checks: map[string]int{}}
	return &MediaReconciler{repo: source, store: NewMediaStore(store, time.Minute)}, source, store
}

func TestMediaReconciler_RunChecksOldMessagesOnceADay(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		const old = 3*MediaReconciliationBatch + 1
		worker, _, store := newMediaWorker(old)
		ctx, cancel := context.WithCancel(t.Context())
		stopped := make(chan struct{})
		go func() {
			defer close(stopped)
			worker.Run(ctx, func(err error) { t.Errorf("unexpected failure: %v", err) })
		}()
		synctest.Wait()
		if total, _ := store.take(uuid.Nil); total != old {
			t.Fatalf("first pass checked %d files, want %d", total, old)
		}
		time.Sleep(MediaFullPassInterval - time.Second)
		synctest.Wait()
		if total, _ := store.take(uuid.Nil); total != 0 {
			t.Fatalf("checked %d old files again within a day, want 0", total)
		}
		time.Sleep(2 * time.Second)
		synctest.Wait()
		if total, _ := store.take(uuid.Nil); total != old {
			t.Fatalf("the next day checked %d files, want %d", total, old)
		}
		cancel()
		<-stopped
	})
}

func TestMediaReconciler_RecentlyDeletedOldMessageIsCheckedWithinOneInterval(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		worker, source, store := newMediaWorker(10)
		ctx, cancel := context.WithCancel(t.Context())
		stopped := make(chan struct{})
		go func() {
			defer close(stopped)
			worker.Run(ctx, func(err error) { t.Errorf("unexpected failure: %v", err) })
		}()
		time.Sleep(5 * time.Hour)
		synctest.Wait()
		store.take(uuid.Nil)
		source.mu.Lock()
		source.messages[4].deleted = time.Now()
		id := source.messages[4].id
		source.mu.Unlock()
		time.Sleep(MediaReconciliationInterval)
		synctest.Wait()
		if total, one := store.take(id); one != 1 || total != 1 {
			t.Fatalf("checks = %d, of the deleted file %d; want only that file", total, one)
		}
		cancel()
		<-stopped
	})
}

// Every file must be checked after an outage of the store, although old
// messages left the recent window and the full pass moved on.
func TestMediaReconciler_StoreOutageIsRetriedInBatches(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		const old = 4 * MediaReconciliationBatch
		worker, _, store := newMediaWorker(old)
		store.fail(errors.New("store unavailable"))
		ctx, cancel := context.WithCancel(t.Context())
		stopped := make(chan struct{})
		var mu sync.Mutex
		reported := 0
		go func() {
			defer close(stopped)
			worker.Run(ctx, func(error) { mu.Lock(); reported++; mu.Unlock() })
		}()
		time.Sleep(3 * time.Hour)
		synctest.Wait()
		store.take(uuid.Nil)
		time.Sleep(MediaReconciliationInterval)
		synctest.Wait()
		if total, _ := store.take(uuid.Nil); total != MediaReconciliationBatch {
			t.Fatalf("one run during the outage tried %d files, want one batch of %d", total, MediaReconciliationBatch)
		}
		mu.Lock()
		if reported == 0 {
			t.Error("the outage was not reported")
		}
		mu.Unlock()
		store.fail(nil)
		time.Sleep(MediaReconciliationInterval)
		synctest.Wait()
		store.mu.Lock()
		if len(store.checks) != old {
			t.Errorf("checked %d files after the outage, want all %d", len(store.checks), old)
		}
		store.mu.Unlock()
		cancel()
		<-stopped
	})
}

func TestMediaReconciler_FailedListingIsRepeatedForTheSamePeriod(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		worker, source, store := newMediaWorker(1)
		if err := worker.SweepRecent(t.Context()); err != nil {
			t.Fatal(err)
		}
		source.messages[0].deleted = time.Now().Add(time.Second)
		source.listErr = errors.New("database unavailable")
		for range 3 {
			time.Sleep(time.Hour)
			if err := worker.SweepRecent(t.Context()); !errors.Is(err, source.listErr) {
				t.Fatalf("sweep = %v, want the listing failure", err)
			}
		}
		source.listErr = nil
		if err := worker.SweepRecent(t.Context()); err != nil {
			t.Fatal(err)
		}
		if total, _ := store.take(source.messages[0].id); total != 1 {
			t.Fatalf("checked %d files, want the one deleted meanwhile", total)
		}
	})
}

// A message can commit a little after a listing that did not see it.
func TestMediaReconciler_FindsAMessageThatCommittedLate(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		worker, source, store := newMediaWorker(0)
		if err := worker.SweepRecent(t.Context()); err != nil {
			t.Fatal(err)
		}
		late := uuid.New()
		source.messages = []mediaStubMessage{{id: late, sent: time.Now().Add(-3 * time.Minute)}}
		time.Sleep(MediaReconciliationInterval)
		if err := worker.SweepRecent(t.Context()); err != nil {
			t.Fatal(err)
		}
		if _, one := store.take(late); one != 1 {
			t.Fatalf("checked the late message %d times, want once", one)
		}
	})
}

// A file can be purged while its failed check still waits for another try.
func TestMediaReconciler_UnfinishedCheckLeavesAPurgedFileAlone(t *testing.T) {
	worker, source, store := newMediaWorker(1)
	source.messages[0].deleted = time.Now()
	store.fail(errors.New("store unavailable"))
	if err := worker.SweepRecent(t.Context()); err == nil {
		t.Fatal("the failed check must be reported")
	}
	store.fail(nil)
	store.take(uuid.Nil)
	source.messages[0].purged = true
	if err := worker.SweepRecent(t.Context()); err != nil {
		t.Fatal(err)
	}
	if total, _ := store.take(uuid.Nil); total != 0 {
		t.Fatal("a purged file was touched")
	}
}

func TestMediaReconciler_RunStopsDuringTheFirstPass(t *testing.T) {
	synctest.Test(t, func(t *testing.T) {
		worker, _, store := newMediaWorker(MediaReconciliationBatch)
		store.gate = make(chan struct{})
		ctx, cancel := context.WithCancel(t.Context())
		stopped := make(chan struct{})
		go func() {
			defer close(stopped)
			worker.Run(ctx, func(err error) { t.Errorf("a shutdown is not a failure: %v", err) })
		}()
		synctest.Wait()
		cancel()
		synctest.Wait()
		select {
		case <-stopped:
		default:
			t.Fatal("Run did not stop")
		}
	})
}
