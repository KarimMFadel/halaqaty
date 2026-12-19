package attendance

import (
	"encoding/base64"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
)

// ExcuseCursor is a position in a list ordered by submission, newest first.
type ExcuseCursor struct {
	SubmittedAt time.Time
	ID          string
}

// String renders the cursor as an opaque URL-safe token.
func (c ExcuseCursor) String() string {
	return base64.RawURLEncoding.EncodeToString([]byte(c.SubmittedAt.UTC().Format(time.RFC3339Nano) + "|" + c.ID))
}

// ParseExcuseCursor reads a token made by ExcuseCursor.String.
func ParseExcuseCursor(token string) (ExcuseCursor, error) {
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil {
		return ExcuseCursor{}, err
	}
	instant, rawID, found := strings.Cut(string(raw), "|")
	if !found {
		return ExcuseCursor{}, errors.New("excuse cursor must contain an instant and an ID")
	}
	submittedAt, err := time.Parse(time.RFC3339Nano, instant)
	if err != nil {
		return ExcuseCursor{}, err
	}
	id, err := uuid.Parse(rawID)
	if err != nil {
		return ExcuseCursor{}, err
	}
	return ExcuseCursor{SubmittedAt: submittedAt, ID: id.String()}, nil
}
