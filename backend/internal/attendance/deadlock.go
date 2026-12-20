package attendance

import (
	"errors"

	"github.com/jackc/pgx/v5/pgconn"
)

const sqlStateDeadlockDetected = "40P01"

// retryDeadlock runs a whole transaction again, once, when PostgreSQL cancelled
// it to break a deadlock. Removing a member and closing an account lock the user
// before the circle, the opposite of attendance corrections and excuses.
func retryDeadlock[T any](transact func() (T, error)) (T, error) {
	outcome, err := transact()
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) && pgErr.Code == sqlStateDeadlockDetected {
		return transact()
	}
	return outcome, err
}
