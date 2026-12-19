package queue

import (
	"context"
	"errors"
	"slices"
	"testing"

	"github.com/jackc/pgx/v5"
)

// commitStubTx stands in for pgx.Tx at the driver boundary so a test can fail
// or interrupt COMMIT itself.
type commitStubTx struct {
	pgx.Tx
	commit func(context.Context) error
}

func (s commitStubTx) Commit(ctx context.Context) error { return s.commit(ctx) }
func (commitStubTx) Rollback(context.Context) error     { return nil }

func TestWithQueueTx_OnCommitHooksFollowCommitOutcome(t *testing.T) {
	errCommit := errors.New("commit failed")
	tests := []struct {
		name         string
		cancelInBody bool
		commit       func(ctx context.Context, cancelRequest func()) error
		wantErr      error
		wantSteps    []string
	}{
		{"hooks run after commit", false,
			func(context.Context, func()) error { return nil }, nil, []string{"commit", "hook"}},
		{"failed commit runs no hooks", false,
			func(context.Context, func()) error { return errCommit }, errCommit, []string{"commit"}},
		{"request cancelled during commit still runs hooks", false,
			func(ctx context.Context, cancelRequest func()) error { cancelRequest(); return ctx.Err() }, nil, []string{"commit", "hook"}},
		{"request cancelled before commit does not commit", true,
			func(context.Context, func()) error { return nil }, context.Canceled, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			defer cancel()
			var steps []string
			begin := func(context.Context) (pgx.Tx, error) {
				return commitStubTx{commit: func(commitCtx context.Context) error {
					steps = append(steps, "commit")
					return tt.commit(commitCtx, cancel)
				}}, nil
			}

			err := withQueueTx(ctx, begin, func(tx *Tx) error {
				tx.onCommit(func() { steps = append(steps, "hook") })
				if tt.cancelInBody {
					cancel()
				}
				return nil
			})

			if !errors.Is(err, tt.wantErr) {
				t.Fatalf("error = %v, want %v", err, tt.wantErr)
			}
			if !slices.Equal(steps, tt.wantSteps) {
				t.Fatalf("steps = %v, want %v", steps, tt.wantSteps)
			}
		})
	}
}
