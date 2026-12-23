package auth

import (
	"strings"
	"testing"
	"time"
)

// The worker list and the daily list are read together; for an ID in both, the
// latest erasure date wins with its keep_name.
func TestParseErasedListsReadsBothFormatsAndKeepsTheNewestRequest(t *testing.T) {
	joined := "22222222-2222-2222-2222-222222222222,2026-12-01 08:00:00+00,t\n" +
		"11111111-1111-1111-1111-111111111111,2027-01-20T08:30:00.000123Z,f\n" +
		"22222222-2222-2222-2222-222222222222,2027-01-05T10:00:00Z,f\n"
	entries, err := ParseErasedLists(strings.NewReader(joined))
	if err != nil {
		t.Fatalf("ParseErasedLists: %v", err)
	}
	want := []ErasedListEntry{
		{UserID: "11111111-1111-1111-1111-111111111111", EraseAfter: time.Date(2027, 1, 20, 8, 30, 0, 123000, time.UTC)},
		{UserID: "22222222-2222-2222-2222-222222222222", EraseAfter: time.Date(2027, 1, 5, 10, 0, 0, 0, time.UTC)},
	}
	if len(entries) != len(want) {
		t.Fatalf("entries = %+v", entries)
	}
	for i := range want {
		if entries[i].UserID != want[i].UserID || !entries[i].EraseAfter.Equal(want[i].EraseAfter) || entries[i].KeepName != want[i].KeepName {
			t.Fatalf("entry %d = %+v, want %+v", i, entries[i], want[i])
		}
	}
}

// The worker writes its own list, so what it writes must read back the same.
func TestParseErasedListsReadsWhatTheWorkerWrites(t *testing.T) {
	written := twoErasedEntries()
	entries, err := ParseErasedLists(strings.NewReader(string(encodeErasedList(written))))
	if err != nil {
		t.Fatal(err)
	}
	for i := range written {
		if entries[i].UserID != written[i].UserID || !entries[i].EraseAfter.Equal(written[i].EraseAfter) || entries[i].KeepName != written[i].KeepName {
			t.Fatalf("entry %d = %+v, want %+v", i, entries[i], written[i])
		}
	}
}

// A damaged list stops the step: re-applying part of it would open people the
// rest of it holds.
func TestParseErasedListsRefusesADamagedList(t *testing.T) {
	for name, list := range map[string]string{
		"old two-column list": "11111111-1111-1111-1111-111111111111,t\n",
		"not a UUID":          "someone,2027-01-05T10:00:00Z,t\n",
		"no time zone":        "11111111-1111-1111-1111-111111111111,2027-01-05 10:00:00,t\n",
		"bad keep_name":       "11111111-1111-1111-1111-111111111111,2027-01-05T10:00:00Z,maybe\n",
	} {
		if _, err := ParseErasedLists(strings.NewReader(list)); err == nil {
			t.Errorf("%s was accepted", name)
		}
	}
}
