package notifications

import (
	"context"
	"errors"
	"testing"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

type signalTestTx struct {
	pgx.Tx
	commitErr error
}

func (t *signalTestTx) Commit(context.Context) error { return t.commitErr }
func TestCreationSignalsOnlyAfterSuccessfulCommit(t *testing.T) {
	user, id := uuid.New(), uuid.New()
	for _, tc := range []struct {
		name      string
		commitErr error
		commit    bool
		want      int
	}{{"commit", nil, true, 1}, {"failed commit", errors.New("failed"), true, 0}, {"rollback", nil, false, 0}} {
		t.Run(tc.name, func(t *testing.T) {
			var got int
			tx := wrapCreationTx(&signalTestTx{commitErr: tc.commitErr}, func(_, _ uuid.UUID) { got++ })
			tx.record(user, id)
			if got != 0 {
				t.Fatal("signal before commit")
			}
			if tc.commit {
				_ = tx.Commit(context.Background())
			}
			if got != tc.want {
				t.Fatalf("signals=%d want %d", got, tc.want)
			}
		})
	}
}

func TestFullSignalQueueDoesNotFailCommit(t *testing.T) {
	bridge := &CreationSignals{queue: make(chan creationSignal, 1)}
	bridge.enqueue(uuid.New(), uuid.New())
	tx := wrapCreationTx(&signalTestTx{}, bridge.enqueue)
	tx.record(uuid.New(), uuid.New())
	if err := tx.Commit(context.Background()); err != nil {
		t.Fatalf("commit with full signal queue: %v", err)
	}
}
