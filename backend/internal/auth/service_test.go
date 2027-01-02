package auth

import (
	"bytes"
	"context"
	"errors"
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
	svc := NewService(store, &stubSignIns{}, nil, 0)
	if svc.audit == nil {
		t.Fatal("NewService must replace nil audit with noop logger")
	}
}

// Log entries outlive a closed account, so they identify people by ID only.
func TestService_AuditNamesNoEmailOrDevice(t *testing.T) {
	var logs bytes.Buffer
	svc := NewService(stubServiceStore{}, &stubSignIns{}, logging.NewAuditLogger(slog.New(slog.NewJSONHandler(&logs, nil))), time.Hour)
	if _, err := svc.Register(context.Background(), RegisterInput{FirebaseUID: "firebase-secret", Email: "canary@example.com", DisplayName: "Canary Name"}); err != nil {
		t.Fatal(err)
	}
	device := "Canary phone"
	if _, err := svc.SignIn(context.Background(), AuthPrincipal{FirebaseUID: "firebase-secret"}, &device, false); err != nil {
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
func (stubServiceStore) StartSession(context.Context, SignIn) (string, bool, error) {
	return "user-id", false, nil
}

func (s stubServiceStore) ClosedAccountAnswer(context.Context, string, time.Time) error {
	return ErrAccountDeleted
}
func (stubServiceStore) Revoke(context.Context, string, time.Time) error { return nil }
func (stubServiceStore) EndAllDevices(context.Context, string) error     { return nil }

// stubSignIns stands in for the sign-in provider.
type stubSignIns struct {
	validAfter      time.Time
	readErr, endErr error
	endCalls        int
	onRead          func()
}

func (s *stubSignIns) ValidAfter(context.Context, string) (time.Time, error) {
	if s.onRead != nil {
		s.onRead()
	}
	return s.validAfter, s.readErr
}

func (s *stubSignIns) End(ctx context.Context, _ string) error {
	s.endCalls++
	return errors.Join(s.endErr, ctx.Err())
}

// A sign-in that was checked before the person signed out of all devices, and
// stored after it, gets no session.
func TestService_SignIn_ChecksAgainAfterTheSessionIsStored(t *testing.T) {
	signedIn := time.Now().Add(-time.Minute)
	for _, tc := range []struct {
		name      string
		signIns   stubSignIns
		revokeErr error
		want      error
	}{
		{name: "still valid", signIns: stubSignIns{validAfter: signedIn}},
		{name: "ended meanwhile", signIns: stubSignIns{validAfter: signedIn.Add(time.Second)}, want: ErrRevokedToken},
		{name: "provider does not answer", signIns: stubSignIns{readErr: errors.New("down")}, want: ErrRevocationCheckUnavailable},
		{name: "ended meanwhile and the revocation fails", signIns: stubSignIns{validAfter: signedIn.Add(time.Second)}, revokeErr: errors.New("db down"), want: ErrRevokedToken},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := &stubAuthStore{revokeErr: tc.revokeErr}
			session, err := NewService(store, &tc.signIns, nil, time.Hour).SignIn(context.Background(), AuthPrincipal{FirebaseUID: "uid", AuthTime: signedIn}, nil, false)
			if !errors.Is(err, tc.want) || (tc.revokeErr != nil && !errors.Is(err, tc.revokeErr)) {
				t.Fatalf("SignIn = %v, want %v", err, tc.want)
			}
			if (session.SessionID != "") != (tc.want == nil) {
				t.Errorf("session ID = %q with error %v", session.SessionID, err)
			}
			if revoked := len(store.revokedIDs) == 1; revoked != (tc.want != nil && tc.revokeErr == nil) {
				t.Errorf("revoked sessions = %v", store.revokedIDs)
			}
		})
	}
}

func TestService_LogoutAll(t *testing.T) {
	down := errors.New("down")
	for _, tc := range []struct {
		name                string
		endErr              error
		storeErrs           []error
		wantErr             bool
		wantStoreCalls      int
		wantAudit, notAudit string
	}{
		{name: "all ended", wantStoreCalls: 1, wantAudit: `"session.logout_all"`, notAudit: "failure"},
		{name: "provider fails, nothing else is touched", endErr: down, wantErr: true, wantAudit: "sign_ins_not_ended"},
		{name: "database fails once", storeErrs: []error{down}, wantStoreCalls: 2, wantAudit: `"session.logout_all"`, notAudit: "failure"},
		{name: "database keeps failing", storeErrs: []error{down, down, down}, wantErr: true, wantStoreCalls: 3, wantAudit: "sessions_not_ended"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			// The app disconnected: the work still has to finish.
			ctx, cancel := context.WithCancel(context.Background())
			cancel()
			var logs bytes.Buffer
			store, signIns := &stubAuthStore{endErrs: tc.storeErrs}, &stubSignIns{endErr: tc.endErr}
			svc := NewService(store, signIns, logging.NewAuditLogger(slog.New(slog.NewJSONHandler(&logs, nil))), time.Hour)
			told := make(signOutRecorder, 1)
			svc.SetSignOutObserver(told)

			err := svc.LogoutAll(ctx, AuthPrincipal{UserID: "user-id", FirebaseUID: "firebase-secret", Email: "canary@example.com"})
			if (err != nil) != tc.wantErr {
				t.Fatalf("LogoutAll = %v, want an error: %t", err, tc.wantErr)
			}
			if signIns.endCalls != 1 || store.endCalls != tc.wantStoreCalls {
				t.Errorf("calls: provider %d, store %d; want 1, %d", signIns.endCalls, store.endCalls, tc.wantStoreCalls)
			}
			if tc.wantErr {
				if len(told) != 0 {
					t.Error("told about a sign-out that failed")
				}
			} else {
				select {
				case got := <-told:
					if got != "user-id" {
						t.Errorf("told about %q", got)
					}
				case <-time.After(5 * time.Second):
					t.Error("not told about the sign-out")
				}
			}
			got := logs.String()
			if strings.Count(got, "user-id") != 1 || !strings.Contains(got, tc.wantAudit) || (tc.notAudit != "" && strings.Contains(got, tc.notAudit)) {
				t.Errorf("audit = %s, want one entry with %s", got, tc.wantAudit)
			}
			if strings.Contains(got, "firebase-secret") || strings.Contains(got, "canary") {
				t.Errorf("audit names the identity: %s", got)
			}
		})
	}
}

// signOutRecorder records who signed out of every device.
type signOutRecorder chan string

func (r signOutRecorder) SignedOutEverywhere(ctx context.Context, userID string) {
	if ctx.Err() == nil {
		r <- userID
	}
}

// The app disconnects during the second check: the session still ends.
func TestService_SignIn_RevokesAfterTheAppDisconnected(t *testing.T) {
	ctx, cancel := context.WithCancel(context.Background())
	store := &stubAuthStore{}
	_, err := NewService(store, &stubSignIns{readErr: context.Canceled, onRead: cancel}, nil, time.Hour).SignIn(ctx, AuthPrincipal{FirebaseUID: "uid", AuthTime: time.Now()}, nil, false)
	if !errors.Is(err, ErrRevocationCheckUnavailable) || len(store.revokedIDs) != 1 {
		t.Fatalf("SignIn = %v, revoked %v; want the session revoked", err, store.revokedIDs)
	}
}
