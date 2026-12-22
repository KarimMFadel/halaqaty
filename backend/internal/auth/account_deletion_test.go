package auth

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"sync"
	"testing"
	"time"

	firebase "firebase.google.com/go/v4"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

var stubEraseAfter = time.Date(2026, 10, 26, 12, 0, 0, 0, time.UTC)

type accountDeletionStoreStub struct {
	mu       sync.Mutex
	closeErr error
	clearErr error
	listErr  error
	pending  []PendingFirebaseDeletion
	closed   []string
	cleared  []PendingFirebaseDeletion
}

func (s *accountDeletionStoreStub) CloseAccount(_ context.Context, userID string, closure AccountClosure) (*time.Time, error) {
	s.closed = append(s.closed, userID)
	if s.closeErr != nil || closure.Kind == ClosureDeactivation {
		return nil, s.closeErr
	}
	return &stubEraseAfter, nil
}

func (s *accountDeletionStoreStub) AccountClosureStatus(context.Context, string) (AccountClosureStatus, error) {
	return AccountClosureStatus{}, nil
}

func (s *accountDeletionStoreStub) MarkFirebaseIdentityRemoved(context.Context, string, string) error {
	return nil
}

func (s *accountDeletionStoreStub) ClearDeletedAccountFirebaseUID(_ context.Context, userID, firebaseUID string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.cleared = append(s.cleared, PendingFirebaseDeletion{UserID: userID, FirebaseUID: firebaseUID})
	return s.clearErr
}

func (s *accountDeletionStoreStub) ListPendingFirebaseDeletions(_ context.Context, afterID *string, limit int) ([]PendingFirebaseDeletion, error) {
	if s.listErr != nil {
		return nil, s.listErr
	}
	var eligible []PendingFirebaseDeletion
	for _, deletion := range s.pending {
		if afterID == nil || deletion.UserID > *afterID {
			eligible = append(eligible, deletion)
			if len(eligible) == limit {
				break
			}
		}
	}
	return eligible, nil
}

func (s *accountDeletionStoreStub) ListDueErasures(context.Context, *string, int) ([]string, error) {
	return nil, nil
}

func (s *accountDeletionStoreStub) EraseAccount(context.Context, string) (bool, error) {
	return false, errors.New("no account is due")
}

func (s *accountDeletionStoreStub) OverdueErasures(context.Context, []string) (int, time.Duration, error) {
	return 0, 0, nil
}

// noUploads is the files step with nothing to do.
type noUploads struct{}

func (noUploads) ListErasedUploads(context.Context, *string, int) ([]string, error) { return nil, nil }
func (noUploads) PurgeUpload(context.Context, string) error                         { return nil }
func (noUploads) AccountsWithErasedUploads(context.Context) ([]string, error)       { return nil, nil }

func newErasureWorker(store AccountDeletionStore, admin FirebaseIdentityAdmin) *AccountDeletionService {
	service := NewAccountDeletionService(store, admin)
	service.SetErasedUploads(noUploads{})
	service.SetFirebaseProjectCheck(knownAccount{}, knownAccountUID)
	return service
}

// Without the files step an account would look finished while its files stay.
func TestAccountDeletionServiceReportsAMissingFilesStep(t *testing.T) {
	admin := &accountAdminStub{}
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
	service := NewAccountDeletionService(store, admin)
	service.SetFirebaseProjectCheck(knownAccount{}, knownAccountUID)
	if _, err := service.ReconcilePending(context.Background(), 1); err == nil {
		t.Fatal("a worker without the files step reported success")
	}
	if len(admin.uids) != 1 {
		t.Fatal("the missing step stopped the identity step")
	}
}

func TestAccountDeletionServiceRotatesPastFailingBatch(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{
		{UserID: "first", FirebaseUID: "uid-1"},
		{UserID: "second", FirebaseUID: "uid-2"},
		{UserID: "third", FirebaseUID: "uid-3"},
	}}
	admin := &accountAdminStub{err: errors.New("Firebase unavailable")}
	service := newErasureWorker(store, admin)
	if pending, err := service.ReconcilePending(context.Background(), 2); err != nil || pending != 2 {
		t.Fatalf("first page: pending=%d err=%v", pending, err)
	}
	if pending, err := service.ReconcilePending(context.Background(), 2); err != nil || pending != 1 {
		t.Fatalf("second page: pending=%d err=%v", pending, err)
	}
	if got := admin.uids; len(got) != 3 || got[2] != "uid-3" {
		t.Fatalf("later tombstone was starved: calls=%v", got)
	}
}

func TestAccountDeletionServiceRetryLogsSanitizedStage(t *testing.T) {
	var logs bytes.Buffer
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "local-user", FirebaseUID: "secret-firebase-uid"}}}
	service := newErasureWorker(store, &accountAdminStub{err: errors.New("provider included secret-firebase-uid")})
	service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))
	if pending, err := service.ReconcilePending(context.Background(), 1); err != nil || pending != 1 {
		t.Fatalf("retry: pending=%d err=%v", pending, err)
	}
	if !strings.Contains(logs.String(), `"operation_id":"local-user"`) ||
		!strings.Contains(logs.String(), `"stage":"firebase_identity_removal"`) ||
		!strings.Contains(logs.String(), `"failure_class":"provider"`) ||
		strings.Contains(logs.String(), "secret-firebase-uid") {
		t.Fatalf("unsafe or incomplete retry log: %s", logs.String())
	}
}

func TestAccountDeletionServiceReconcileCountsFailures(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{
		{UserID: "first", FirebaseUID: "first-uid"},
		{UserID: "second", FirebaseUID: "second-uid"},
	}}
	admin := &accountAdminStub{err: errors.New("Firebase unavailable")}
	service := newErasureWorker(store, admin)
	pending, err := service.ReconcilePending(context.Background(), 2)
	if err != nil || pending != 2 {
		t.Fatalf("reconcile failures: pending=%d err=%v", pending, err)
	}
	store.listErr = errors.New("db unavailable")
	if _, err := service.ReconcilePending(context.Background(), 2); err == nil || !strings.Contains(err.Error(), "list pending Firebase deletions") {
		t.Fatalf("list failure: %v", err)
	}
}

type accountAdminStub struct {
	mu   sync.Mutex
	err  error
	uids []string
}

func (s *accountAdminStub) DeleteUser(_ context.Context, uid string) error {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.uids = append(s.uids, uid)
	return s.err
}

func TestAccountDeletionServiceRequiresVerifiedRecentAuthTime(t *testing.T) {
	now := time.Date(2026, 9, 26, 12, 0, 0, 0, time.UTC)
	cases := []struct {
		name      string
		authTime  time.Time
		wantError bool
	}{
		{name: "five minute boundary is valid", authTime: now.Add(-5 * time.Minute)},
		{name: "older auth time is rejected", authTime: now.Add(-5*time.Minute - time.Second), wantError: true},
		{name: "future auth time is rejected", authTime: now.Add(time.Second), wantError: true},
		{name: "missing auth time is rejected", wantError: true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := &accountDeletionStoreStub{}
			admin := &accountAdminStub{}
			service := NewAccountDeletionService(store, admin)
			service.nowFn = func() time.Time { return now }
			_, err := service.Close(context.Background(), "user-id", tc.authTime, AccountClosure{Kind: ClosureDeletion})
			if tc.wantError != errors.Is(err, ErrRecentReauthentication) {
				t.Fatalf("Close error = %v, want recent-auth error=%v", err, tc.wantError)
			}
			if tc.wantError && (len(store.closed) != 0 || len(admin.uids) != 0) {
				t.Fatalf("stale or missing auth_time reached mutation: closed=%v firebase=%v", store.closed, admin.uids)
			}
		})
	}
}

type auditRecorder struct{ events []logging.AuditEvent }

func (r *auditRecorder) Log(_ context.Context, event logging.AuditEvent) {
	r.events = append(r.events, event)
}

// The identity must survive a closure, because the person may return.
func TestAccountDeletionServiceCloseAuditsOnlyCommittedClosures(t *testing.T) {
	for _, tc := range []struct {
		name       string
		kind       ClosureKind
		closeErr   error
		wantAction string
	}{
		{name: "deactivation", kind: ClosureDeactivation, wantAction: "account.deactivate"},
		{name: "deletion", kind: ClosureDeletion, wantAction: "account.delete_request"},
		{name: "refused", kind: ClosureDeletion, closeErr: ErrAccountActiveSession},
	} {
		t.Run(tc.name, func(t *testing.T) {
			admin, audit := &accountAdminStub{}, &auditRecorder{}
			service := NewAccountDeletionService(&accountDeletionStoreStub{closeErr: tc.closeErr}, admin)
			service.SetAuditLogger(audit)
			if _, err := service.Close(context.Background(), "user-id", time.Now(), AccountClosure{Kind: tc.kind}); !errors.Is(err, tc.closeErr) {
				t.Fatalf("Close = %v, want %v", err, tc.closeErr)
			}
			if len(admin.uids) != 0 {
				t.Fatalf("closing removed the sign-in identity: %v", admin.uids)
			}
			if tc.wantAction == "" {
				if len(audit.events) != 0 {
					t.Fatalf("a refused closure was audited: %v", audit.events)
				}
				return
			}
			if len(audit.events) != 1 || audit.events[0].Action != tc.wantAction || audit.events[0].ActorUserID != "user-id" || audit.events[0].Metadata != nil {
				t.Fatalf("audit events = %+v, want one %s with only the user ID", audit.events, tc.wantAction)
			}
		})
	}
}

// The stored UID refuses a registration whose token was checked just before the
// identity was deleted, so only a later "not found" answer may clear it.
func TestAccountDeletionServiceKeepsFirebaseUIDWhenRemovalJustHappened(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
	admin := &accountAdminStub{}
	if _, err := newErasureWorker(store, admin).ReconcilePending(context.Background(), 1); err != nil {
		t.Fatal(err)
	}
	if len(admin.uids) != 1 || len(store.cleared) != 0 {
		t.Fatalf("calls after removal: firebase=%v cleared=%v, want one removal and the UID kept", admin.uids, store.cleared)
	}
}

func TestAccountDeletionServiceReconcilesPendingIdentityRemoval(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
	admin := &accountAdminStub{}
	service := newErasureWorker(store, admin)

	pending, err := service.ReconcilePending(context.Background(), 10)
	if err != nil || pending != 0 {
		t.Fatalf("ReconcilePending: got (%d, %v), want no pending failures", pending, err)
	}
	if len(admin.uids) != 1 || len(store.cleared) != 0 {
		t.Fatalf("reconciliation calls: firebase=%v cleared=%v", admin.uids, store.cleared)
	}
}

func TestAccountDeletionServiceRetainsTombstoneDuringRetryOutage(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
	admin := &accountAdminStub{err: errors.New("firebase unavailable")}
	service := newErasureWorker(store, admin)

	for range 2 {
		pending, err := service.ReconcilePending(context.Background(), 1)
		if err != nil || pending != 1 {
			t.Fatalf("ReconcilePending: got (%d, %v), want one pending", pending, err)
		}
	}
	admin.mu.Lock()
	deletionCalls := len(admin.uids)
	admin.mu.Unlock()
	store.mu.Lock()
	clearedCalls := len(store.cleared)
	store.mu.Unlock()
	if deletionCalls != 2 || clearedCalls != 0 {
		t.Fatalf("retry outage calls: firebase=%d cleared=%d", deletionCalls, clearedCalls)
	}
}

func TestAccountDeletionServiceConcurrentReconciliationIsIdempotent(t *testing.T) {
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
	admin := &accountAdminStub{err: errors.New("firebase unavailable")}
	service := newErasureWorker(store, admin)

	var wg sync.WaitGroup
	for range 2 {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, _ = service.ReconcilePending(context.Background(), 1)
		}()
	}
	wg.Wait()
	admin.mu.Lock()
	deletionCalls := len(admin.uids)
	admin.mu.Unlock()
	store.mu.Lock()
	clearedCalls := len(store.cleared)
	store.mu.Unlock()
	if deletionCalls != 2 || clearedCalls != 0 {
		t.Fatalf("concurrent retry calls: firebase=%d cleared=%d", deletionCalls, clearedCalls)
	}
}

func TestAccountDeletionServiceTreatsFirebaseUserNotFoundAsRemoved(t *testing.T) {
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"error":{"message":"USER_NOT_FOUND"}}`))
	}))
	defer server.Close()
	t.Setenv("FIREBASE_AUTH_EMULATOR_HOST", strings.TrimPrefix(server.URL, "http://"))

	app, err := firebase.NewApp(context.Background(), &firebase.Config{ProjectID: "account-deletion-test"})
	if err != nil {
		t.Fatalf("create Firebase emulator app: %v", err)
	}
	admin, err := app.Auth(context.Background())
	if err != nil {
		t.Fatalf("create Firebase Auth client: %v", err)
	}
	store := &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "missing-user"}}}
	service := newErasureWorker(store, admin)

	pending, err := service.ReconcilePending(context.Background(), 1)
	if err != nil || pending != 0 {
		t.Fatalf("ReconcilePending: got (%d, %v), want missing Firebase identity cleared", pending, err)
	}
	if len(store.cleared) != 1 || store.cleared[0].FirebaseUID != "missing-user" {
		t.Fatalf("cleared identities: %v", store.cleared)
	}
}
