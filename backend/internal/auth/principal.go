package auth

import (
	"context"
	"time"
)

type principalContextKey struct{}

// AuthPrincipal is the authenticated request identity resolved from the
// verified Firebase bearer token and, when present, the backend session.
type AuthPrincipal struct {
	UserID      string // local PostgreSQL UUID; empty before registration
	FirebaseUID string
	Email       string
	AuthTime    time.Time
	// The facts below are set only on registration, sign-in, restore and the
	// deletion of a closed account. See DecodedToken.
	TokensValidAfter   time.Time
	WayDisconnected    bool
	GoogleEmailChanged bool
}

// signInEnded is true when the sign-in is void although its token is valid: a
// token that was refreshed keeps the time of the sign-in, not of the refresh.
func (p AuthPrincipal) signInEnded() bool {
	return p.WayDisconnected || p.AuthTime.Before(p.TokensValidAfter)
}

// WithPrincipal stores the authenticated principal in the request context.
func WithPrincipal(ctx context.Context, principal AuthPrincipal) context.Context {
	return context.WithValue(ctx, principalContextKey{}, principal)
}

// CurrentPrincipal returns the request principal from context, if available.
func CurrentPrincipal(ctx context.Context) (AuthPrincipal, bool) {
	principal, ok := ctx.Value(principalContextKey{}).(AuthPrincipal)
	return principal, ok
}
