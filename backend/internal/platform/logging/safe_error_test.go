package logging

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5/pgconn"
)

func TestSafeError_KeepsOperationAndFacts(t *testing.T) {
	duplicate := &pgconn.PgError{
		Severity: "ERROR", Code: "23505", TableName: "users", ConstraintName: "users_email_key",
		Message: "duplicate key value violates unique constraint", Detail: "Key (email)=(person@example.com) already exists.",
	}
	var empty []int
	index := 5
	outOfRange := func() (err error) {
		defer func() { err = recover().(error) }()
		_ = empty[index]
		return nil
	}()
	tests := map[string]struct {
		err  error
		want string
	}{
		"nil":           {nil, ""},
		"plain text":    {fmt.Errorf("start session: %w", errors.New("session room key is required")), "start session: session room key is required"},
		"database":      {fmt.Errorf("insert user: %w", duplicate), "insert user [postgres 23505 table=users constraint=users_email_key]"},
		"timeout":       {fmt.Errorf("list 3 circles: %w", context.DeadlineExceeded), "[context deadline exceeded]"},
		"runtime error": {fmt.Errorf("callback failed: %w", outOfRange), "callback failed: runtime error [runtime error: index out of range [5] with length 0]"},
		"two causes":    {fmt.Errorf("join: %w: %w", errors.New("media unavailable"), &pgconn.PgError{Severity: "ERROR", Code: "08006"}), "join: media unavailable [postgres 08006]"},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			if got := SafeError(tt.err); got != tt.want {
				t.Errorf("SafeError() = %q, want %q", got, tt.want)
			}
		})
	}
}

func TestSafeError_DropsValues(t *testing.T) {
	secrets := []string{"person@example.com", "eyJhbGci", "ممتاز", "Ahmed", "ahmed", "he reads well", "0100200300"}
	errs := []error{
		&pgconn.PgError{Severity: "ERROR", Code: "22P02", Message: `invalid input value for enum: "ahmed"`, Where: "he reads well"},
		errors.New(`unable to encode "note: he reads well: ahmed" into text format`),
		errors.New("no user with the email: person@example.com"),
		errors.New("cannot find name: Ahmed Ali"),
		errors.New("cannot find name: ahmed"),
		errors.New("token is expired: eyJhbGci.abc.def"),
		errors.New("message rejected: ممتاز"),
		errors.New("bad phone: 0100200300"),
		errors.Join(errors.New("first failure"), errors.New("Ahmed")),
	}
	for _, err := range errs {
		got := SafeError(fmt.Errorf("save message: %w", err))
		if !strings.HasPrefix(got, "save message") {
			t.Errorf("SafeError() = %q, want the operation kept", got)
		}
		for _, secret := range secrets {
			if strings.Contains(got, secret) {
				t.Errorf("SafeError() = %q, leaks %q", got, secret)
			}
		}
	}
}

func TestSafePanic_DropsValues(t *testing.T) {
	tests := map[string]struct {
		value any
		want  string
	}{
		"constant text": {"handler is not configured", "handler is not configured"},
		"quoted value":  {`bad email "person@example.com"`, "[string]"},
		"error":         {fmt.Errorf("read user: %w", errors.New("person@example.com")), "read user [*errors.errorString]"},
		"other":         {42, "[int]"},
	}
	for name, tt := range tests {
		t.Run(name, func(t *testing.T) {
			if got := SafePanic(tt.value); got != tt.want {
				t.Errorf("SafePanic() = %q, want %q", got, tt.want)
			}
		})
	}
}
