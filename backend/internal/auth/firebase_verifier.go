package auth

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	firebaseauth "firebase.google.com/go/v4/auth"
)

var (
	// ErrEmptyToken indicates a missing bearer token.
	ErrEmptyToken = errors.New("empty bearer token")
	// ErrExpiredToken indicates an expired Firebase ID token.
	ErrExpiredToken = errors.New("expired bearer token")
	// ErrRevokedToken indicates a token issued before Firebase revoked the account's tokens.
	ErrRevokedToken = errors.New("revoked bearer token")
	// ErrTokenCheckUnavailable means the keys that sign Firebase tokens could not
	// be read, so the token was neither accepted nor refused.
	ErrTokenCheckUnavailable = errors.New("firebase token check is unavailable")
	// ErrRevocationCheckUnavailable means Firebase could not confirm token revocation.
	ErrRevocationCheckUnavailable = errors.New("firebase token revocation check is unavailable")
)

// DecodedToken is a normalized representation used by middleware/services.
type DecodedToken struct {
	UID       string
	Email     string
	AuthTime  time.Time
	IssuedAt  time.Time
	ExpiresAt time.Time
	// TokensValidAfter is when Firebase last revoked the account's tokens, to
	// the second. Only VerifyAndCheckRevoked reads it.
	TokensValidAfter time.Time
	// WayDisconnected is true when the account no longer has the way the person
	// signed in by, for example a password that Google replaced. Only
	// VerifyAndCheckRevoked reads it, and GoogleEmailChanged.
	WayDisconnected bool
	// GoogleEmailChanged is true for a sign-in by a Google account whose email
	// is no longer the email of the identity.
	GoogleEmailChanged bool
}

// googleProvider is Firebase's name for a sign-in by Google.
const googleProvider = "google.com"

// TokenVerifier verifies identity tokens.
type TokenVerifier interface {
	Verify(ctx context.Context, bearerToken string) (*DecodedToken, error)
}

// RevocationAwareTokenVerifier verifies tokens and checks Firebase revocation.
type RevocationAwareTokenVerifier interface {
	VerifyAndCheckRevoked(ctx context.Context, bearerToken string) (*DecodedToken, error)
}

type firebaseTokenClient interface {
	VerifyIDToken(ctx context.Context, idToken string) (*firebaseauth.Token, error)
}

type firebaseRevocationTokenClient interface {
	VerifyIDTokenAndCheckRevoked(ctx context.Context, idToken string) (*firebaseauth.Token, error)
	FirebaseAccountLookup
}

// FirebaseVerifier verifies Firebase-issued ID tokens for protected endpoints.
type FirebaseVerifier struct {
	client firebaseTokenClient
	nowFn  func() time.Time
}

// NewFirebaseVerifier builds a verifier with defaults.
func NewFirebaseVerifier(client firebaseTokenClient) *FirebaseVerifier {
	return &FirebaseVerifier{
		client: client,
		nowFn:  time.Now,
	}
}

// Verify validates and decodes a bearer token. It returns
// ErrTokenCheckUnavailable when the keys of Firebase cannot be read; every
// other error is a refusal.
func (v *FirebaseVerifier) Verify(ctx context.Context, bearerToken string) (*DecodedToken, error) {
	token := strings.TrimSpace(bearerToken)
	if token == "" {
		return nil, ErrEmptyToken
	}

	raw, err := v.client.VerifyIDToken(ctx, token)
	if firebaseauth.IsCertificateFetchFailed(err) {
		return nil, fmt.Errorf("%w: %w", ErrTokenCheckUnavailable, err)
	}
	if err != nil {
		return nil, err
	}
	return v.decode(raw)
}

// VerifyAndCheckRevoked verifies the bearer and asks Firebase Admin to reject
// revoked tokens. Registration and session provisioning use this fail-closed path.
// The SDK keeps the revocation time to itself, so a second read returns it.
func (v *FirebaseVerifier) VerifyAndCheckRevoked(ctx context.Context, bearerToken string) (*DecodedToken, error) {
	token := strings.TrimSpace(bearerToken)
	if token == "" {
		return nil, ErrEmptyToken
	}
	client, ok := v.client.(firebaseRevocationTokenClient)
	if !ok {
		return nil, ErrRevocationCheckUnavailable
	}
	raw, err := client.VerifyIDTokenAndCheckRevoked(ctx, token)
	if err != nil {
		return nil, err
	}
	decoded, err := v.decode(raw)
	if err != nil {
		return nil, err
	}
	account, err := client.GetUser(ctx, decoded.UID)
	if err != nil {
		return nil, fmt.Errorf("%w: %w", ErrRevocationCheckUnavailable, err)
	}
	decoded.TokensValidAfter = tokensValidAfter(account)
	// A reset between the two reads must not let the old token through.
	if decoded.IssuedAt.Before(decoded.TokensValidAfter) {
		return nil, ErrRevokedToken
	}
	decoded.WayDisconnected, decoded.GoogleEmailChanged = checkWay(raw.Firebase.SignInProvider, account)
	return decoded, nil
}

// checkWay compares the way a person signed in by with the ways the account has now.
func checkWay(provider string, account *firebaseauth.UserRecord) (disconnected, googleEmailChanged bool) {
	for _, way := range account.ProviderUserInfo {
		if way.ProviderID == provider {
			return false, provider == googleProvider && !strings.EqualFold(way.Email, account.Email)
		}
	}
	return true, false
}

func tokensValidAfter(account *firebaseauth.UserRecord) time.Time {
	return time.UnixMilli(account.TokensValidAfterMillis).UTC()
}

type firebaseSignInClient interface {
	FirebaseAccountLookup
	RevokeRefreshTokens(ctx context.Context, uid string) error
}

// FirebaseSignIns reads and sets when Firebase last ended the sign-ins of an account.
type FirebaseSignIns struct {
	client firebaseSignInClient
}

// NewFirebaseSignIns builds the access to the sign-ins of Firebase accounts.
func NewFirebaseSignIns(client firebaseSignInClient) *FirebaseSignIns {
	return &FirebaseSignIns{client: client}
}

// ValidAfter returns when the sign-ins of the account last ended. Older ones are void.
func (s *FirebaseSignIns) ValidAfter(ctx context.Context, firebaseUID string) (time.Time, error) {
	account, err := s.client.GetUser(ctx, firebaseUID)
	if err != nil {
		return time.Time{}, fmt.Errorf("read when sign-ins ended: %w", err)
	}
	return tokensValidAfter(account), nil
}

// End makes every sign-in of the account up to now void. Firebase counts whole
// seconds and keeps a sign-in of the second in which the others ended, so this
// waits for the next second. It relies on a synchronized server clock, because
// the SDK sends the time of this server.
func (s *FirebaseSignIns) End(ctx context.Context, firebaseUID string) error {
	select {
	case <-time.After(time.Until(time.Now().Truncate(time.Second).Add(time.Second))):
	case <-ctx.Done():
		return fmt.Errorf("end sign-ins: %w", ctx.Err())
	}
	if err := s.client.RevokeRefreshTokens(ctx, firebaseUID); err != nil {
		return fmt.Errorf("end sign-ins: %w", err)
	}
	return nil
}

func (v *FirebaseVerifier) decode(raw *firebaseauth.Token) (*DecodedToken, error) {
	issuedAt := time.Unix(raw.IssuedAt, 0).UTC()
	expiresAt := time.Unix(raw.Expires, 0).UTC()
	if !expiresAt.After(v.nowFn().UTC()) {
		return nil, ErrExpiredToken
	}

	email, _ := raw.Claims["email"].(string)
	var authTime time.Time
	if raw.AuthTime > 0 {
		authTime = time.Unix(raw.AuthTime, 0).UTC()
	}

	return &DecodedToken{
		UID:       raw.UID,
		Email:     email,
		AuthTime:  authTime,
		IssuedAt:  issuedAt,
		ExpiresAt: expiresAt,
	}, nil
}
