package auth

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	firebase "firebase.google.com/go/v4"
	firebaseauth "firebase.google.com/go/v4/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

const knownAccountUID = "known-account-uid"

// knownAccount is a Firebase project that holds every account asked for.
type knownAccount struct{}

func (knownAccount) GetUser(_ context.Context, uid string) (*firebaseauth.UserRecord, error) {
	return &firebaseauth.UserRecord{UserInfo: &firebaseauth.UserInfo{UID: uid}}, nil
}

// accountLookupStub answers with its errors in turn, then finds the account.
type accountLookupStub struct {
	errs  []error
	calls int
}

func (s *accountLookupStub) GetUser(_ context.Context, uid string) (*firebaseauth.UserRecord, error) {
	s.calls++
	if len(s.errs) > 0 {
		err := s.errs[0]
		s.errs = s.errs[1:]
		return nil, err
	}
	return &firebaseauth.UserRecord{UserInfo: &firebaseauth.UserInfo{UID: uid}}, nil
}

// wrongProjectClient is a real Firebase client whose project holds no account,
// so it builds the same "not found" error a wrong project gives.
func wrongProjectClient(t *testing.T) *firebaseauth.Client {
	t.Helper()
	server := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
		w.Header().Set("Content-Type", "application/json")
		_, _ = w.Write([]byte(`{}`))
	}))
	t.Cleanup(server.Close)
	t.Setenv("FIREBASE_AUTH_EMULATOR_HOST", strings.TrimPrefix(server.URL, "http://"))
	app, err := firebase.NewApp(context.Background(), &firebase.Config{ProjectID: "wrong-project"})
	if err != nil {
		t.Fatal(err)
	}
	client, err := app.Auth(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	return client
}

func pendingIdentityStore() *accountDeletionStoreStub {
	return &accountDeletionStoreStub{pending: []PendingFirebaseDeletion{{UserID: "user-id", FirebaseUID: "firebase-user"}}}
}

// A wrong project answers "not found" for every identity, so the worker would
// clear the UIDs of people whose real identities stay (SP-005).
func TestErasureRefusesWhenTheKnownAccountIsMissing(t *testing.T) {
	var logs bytes.Buffer
	store, admin, erasureMetrics := pendingIdentityStore(), &accountAdminStub{}, &metrics.ErasureMetrics{}
	service := NewAccountDeletionService(store, admin)
	service.SetErasedUploads(noUploads{})
	service.SetErasureMetrics(erasureMetrics)
	service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))
	service.SetFirebaseProjectCheck(wrongProjectClient(t), knownAccountUID)

	_, err := service.ReconcilePending(context.Background(), 1)
	if !errors.Is(err, ErrFirebaseProjectUnconfirmed) {
		t.Fatalf("ReconcilePending = %v, want ErrFirebaseProjectUnconfirmed", err)
	}
	if len(admin.uids) != 0 || len(store.cleared) != 0 {
		t.Fatalf("erasure ran in an unconfirmed project: removed=%v cleared=%v", admin.uids, store.cleared)
	}
	if got := erasureMetrics.Summary().ProjectCheckFailures; got != 1 {
		t.Fatalf("ProjectCheckFailures = %d, want 1", got)
	}
	if !strings.Contains(logs.String(), `"msg":"account_erasure_firebase_project_unconfirmed"`) ||
		!strings.Contains(logs.String(), `"failure_class":"known_account_missing"`) ||
		strings.Contains(logs.String(), knownAccountUID) {
		t.Fatalf("unsafe or incomplete alert log: %s", logs.String())
	}
}

// Without a known account the check cannot pass, so erasure stays off.
func TestErasureRefusesWithoutAKnownAccount(t *testing.T) {
	for _, tc := range []struct {
		name   string
		lookup FirebaseAccountLookup
		uid    string
	}{
		{name: "nothing configured"},
		{name: "no UID", lookup: knownAccount{}},
		{name: "no client", uid: knownAccountUID},
	} {
		t.Run(tc.name, func(t *testing.T) {
			var logs bytes.Buffer
			admin := &accountAdminStub{}
			service := NewAccountDeletionService(pendingIdentityStore(), admin)
			service.SetErasedUploads(noUploads{})
			service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))
			if tc.lookup != nil || tc.uid != "" {
				service.SetFirebaseProjectCheck(tc.lookup, tc.uid)
			}
			if _, err := service.ReconcilePending(context.Background(), 1); !errors.Is(err, ErrFirebaseProjectUnconfirmed) {
				t.Fatalf("ReconcilePending = %v, want ErrFirebaseProjectUnconfirmed", err)
			}
			if len(admin.uids) != 0 {
				t.Fatalf("erasure ran without a check: %v", admin.uids)
			}
			if !strings.Contains(logs.String(), `"failure_class":"not_configured"`) {
				t.Fatalf("log does not say the check is not configured: %s", logs.String())
			}
		})
	}
}

// A Firebase outage is not proof of a wrong project: that run stops, and the
// next run checks again and goes on. Once found, the account is not looked up
// again.
func TestErasureChecksTheProjectUntilConfirmedThenOnlyOnce(t *testing.T) {
	var logs bytes.Buffer
	admin := &accountAdminStub{}
	lookup := &accountLookupStub{errs: []error{errors.New("Firebase unavailable")}}
	service := NewAccountDeletionService(pendingIdentityStore(), admin)
	service.SetErasedUploads(noUploads{})
	service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))
	service.SetFirebaseProjectCheck(lookup, knownAccountUID)

	if _, err := service.ReconcilePending(context.Background(), 1); !errors.Is(err, ErrFirebaseProjectUnconfirmed) {
		t.Fatalf("first run = %v, want ErrFirebaseProjectUnconfirmed", err)
	}
	if len(admin.uids) != 0 || !strings.Contains(logs.String(), `"failure_class":"provider"`) {
		t.Fatalf("outage run: removed=%v log=%s", admin.uids, logs.String())
	}
	for run := 2; run <= 3; run++ {
		if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
			t.Fatalf("run %d: %v", run, err)
		}
	}
	if lookup.calls != 2 || len(admin.uids) != 2 {
		t.Fatalf("lookups=%d removals=%v, want 2 lookups and a removal in each confirmed run", lookup.calls, admin.uids)
	}
}
