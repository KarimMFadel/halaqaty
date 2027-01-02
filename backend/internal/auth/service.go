package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/google/uuid"
)

// defaultSessionAbsoluteTTL mirrors config.DefaultAuthConfig when no TTL is injected.
const defaultSessionAbsoluteTTL = 90 * 24 * time.Hour

const (
	// LogoutAll waits this long for the provider, then up to three times for
	// the database: less than the server's 15-second write timeout.
	signInProviderTimeout = 5 * time.Second
	endDevicesTimeout     = 2 * time.Second
	endDevicesAttempts    = 3
)

// Store is the persistence contract required by Service. SessionRepository
// satisfies it against PostgreSQL; contract tests provide in-memory stubs.
type Store interface {
	UpsertUserByFirebaseUID(ctx context.Context, firebaseUID, email string) (User, bool, error)
	UpsertProfileOnRegister(ctx context.Context, userID, displayName, preferredLanguage string) error
	GetUserProfileByUserID(ctx context.Context, userID string) (UserProfile, error)
	StartSession(ctx context.Context, in SignIn) (userID string, restored bool, err error)
	ClosedAccountAnswer(ctx context.Context, firebaseUID string, authTime time.Time) error
	Revoke(ctx context.Context, sessionID string, revokedAt time.Time) error
	EndAllDevices(ctx context.Context, userID, firebaseUID string) error
}

// SignIns is what the service needs from the sign-in provider. FirebaseSignIns
// satisfies it.
type SignIns interface {
	// ValidAfter returns when the sign-ins of the identity last ended.
	ValidAfter(ctx context.Context, firebaseUID string) (time.Time, error)
	// End makes every sign-in of the identity up to now void.
	End(ctx context.Context, firebaseUID string) error
}

// AuditLogger records security-relevant auth events.
type AuditLogger interface {
	Log(ctx context.Context, event logging.AuditEvent)
}

// noopAuditLogger discards events when no audit logger is configured.
type noopAuditLogger struct{}

func (noopAuditLogger) Log(context.Context, logging.AuditEvent) {}

// RegisterInput carries the verified Firebase identity and the registration
// payload. FirebaseUID/Email always come from the middleware principal, never
// from the request body.
type RegisterInput struct {
	FirebaseUID       string
	Email             string
	DisplayName       string
	PreferredLanguage string
	// AuthTime is when the person last entered their credentials.
	AuthTime time.Time
	// TokensValidAfter ends every backend session created before it (FR-063).
	TokensValidAfter time.Time
}

// RegisterResult is the outcome of a registration call. Created is true for a
// first-time provisioning (HTTP 201) and false for an idempotent replay of the
// same Firebase identity (HTTP 409 with a fresh device session in the body).
type RegisterResult struct {
	Response BackendSessionResponse
	Created  bool
}

// SignOutObserver is told when a person signed out of every device, to take
// them out of a live room that a device is still connected to.
type SignOutObserver interface {
	SignedOutEverywhere(ctx context.Context, userID string)
}

// Service groups authentication use cases.
type Service struct {
	store              Store
	signIns            SignIns
	signOuts           SignOutObserver
	audit              AuditLogger
	sessionAbsoluteTTL time.Duration
	nowFn              func() time.Time
}

// NewService constructs the auth application service.
func NewService(store Store, signIns SignIns, audit AuditLogger, sessionAbsoluteTTL time.Duration) *Service {
	if sessionAbsoluteTTL <= 0 {
		sessionAbsoluteTTL = defaultSessionAbsoluteTTL
	}
	if audit == nil {
		audit = noopAuditLogger{}
	}
	return &Service{
		store:              store,
		signIns:            signIns,
		audit:              audit,
		sessionAbsoluteTTL: sessionAbsoluteTTL,
		nowFn:              time.Now,
	}
}

// Register provisions a new user (with profile) or replays an existing one,
// then issues a fresh current-device session in both cases. Replays never
// overwrite the stored profile. Returns ErrDuplicateEmail when the email is
// bound to a different Firebase UID.
func (s *Service) Register(ctx context.Context, in RegisterInput) (RegisterResult, error) {
	user, inserted, err := s.store.UpsertUserByFirebaseUID(ctx, in.FirebaseUID, in.Email)
	if errors.Is(err, ErrAccountDeleted) {
		return RegisterResult{}, s.store.ClosedAccountAnswer(ctx, in.FirebaseUID, in.AuthTime)
	}
	if err != nil {
		return RegisterResult{}, fmt.Errorf("register user: %w", err)
	}

	if inserted {
		if err := s.store.UpsertProfileOnRegister(ctx, user.ID, in.DisplayName, in.PreferredLanguage); err != nil {
			return RegisterResult{}, fmt.Errorf("register profile: %w", err)
		}
		s.audit.Log(ctx, logging.RegisterEvent(user.ID))
	}

	response, err := s.startSession(ctx, SignIn{
		FirebaseUID: in.FirebaseUID, AuthTime: in.AuthTime, TokensValidAfter: in.TokensValidAfter, Session: s.newSession(nil),
	})
	if err != nil {
		return RegisterResult{}, fmt.Errorf("start registration session: %w", err)
	}
	return RegisterResult{Response: response, Created: inserted}, nil
}

// SignIn issues a session for a verified sign-in, restoring a deactivated
// account, or a deletion when cancelDeletion confirms it. See
// SessionRepository.StartSession for the refusals.
func (s *Service) SignIn(ctx context.Context, principal AuthPrincipal, deviceName *string, cancelDeletion bool) (BackendSessionResponse, error) {
	response, err := s.startSession(ctx, SignIn{
		FirebaseUID: principal.FirebaseUID, Email: principal.Email, AuthTime: principal.AuthTime, TokensValidAfter: principal.TokensValidAfter,
		Session: s.newSession(deviceName), CancelDeletion: cancelDeletion,
	})
	if err != nil {
		return BackendSessionResponse{}, fmt.Errorf("sign in: %w", err)
	}
	return response, nil
}

// Logout revokes exactly the given session. Session ownership and validity are
// enforced by the auth middleware before the handler runs.
func (s *Service) Logout(ctx context.Context, userID, sessionID string) error {
	if err := s.store.Revoke(ctx, sessionID, s.nowFn().UTC()); err != nil {
		return fmt.Errorf("logout revoke session: %w", err)
	}
	s.audit.Log(ctx, logging.LogoutEvent(userID, sessionID))
	return nil
}

// SetSignOutObserver sets who is told after a person signed out of every
// device. It is best effort: a failure there never undoes the sign-out.
func (s *Service) SetSignOutObserver(observer SignOutObserver) {
	s.signOuts = observer
}

// LogoutAll signs the person out of every device: first the sign-ins at the
// provider, so that no device can start a new session, then the sessions and
// push tokens here. It finishes even if the caller disconnects. After an error
// it is safe to repeat.
func (s *Service) LogoutAll(ctx context.Context, principal AuthPrincipal) error {
	ctx = context.WithoutCancel(ctx)
	if err := s.endSignIns(ctx, principal.FirebaseUID); err != nil {
		s.audit.Log(ctx, logging.LogoutAllEvent(principal.UserID, "sign_ins_not_ended"))
		return fmt.Errorf("logout all: %w", err)
	}
	var err error
	for range endDevicesAttempts {
		if err = s.endDevices(ctx, principal); err == nil {
			s.audit.Log(ctx, logging.LogoutAllEvent(principal.UserID, ""))
			if s.signOuts != nil {
				s.signOuts.SignedOutEverywhere(ctx, principal.UserID)
			}
			return nil
		}
	}
	s.audit.Log(ctx, logging.LogoutAllEvent(principal.UserID, "sessions_not_ended"))
	return fmt.Errorf("logout all: %w", err)
}

func (s *Service) endSignIns(ctx context.Context, firebaseUID string) error {
	ctx, cancel := context.WithTimeout(ctx, signInProviderTimeout)
	defer cancel()
	return s.signIns.End(ctx, firebaseUID)
}

func (s *Service) endDevices(ctx context.Context, principal AuthPrincipal) error {
	ctx, cancel := context.WithTimeout(ctx, endDevicesTimeout)
	defer cancel()
	return s.store.EndAllDevices(ctx, principal.UserID, principal.FirebaseUID)
}

func (s *Service) startSession(ctx context.Context, in SignIn) (BackendSessionResponse, error) {
	userID, restored, err := s.store.StartSession(ctx, in)
	if err != nil {
		return BackendSessionResponse{}, err
	}
	if restored {
		s.audit.Log(ctx, logging.AccountRestoreEvent(userID))
	}
	if err := s.confirmSignIn(ctx, in); err != nil {
		return BackendSessionResponse{}, err
	}
	in.Session.UserID = userID
	return s.sessionResponse(ctx, in.Session)
}

// confirmSignIn reads again, after the session is stored, when the sign-ins of
// the person last ended. Without it, a sign-in that was checked just before
// they signed out of all devices would be stored just after. It revokes the
// session of a void sign-in, and of one it could not check.
func (s *Service) confirmSignIn(ctx context.Context, in SignIn) error {
	readCtx, cancelRead := context.WithTimeout(ctx, signInProviderTimeout)
	defer cancelRead()
	validAfter, err := s.signIns.ValidAfter(readCtx, in.FirebaseUID)
	if err == nil && !in.AuthTime.Before(validAfter) {
		return nil
	}
	refusal := ErrRevokedToken
	if err != nil {
		refusal = fmt.Errorf("%w: %w", ErrRevocationCheckUnavailable, err)
	}
	revokeCtx, cancelRevoke := context.WithTimeout(context.WithoutCancel(ctx), endDevicesTimeout)
	defer cancelRevoke()
	if err := s.store.Revoke(revokeCtx, in.Session.ID, s.nowFn().UTC()); err != nil {
		// Nobody was told the ID of this session, so nobody can use it.
		return errors.Join(refusal, fmt.Errorf("revoke unconfirmed session: %w", err))
	}
	return refusal
}

func (s *Service) newSession(deviceName *string) Session {
	now := s.nowFn().UTC().Truncate(time.Second)
	return Session{
		ID:             uuid.NewString(),
		DeviceName:     deviceName,
		LastActivityAt: now,
		ExpiresAt:      now.Add(s.sessionAbsoluteTTL),
	}
}

// sessionResponse loads the profile for a stored session and records it.
func (s *Service) sessionResponse(ctx context.Context, session Session) (BackendSessionResponse, error) {
	profile, err := s.store.GetUserProfileByUserID(ctx, session.UserID)
	if err != nil {
		return BackendSessionResponse{}, fmt.Errorf("load user profile: %w", err)
	}
	s.audit.Log(ctx, logging.SessionCreateEvent(session.UserID, session.ID))
	return BackendSessionResponse{SessionID: session.ID, ExpiresAt: session.ExpiresAt, User: profile}, nil
}
