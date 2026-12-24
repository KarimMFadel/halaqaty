//go:build integration

package testsupport

import (
	"context"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

// DeviceSession signs an account in on one more device and returns the ID of
// its backend session.
func DeviceSession(t *testing.T, pool *pgxpool.Pool, userID string) string {
	t.Helper()
	sessionID := uuid.NewString()
	if _, err := pool.Exec(context.Background(), `INSERT INTO user_sessions (session_id, user_id, last_activity_at, expires_at)
		VALUES ($1::uuid, $2::uuid, NOW(), NOW() + INTERVAL '1 hour')`, sessionID, userID); err != nil {
		t.Fatalf("sign the device in: %v", err)
	}
	return sessionID
}
