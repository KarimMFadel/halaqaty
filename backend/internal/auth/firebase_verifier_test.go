package auth

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"testing"
	"time"

	firebase "firebase.google.com/go/v4"
	firebaseauth "firebase.google.com/go/v4/auth"
	"google.golang.org/api/option"
)

// mockFirebaseClient stubs firebaseTokenClient.
type mockFirebaseClient struct {
	token        *firebaseauth.Token
	revokedToken *firebaseauth.Token
	err          error
	revokedErr   error
	revokedCalls int
	account      firebaseauth.UserRecord
	accountErr   error
}

func (m *mockFirebaseClient) GetUser(context.Context, string) (*firebaseauth.UserRecord, error) {
	return &m.account, m.accountErr
}

func (m *mockFirebaseClient) VerifyIDToken(_ context.Context, _ string) (*firebaseauth.Token, error) {
	return m.token, m.err
}

func (m *mockFirebaseClient) VerifyIDTokenAndCheckRevoked(_ context.Context, _ string) (*firebaseauth.Token, error) {
	m.revokedCalls++
	return m.revokedToken, m.revokedErr
}

func TestFirebaseVerifier_VerifyAndCheckRevokedUsesRevocationAwareSDKMethod(t *testing.T) {
	client := &mockFirebaseClient{revokedToken: &firebaseauth.Token{
		UID: "firebase-uid-revocation", AuthTime: time.Now().UTC().Add(-time.Minute).Unix(),
		Expires: time.Now().UTC().Add(time.Hour).Unix(), Claims: map[string]any{"email": "user@example.com"},
	}}
	verifier := NewFirebaseVerifier(client)
	decoded, err := verifier.VerifyAndCheckRevoked(context.Background(), "signed-token")
	if err != nil {
		t.Fatalf("VerifyAndCheckRevoked: %v", err)
	}
	if client.revokedCalls != 1 || decoded.UID != "firebase-uid-revocation" || decoded.AuthTime.IsZero() {
		t.Fatalf("revocation verification: calls=%d token=%+v", client.revokedCalls, decoded)
	}
}

func TestFirebaseVerifier_VerifyAndCheckRevoked_ReadsTheRevocationTime(t *testing.T) {
	issued := time.Now().UTC().Truncate(time.Second)
	for _, tc := range []struct {
		name       string
		validAfter time.Time
		accountErr error
		want       error
	}{
		{name: "revoked before the token was issued", validAfter: issued.Add(-time.Hour)},
		{name: "revoked in the second the token was issued", validAfter: issued},
		{name: "revoked after the first check", validAfter: issued.Add(time.Second), want: ErrRevokedToken},
		{name: "failed read", validAfter: issued.Add(-time.Hour), accountErr: errors.New("firebase is down"), want: ErrRevocationCheckUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			verifier := NewFirebaseVerifier(&mockFirebaseClient{
				revokedToken: &firebaseauth.Token{UID: "uid", IssuedAt: issued.Unix(), Expires: issued.Add(time.Hour).Unix()},
				account:      firebaseauth.UserRecord{TokensValidAfterMillis: tc.validAfter.UnixMilli()},
				accountErr:   tc.accountErr,
			})
			decoded, err := verifier.VerifyAndCheckRevoked(context.Background(), "signed-token")
			if !errors.Is(err, tc.want) {
				t.Fatalf("VerifyAndCheckRevoked = %v, want %v", err, tc.want)
			}
			if tc.want == nil && !decoded.TokensValidAfter.Equal(tc.validAfter) {
				t.Errorf("TokensValidAfter = %v, want %v", decoded.TokensValidAfter, tc.validAfter)
			}
		})
	}
}

func TestFirebaseVerifier_Verify(t *testing.T) {
	future := time.Now().UTC().Add(time.Hour).Unix()
	authTime := time.Now().UTC().Add(-2 * time.Minute).Truncate(time.Second)

	t.Run("returns DecodedToken on valid token", func(t *testing.T) {
		client := &mockFirebaseClient{
			token: &firebaseauth.Token{
				UID:      "firebase-uid-1",
				AuthTime: authTime.Unix(),
				IssuedAt: time.Now().UTC().Add(-time.Minute).Unix(),
				Expires:  future,
				Claims: map[string]any{
					"email": "user@example.com",
				},
			},
		}
		v := NewFirebaseVerifier(client)
		decoded, err := v.Verify(context.Background(), "some-token")
		if err != nil {
			t.Fatalf("expected no error, got %v", err)
		}
		if decoded.UID != "firebase-uid-1" {
			t.Fatalf("UID: got %q, want %q", decoded.UID, "firebase-uid-1")
		}
		if decoded.Email != "user@example.com" {
			t.Fatalf("Email: got %q, want %q", decoded.Email, "user@example.com")
		}
		if decoded.ExpiresAt.IsZero() {
			t.Fatal("expected non-zero ExpiresAt")
		}
		if !decoded.AuthTime.Equal(authTime) {
			t.Fatalf("AuthTime: got %v, want %v", decoded.AuthTime, authTime)
		}
	})

	t.Run("returns error on client error", func(t *testing.T) {
		client := &mockFirebaseClient{err: errors.New("firebase: invalid token")}
		v := NewFirebaseVerifier(client)
		_, err := v.Verify(context.Background(), "bad-token")
		if err == nil {
			t.Fatal("expected an error")
		}
	})

	t.Run("returns ErrEmptyToken on empty bearer", func(t *testing.T) {
		client := &mockFirebaseClient{}
		v := NewFirebaseVerifier(client)
		_, err := v.Verify(context.Background(), "")
		if !errors.Is(err, ErrEmptyToken) {
			t.Fatalf("expected ErrEmptyToken, got %v", err)
		}
	})

	t.Run("returns ErrExpiredToken on already-expired token", func(t *testing.T) {
		past := time.Now().UTC().Add(-time.Hour).Unix()
		client := &mockFirebaseClient{
			token: &firebaseauth.Token{
				UID:     "firebase-uid-2",
				Expires: past,
				Claims:  map[string]any{},
			},
		}
		v := NewFirebaseVerifier(client)
		_, err := v.Verify(context.Background(), "expired-token")
		if !errors.Is(err, ErrExpiredToken) {
			t.Fatalf("expected ErrExpiredToken, got %v", err)
		}
	})
}

// The real SDK client, because only it can build its certificate error. The
// cancelled context makes the key fetch fail without using the network.
func TestFirebaseVerifier_Verify_TellsUnreachableKeysFromARefusal(t *testing.T) {
	const project = "auth-faults-test"
	t.Setenv("FIREBASE_AUTH_EMULATOR_HOST", "")
	app, err := firebase.NewApp(context.Background(), &firebase.Config{ProjectID: project}, option.WithHTTPClient(http.DefaultClient))
	if err != nil {
		t.Fatal(err)
	}
	client, err := app.Auth(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	encode := base64.RawURLEncoding.EncodeToString
	idToken := func(expires time.Time) string {
		claims := fmt.Sprintf(`{"iss":"https://securetoken.google.com/%s","aud":%q,"sub":"uid","iat":%d,"exp":%d}`,
			project, project, time.Now().Add(-2*time.Hour).Unix(), expires.Unix())
		return encode([]byte(`{"alg":"RS256","kid":"key"}`)) + "." + encode([]byte(claims)) + "." + encode([]byte("signature"))
	}

	for _, tc := range []struct {
		name, token string
		wantFault   bool
	}{
		{name: "keys unreachable", token: idToken(time.Now().Add(time.Hour)), wantFault: true},
		{name: "expired", token: idToken(time.Now().Add(-time.Hour))},
		{name: "malformed", token: "not-a-token"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := NewFirebaseVerifier(client).Verify(ctx, tc.token)
			if err == nil || errors.Is(err, ErrTokenCheckUnavailable) != tc.wantFault {
				t.Fatalf("Verify = %v, want a fault: %t", err, tc.wantFault)
			}
		})
	}
}

func (m *mockFirebaseClient) RevokeRefreshTokens(context.Context, string) error {
	return m.accountErr
}

// The facts are reported, not refused: a person may still delete a closed
// account with such a sign-in.
func TestFirebaseVerifier_VerifyAndCheckRevoked_ComparesTheWayOfSigningIn(t *testing.T) {
	ways := func(pairs ...string) []*firebaseauth.UserInfo {
		var infos []*firebaseauth.UserInfo
		for i := 0; i < len(pairs); i += 2 {
			infos = append(infos, &firebaseauth.UserInfo{ProviderID: pairs[i], Email: pairs[i+1]})
		}
		return infos
	}
	for _, tc := range []struct {
		name, provider                string
		ways                          []*firebaseauth.UserInfo
		disconnected, differentGoogle bool
	}{
		{name: "password", provider: "password", ways: ways("password", "maryam@example.com")},
		{name: "password replaced by Google", provider: "password", ways: ways("google.com", "maryam@example.com"), disconnected: true},
		{name: "Google removed", provider: "google.com", ways: ways("password", "maryam@example.com"), disconnected: true},
		{name: "no way named", ways: ways("password", "maryam@example.com"), disconnected: true},
		{name: "Google", provider: "google.com", ways: ways("password", "maryam@example.com", "google.com", "maryam@example.com")},
		{name: "Google email in other letter case", provider: "google.com", ways: ways("google.com", "Maryam@Example.com")},
		{name: "Google email differs", provider: "google.com", ways: ways("google.com", "other@example.com"), differentGoogle: true},
		{name: "password while the Google email differs", provider: "password", ways: ways("google.com", "other@example.com", "password", "maryam@example.com")},
	} {
		t.Run(tc.name, func(t *testing.T) {
			now := time.Now()
			token := &firebaseauth.Token{UID: "uid", IssuedAt: now.Unix(), Expires: now.Add(time.Hour).Unix()}
			token.Firebase.SignInProvider = tc.provider
			decoded, err := NewFirebaseVerifier(&mockFirebaseClient{revokedToken: token, account: firebaseauth.UserRecord{
				UserInfo: &firebaseauth.UserInfo{Email: "maryam@example.com"}, ProviderUserInfo: tc.ways,
			}}).VerifyAndCheckRevoked(context.Background(), "signed-token")
			if err != nil {
				t.Fatal(err)
			}
			if decoded.WayDisconnected != tc.disconnected || decoded.GoogleEmailChanged != tc.differentGoogle {
				t.Errorf("disconnected = %t, Google email changed = %t; want %t, %t", decoded.WayDisconnected, decoded.GoogleEmailChanged, tc.disconnected, tc.differentGoogle)
			}
		})
	}
}

func TestFirebaseSignIns_ReportsAFailure(t *testing.T) {
	down := errors.New("firebase is down")
	signIns := NewFirebaseSignIns(&mockFirebaseClient{accountErr: down})
	if _, err := signIns.ValidAfter(context.Background(), "uid"); !errors.Is(err, down) {
		t.Errorf("ValidAfter = %v, want %v", err, down)
	}
	if err := signIns.End(context.Background(), "uid"); !errors.Is(err, down) {
		t.Errorf("End = %v, want %v", err, down)
	}
}
