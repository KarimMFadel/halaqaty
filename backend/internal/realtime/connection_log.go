package realtime

import (
	"context"
	"log/slog"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// Reasons a connection ended, as logged. A close frame's own text is never
// logged, because the client writes it.
const (
	closeReasonClient      = "closed by client"
	closeReasonIdle        = "read timeout"
	closeReasonLost        = "connection lost"
	closeReasonSlowClient  = "slow client"
	closeReasonWriteFailed = "write failed"
	closeReasonSilent      = "no answer to ping"
	closeReasonSignedOut   = "device signed out"
)

// logClosed logs the end of a connection. Its first recorded reason wins,
// because closing the socket also ends the read loop with an error.
func (c *hubClient) logClosed(ctx context.Context) {
	c.mu.Lock()
	reason := c.closeReason
	c.mu.Unlock()
	slog.InfoContext(ctx, "realtime connection closed",
		"user_id", c.userID, "reason", reason, "duration", time.Since(c.opened))
}

func logRefused(ctx context.Context, userID, reason string) {
	slog.WarnContext(ctx, "realtime connection refused", "user_id", userID, "reason", reason)
}

func logTopicRefused(ctx context.Context, userID string, topic Topic, err error) {
	slog.WarnContext(ctx, "realtime topic refused",
		"user_id", userID, "topic_kind", topic.Kind(), "topic_id", topic.ID(), "error", logging.SafeError(err))
}

func logChatCommandFailure(ctx context.Context, userID string, err error) {
	slog.WarnContext(ctx, "realtime chat command failed", "user_id", userID, "error", logging.SafeError(err))
}

// logSessionFailure logs a live-session failure the client sees only as a
// generic error frame. A refused role or an ended session is expected, so this
// is a warning.
func logSessionFailure(ctx context.Context, message, userID, sessionID string, err error) {
	slog.WarnContext(ctx, message,
		"user_id", userID, "session_id", sessionID, "error", logging.SafeError(err))
}

// logSessionCheckFailure logs that the hub could not tell whether a device is
// still signed in. The client sees only a refusal.
func logSessionCheckFailure(ctx context.Context, userID string, err error) {
	slog.WarnContext(ctx, "realtime session check failed", "user_id", userID, "error", logging.SafeError(err))
}
