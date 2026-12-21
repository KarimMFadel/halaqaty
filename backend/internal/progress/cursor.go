package progress

import (
	"encoding/base64"
	"errors"
	"strings"
	"time"

	"github.com/google/uuid"
)

// Cursor is a position in a list ordered by (instant, ID), newest first.
type Cursor struct {
	At time.Time
	ID string
}

// Page asks for up to Limit rows after a position.
type Page struct {
	Limit int
	After *Cursor
}

// String renders the cursor as an opaque URL-safe token.
func (c Cursor) String() string {
	return base64.RawURLEncoding.EncodeToString([]byte(c.At.UTC().Format(time.RFC3339Nano) + "|" + c.ID))
}

// ParseCursor reads a token made by Cursor.String.
func ParseCursor(token string) (Cursor, error) {
	raw, err := base64.RawURLEncoding.DecodeString(token)
	if err != nil {
		return Cursor{}, err
	}
	instant, rawID, found := strings.Cut(string(raw), "|")
	if !found {
		return Cursor{}, errors.New("progress cursor must contain an instant and an ID")
	}
	at, err := time.Parse(time.RFC3339Nano, instant)
	if err != nil {
		return Cursor{}, err
	}
	id, err := uuid.Parse(rawID)
	if err != nil {
		return Cursor{}, err
	}
	return Cursor{At: at, ID: id.String()}, nil
}

// args returns the two keyset parameters, or nulls for the first page.
func (p Page) args() (any, any) {
	if p.After == nil {
		return nil, nil
	}
	return p.After.At, p.After.ID
}

// paginate trims the extra row that each query fetches to detect a next page.
func paginate[T any](rows []T, limit int, position func(T) Cursor) ([]T, *string) {
	if len(rows) <= limit {
		return rows, nil
	}
	next := position(rows[limit-1]).String()
	return rows[:limit], &next
}
