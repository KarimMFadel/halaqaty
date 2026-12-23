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
	lists, err := ParseErasedLists(strings.NewReader(joined))
	if err != nil {
		t.Fatalf("ParseErasedLists: %v", err)
	}
	entries := lists.Entries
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
	lists, err := ParseErasedLists(strings.NewReader(string(encodeErasedList(written, time.Now()))))
	if err != nil {
		t.Fatal(err)
	}
	entries := lists.Entries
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
		"bad written time":    "# written yesterday\n11111111-1111-1111-1111-111111111111,2027-01-05T10:00:00Z,t\n# end 1\n",
		"cut short, no end":   "# written 2026-12-22T15:00:00Z\n11111111-1111-1111-1111-111111111111,2027-01-05T10:00:00Z,t\n",
		"cut short, empty":    "# written 2026-12-22T15:00:00Z\n",
		"wrong count":         "# written 2026-12-22T15:00:00Z\n11111111-1111-1111-1111-111111111111,2027-01-05T10:00:00Z,t\n# end 2\n",
		"end without start":   "11111111-1111-1111-1111-111111111111,2027-01-05T10:00:00Z,t\n# end 1\n",
		"next list too early": "# written 2026-12-20T15:00:00Z\n# written 2026-12-22T15:00:00Z\n# end 0\n",
	} {
		if _, err := ParseErasedLists(strings.NewReader(list)); err == nil {
			t.Errorf("%s was accepted", name)
		}
	}
}

const (
	stayed  = "11111111-1111-1111-1111-111111111111"
	leaving = "22222222-2222-2222-2222-222222222222"
	asked   = "33333333-3333-3333-3333-333333333333"
)

// A person waiting in the dump's list but missing from a list written later
// cancelled their deletion after the dump: the restore keeps their account
// open (Karim, 2026-12-23).
func TestParseErasedListsFindsWhoCancelledAfterTheDump(t *testing.T) {
	daily := "# written 2026-12-20T03:00:00Z\n" +
		stayed + ",2027-01-10 08:00:00+00,f\n" +
		leaving + ",2027-01-12 08:00:00+00,t\n# end 2\n"
	hourly := "# written 2026-12-22T15:00:00Z\n" +
		leaving + ",2027-01-12T08:00:00Z,t\n" +
		asked + ",2027-01-21T09:00:00Z,f\n# end 2\n"
	for name, joined := range map[string]string{"daily first": daily + hourly, "hourly first": hourly + daily} {
		lists, err := ParseErasedLists(strings.NewReader(joined))
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if len(lists.Cancelled) != 1 || lists.Cancelled[0] != stayed {
			t.Errorf("%s: cancelled = %v, want only %s", name, lists.Cancelled, stayed)
		}
		if len(lists.Entries) != 2 || lists.Entries[0].UserID != leaving || lists.Entries[1].UserID != asked {
			t.Errorf("%s: entries = %+v, want the two still listed", name, lists.Entries)
		}
	}
}

// Without a later list nothing counts as cancelled: a missing or failing export
// must never reopen someone who asked to be deleted. Lines before the first
// "# written" line are a list of unknown age, such as a daily list written
// before lists carried a time; a person in it may have asked later, so stays.
func TestParseErasedListsCancelsNobodyWithoutALaterList(t *testing.T) {
	older := "# written 2026-12-20T03:00:00Z\n" + stayed + ",2027-01-10T08:00:00Z,f\n# end 1\n"
	later := "# written 2026-12-22T15:00:00Z\n" + leaving + ",2027-01-12T08:00:00Z,t\n# end 1\n"
	for name, joined := range map[string]string{
		"one list":          older,
		"no times":          stayed + ",2027-01-10T08:00:00Z,f\n" + leaving + ",2027-01-12T08:00:00Z,t\n",
		"also of no age":    stayed + ",2027-01-10T08:00:00Z,f\n" + older + later,
		"same written time": older + "# written 2026-12-20T03:00:00Z\n" + leaving + ",2027-01-12T08:00:00Z,t\n# end 1\n",
		// A list without a time after a timed one, such as a damaged
		// database's export, stays its own list of unknown age.
		"no time after timed": older + later + stayed + ",2027-01-10T08:00:00Z,f\n",
	} {
		lists, err := ParseErasedLists(strings.NewReader(joined))
		if err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if len(lists.Cancelled) != 0 {
			t.Errorf("%s: cancelled = %v, want nobody", name, lists.Cancelled)
		}
	}
}
