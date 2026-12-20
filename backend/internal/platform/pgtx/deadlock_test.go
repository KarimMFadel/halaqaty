package pgtx

import (
	"errors"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestRetryDeadlock_RunsAgainOnlyOnceAndOnlyForDeadlocks(t *testing.T) {
	deadlock := fmt.Errorf("lock session: %w", &pgconn.PgError{Code: "40P01"})
	other := &pgconn.PgError{Code: "23505"}
	for _, tc := range []struct {
		name     string
		failures []error
		runs     int
		err      error
	}{
		{"success", nil, 1, nil},
		{"one deadlock", []error{deadlock}, 2, nil},
		{"two deadlocks", []error{deadlock, deadlock}, 2, deadlock},
		{"another failure", []error{other}, 1, other},
	} {
		t.Run(tc.name, func(t *testing.T) {
			runs := 0
			_, err := RetryDeadlock(func() (int, error) {
				runs++
				if runs <= len(tc.failures) {
					return 0, tc.failures[runs-1]
				}
				return 0, nil
			})
			if runs != tc.runs || !errors.Is(err, tc.err) {
				t.Fatalf("ran %d times with %v, want %d with %v", runs, err, tc.runs, tc.err)
			}
		})
	}
}
