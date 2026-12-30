package logging

import (
	"context"
	"errors"
	"fmt"
	"io"
	"net"
	"regexp"
	"runtime"
	"strings"
	"syscall"

	"github.com/jackc/pgx/v5/pgconn"
)

// maxSafeSegment caps one ": "-separated part of an error text.
const maxSafeSegment = 80

// plainSegment matches words only. Quotes, digits, "@", non-Latin letters and a
// leading capital are what a value looks like, so they end the readable text.
var plainSegment = regexp.MustCompile(`^[a-z][A-Za-z_-]*( [A-Za-z][A-Za-z_-]*)*$`)

// FactError is an error from a provider adapter that can name a fact without
// user data, such as a provider's error code.
type FactError interface {
	error
	LogFact() string
}

// SafeError describes an error for the log without the values it may carry. A
// database or provider message can quote a row, an email or a message text, so
// only the leading plain words are kept ("update profile: read user"), followed
// by facts that hold no user data, such as the SQLSTATE and constraint name.
func SafeError(err error) string {
	if err == nil {
		return ""
	}
	text, complete := plainPrefix(err.Error())
	if complete {
		return text
	}
	return strings.TrimSpace(text + " [" + errorFacts(err) + "]")
}

// SafePanic describes a recovered panic value under the same rule.
func SafePanic(value any) string {
	if err, ok := value.(error); ok {
		return SafeError(err)
	}
	if text, ok := value.(string); ok {
		if prefix, complete := plainPrefix(text); complete {
			return prefix
		}
	}
	return fmt.Sprintf("[%T]", value)
}

// plainPrefix returns the leading segments made of plain words, and whether
// that is the whole text. It stops at the first other segment, because a value
// that holds ": " would otherwise be read as further segments.
func plainPrefix(text string) (string, bool) {
	segments := strings.Split(text, ": ")
	for i, segment := range segments {
		// One word alone after the first segment can be a bare value.
		if len(segment) > maxSafeSegment || !plainSegment.MatchString(segment) || (i > 0 && !strings.Contains(segment, " ")) {
			return strings.Join(segments[:i], ": "), false
		}
	}
	return text, true
}

func errorFacts(err error) string {
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) {
		facts := "postgres " + pgErr.Code
		if pgErr.TableName != "" {
			facts += " table=" + pgErr.TableName
		}
		if pgErr.ConstraintName != "" {
			facts += " constraint=" + pgErr.ConstraintName
		}
		return facts
	}
	var described FactError
	if errors.As(err, &described) {
		return described.LogFact()
	}
	// Runtime errors hold only types, indexes and lengths.
	var runtimeErr runtime.Error
	if errors.As(err, &runtimeErr) {
		return runtimeErr.Error()
	}
	for _, known := range []error{context.DeadlineExceeded, context.Canceled, io.ErrUnexpectedEOF, io.EOF} {
		if errors.Is(err, known) {
			return known.Error()
		}
	}
	var errno syscall.Errno
	if errors.As(err, &errno) {
		return errno.Error()
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return "network timeout"
	}
	return fmt.Sprintf("%T", rootCause(err))
}

// rootCause follows the last wrapped error, which is the cause in "%w: %w".
func rootCause(err error) error {
	for {
		var next error
		switch wrapped := err.(type) {
		case interface{ Unwrap() error }:
			next = wrapped.Unwrap()
		case interface{ Unwrap() []error }:
			if all := wrapped.Unwrap(); len(all) > 0 {
				next = all[len(all)-1]
			}
		}
		if next == nil {
			return err
		}
		err = next
	}
}
