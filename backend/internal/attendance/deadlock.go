package attendance

import (
	"errors"

	"github.com/jackc/pgx/v5/pgconn"
)

const sqlStateDeadlockDetected = "40P01"

// retryDeadlock runs a whole transaction again, once, when PostgreSQL cancelled
// it to break a deadlock. Starting a session locks rows in another order than
// attendance decisions, so a cancelled decision is safe to repeat.
func retryDeadlock[T any](transact func() (T, error)) (T, error) {
	outcome, err := transact()
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == sqlStateDeadlockDetected {
		return transact()
	}
	return outcome, err
}
