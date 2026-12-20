// Package pgtx holds rules for PostgreSQL transactions shared by features.
package pgtx

import (
	"errors"

	"github.com/jackc/pgx/v5/pgconn"
)

const sqlStateDeadlockDetected = "40P01"

// RetryDeadlock runs a whole transaction again, once, when PostgreSQL cancelled
// it to break a deadlock. Closing an account locks the user exclusively before
// the circle, the opposite of attendance corrections, excuses, and session
// start. transact must begin its own transaction and have no effect outside the
// database, because it can run twice.
func RetryDeadlock[T any](transact func() (T, error)) (T, error) {
	outcome, err := transact()
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == sqlStateDeadlockDetected {
		return transact()
	}
	return outcome, err
}
