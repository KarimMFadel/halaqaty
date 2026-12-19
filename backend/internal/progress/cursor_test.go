package progress

import (
	"testing"
	"time"
)

// PostgreSQL stores microseconds; losing them would repeat or skip rows.
func TestCursor_RoundTripKeepsMicroseconds(t *testing.T) {
	want := Cursor{At: time.Date(2026, 3, 5, 20, 30, 1, 123456000, time.UTC), ID: "6f9619ff-8b86-4d01-b42d-00cf4fc964ff"}
	got, err := ParseCursor(want.String())
	if err != nil || !got.At.Equal(want.At) || got.ID != want.ID {
		t.Fatalf("round trip = %+v, %v; want %+v", got, err, want)
	}
}
