//go:build integration || contract

package testsupport

import (
	"context"
	"time"
)

// SignIns stands in for the sign-in provider. Its zero value never ended a
// sign-in.
type SignIns struct {
	// Ended is when the sign-ins last ended. End sets it to now.
	Ended time.Time
	// ReadErr and EndErr make the provider fail.
	ReadErr, EndErr error
}

// ValidAfter returns when the sign-ins last ended.
func (s *SignIns) ValidAfter(context.Context, string) (time.Time, error) {
	return s.Ended, s.ReadErr
}

// End makes every earlier sign-in void.
func (s *SignIns) End(context.Context, string) error {
	if s.EndErr != nil {
		return s.EndErr
	}
	s.Ended = time.Now()
	return nil
}
