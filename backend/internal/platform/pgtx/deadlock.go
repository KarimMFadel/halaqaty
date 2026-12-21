// Package pgtx holds rules for PostgreSQL transactions shared by features.
package pgtx

import (
	"errors"

	"github.com/jackc/pgx/v5/pgconn"
)

const sqlStateDeadlockDetected = "40P01"

// RetryDeadlock runs a whole transaction again, once, when PostgreSQL cancelled
// it to break a deadlock. Two owners who are members of each other's circles and
// close their accounts at once can still block each other. transact must begin
// its own transaction and have no effect outside the database, because it can run
// twice.
func RetryDeadlock[T any](transact func() (T, error)) (T, error) {
	outcome, err := transact()
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == sqlStateDeadlockDetected {
		return transact()
	}
	return outcome, err
}
