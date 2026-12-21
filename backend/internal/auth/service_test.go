package auth

import (
	"bytes"
	"context"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

func TestNoopAuditLogger_Log_DoesNotPanic(t *testing.T) {
	// The noop logger is selected by NewService when no audit logger is
	// supplied. This guards against a future change that accidentally adds
	// side effects (or a panic) to the discard implementation.
	var audit noopAuditLogger
	audit.Log(context.Background(), logging.RegisterEvent("user-id"))
}

func TestNewService_WithNilAudit_UsesNoopLogger(t *testing.T) {
	store := &stubServiceStore{}
	svc := NewService(store, nil, 0)
	if svc.audit == nil {
		t.Fatal("NewService must replace nil audit with noop logger")
	}
}

// Log entries outlive a closed account, so they identify people by ID only.
func TestService_AuditNamesNoEmailOrDevice(t *testing.T) {
	var logs bytes.Buffer
	svc := NewService(stubServiceStore{}, logging.NewAuditLogger(slog.New(slog.NewJSONHandler(&logs, nil))), time.Hour)
	if _, err := svc.Register(context.Background(), RegisterInput{FirebaseUID: "firebase-secret", Email: "canary@example.com", DisplayName: "Canary Name"}); err != nil {
		t.Fatal(err)
	}
	device := "Canary phone"
	if _, err := svc.SignIn(context.Background(), "firebase-secret", time.Now(), &device, false); err != nil {
		t.Fatal(err)
	}
	if got := strings.Count(logs.String(), "user-id"); got < 3 {
		t.Fatalf("audit entries = %d, want one registration and two sessions: %s", got, logs.String())
	}
	for _, private := range []string{"canary@example.com", "Canary", "firebase-secret"} {
		if strings.Contains(logs.String(), private) {
			t.Errorf("audit log holds %q: %s", private, logs.String())
		}
	}
}

type stubServiceStore struct{}

func (stubServiceStore) UpsertUserByFirebaseUID(_ context.Context, _, email string) (User, bool, error) {
	return User{ID: "user-id", Email: email}, true, nil
}
func (stubServiceStore) UpsertProfileOnRegister(context.Context, string, string, string) error {
	return nil
}
func (stubServiceStore) GetUserProfileByUserID(context.Context, string) (UserProfile, error) {
	return UserProfile{ID: "user-id"}, nil
}
func (stubServiceStore) CreateSession(context.Context, Session) error { return nil }

func (s stubServiceStore) StartSession(ctx context.Context, in SignIn) (string, bool, error) {
	in.Session.UserID = "user-id"
	return "user-id", false, s.CreateSession(ctx, in.Session)
}

func (s stubServiceStore) ClosedAccountAnswer(context.Context, string, time.Time) error {
	return ErrAccountDeleted
}
func (stubServiceStore) Revoke(context.Context, string, time.Time) error { return nil }
