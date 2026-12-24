package moderation

import (
	"encoding/base64"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
)

// cursor is a position in the review list.
type cursor struct {
	at time.Time
	id uuid.UUID
}

// String renders the cursor as an opaque URL-safe token.
func (c cursor) String() string {
	return base64.RawURLEncoding.EncodeToString([]byte(c.at.UTC().Format(time.RFC3339Nano) + "|" + c.id.String()))
}

func parseCursor(token string) (*cursor, error) {
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil {
		return nil, err
	}
	instant, rawID, found := strings.Cut(string(raw), "|")
	if !found {
		return nil, errors.New("report cursor must contain an instant and an ID")
	}
	at, err := time.Parse(time.RFC3339Nano, instant)
	if err != nil {
		return nil, err
	}
	id, err := uuid.Parse(rawID)
	if err != nil {
		return nil, err
	}
	return &cursor{at: at, id: id}, nil
}
