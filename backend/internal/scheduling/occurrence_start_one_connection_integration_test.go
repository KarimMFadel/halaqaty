//go:build integration

package scheduling

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"

	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// Starting a planned session checks the teacher's role while its transaction is
// open. On a pool of one, a check on a second connection can never finish.
func TestOccurrenceStart_NeedsOneConnection(t *testing.T) {
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	pool := openRepoTestPool(t, context.Background())
	fx := newOccurrenceStartFixture(t, ctx, pool)

	cfg := pool.Config()
	cfg.MaxConns, cfg.MinConns = 1, 0
	small, err := pgxpool.NewWithConfig(ctx, cfg)
	if err != nil {
		t.Fatalf("open small pool: %v", err)
	}
	t.Cleanup(small.Close)
	fx.pool, fx.repo = small, NewScheduleRepository(small)
	gate := newOccurrenceStartGateway()
	close(gate.release)

	startCtx, cancelStart := context.WithTimeout(ctx, 5*time.Second)
	defer cancelStart()
	started, _, err := fx.occurrenceStartService(gate).StartOccurrence(startCtx, occurrenceStartCommand(fx, "one-connection"))
	if err != nil {
		t.Fatalf("start planned session with one connection: %v", err)
	}
	if started.Status != sessions.SessionStatusActive {
		t.Fatalf("status = %q, want active", started.Status)
	}
}
