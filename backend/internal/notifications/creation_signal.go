package notifications

import (
	"context"
	"log/slog"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

type creationSignal struct{ user, id uuid.UUID }
type creationTx struct {
	pgx.Tx
	signals  []creationSignal
	publish  func(uuid.UUID, uuid.UUID)
	overflow bool
}

func wrapCreationTx(tx pgx.Tx, publish func(uuid.UUID, uuid.UUID)) *creationTx {
	return &creationTx{Tx: tx, publish: publish}
}
func (t *creationTx) record(user, id uuid.UUID) {
	if len(t.signals) == 1024 {
		if !t.overflow {
			slog.Warn("notification transaction signal limit reached")
			t.overflow = true
		}
		return
	}
	t.signals = append(t.signals, creationSignal{user, id})
}
func (t *creationTx) Commit(ctx context.Context) error {
	if err := t.Tx.Commit(ctx); err != nil {
		return err
	}
	for _, signal := range t.signals {
		t.publish(signal.user, signal.id)
	}
	t.signals = nil
	return nil
}

// WrapCreationTx records inserted notifications and publishes hints only after commit.
func (r *Repository) WrapCreationTx(tx pgx.Tx) pgx.Tx {
	if r == nil || r.creationSignals == nil {
		return tx
	}
	return wrapCreationTx(tx, r.creationSignals.enqueue)
}

// CreationSignals bridges committed creation hints across API instances.
type CreationSignals struct {
	pool     *pgxpool.Pool
	notifier *Notifier
	queue    chan creationSignal
}

// NewCreationSignals constructs a bounded best-effort cross-instance signal bridge.
func NewCreationSignals(pool *pgxpool.Pool, notifier *Notifier) *CreationSignals {
	return &CreationSignals{pool: pool, notifier: notifier, queue: make(chan creationSignal, 1024)}
}

// SetCreationSignals enables post-commit creation hints for this repository.
func (r *Repository) SetCreationSignals(signals *CreationSignals) { r.creationSignals = signals }
func (s *CreationSignals) enqueue(user, id uuid.UUID) {
	select {
	case s.queue <- creationSignal{user, id}:
	default:
		slog.Warn("notification creation signal queue full")
	}
}

// Run starts bounded publication and a reconnecting per-instance listener until cancellation.
func (s *CreationSignals) Run(ctx context.Context) {
	go s.publish(ctx)
	for ctx.Err() == nil {
		if err := s.listen(ctx); err != nil && ctx.Err() == nil {
			slog.Warn("notification creation listener disconnected", "error", err)
		}
		timer := time.NewTimer(time.Second)
		select {
		case <-ctx.Done():
			timer.Stop()
			return
		case <-timer.C:
		}
	}
}
func (s *CreationSignals) publish(ctx context.Context) {
	for {
		select {
		case <-ctx.Done():
			return
		case signal := <-s.queue:
			if _, err := s.pool.Exec(ctx, notifyCreatedQuery, signal.user.String()+":"+signal.id.String()); err != nil && ctx.Err() == nil {
				slog.Warn("notification creation signal failed", "error", err)
			}
		}
	}
}
func (s *CreationSignals) listen(ctx context.Context) error {
	conn, err := pgx.ConnectConfig(ctx, s.pool.Config().ConnConfig.Copy())
	if err != nil {
		return err
	}
	defer func() { _ = conn.Close(context.Background()) }()
	if _, err = conn.Exec(ctx, listenCreatedQuery); err != nil {
		return err
	}
	for {
		event, err := conn.WaitForNotification(ctx)
		if err != nil {
			return err
		}
		parts := strings.Split(event.Payload, ":")
		if len(parts) != 2 {
			continue
		}
		user, err := uuid.Parse(parts[0])
		if err != nil {
			continue
		}
		id, err := uuid.Parse(parts[1])
		if err != nil {
			continue
		}
		var count int64
		if err = s.pool.QueryRow(ctx, countUnreadNotificationsQuery, user).Scan(&count); err != nil {
			if ctx.Err() == nil {
				slog.Warn("notification creation count failed", "error", err)
			}
			continue
		}
		if err = s.notifier.NotifyReadState(ctx, user.String(), &id, count); err != nil && ctx.Err() == nil {
			slog.Warn("notification creation delivery failed", "error", err)
		}
	}
}
