//go:build integration

package auth_test

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
)

// The list holds people waiting for erasure and people erased in the last 35
// days, which reaches past every kept dump, and nobody else (SP-002, SP-003).
func TestListErasedForExport_HoldsPendingAndRecentlyErased(t *testing.T) {
	f := newClosureFixture(t)
	pending, recent, old, deactivated := f.User("Pending"), f.User("Recent"), f.User("Old"), f.User("Deactivated")
	f.Exec(`UPDATE users SET deleted_at = NOW(), erase_after = NOW() + INTERVAL '30 days', keep_name = TRUE WHERE id = $1::uuid`, pending)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '40 days', erase_after = NOW() - INTERVAL '10 days',
		erased_at = NOW() - INTERVAL '10 days', email = NULL WHERE id = $1::uuid`, recent)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '80 days', erase_after = NOW() - INTERVAL '50 days',
		erased_at = NOW() - INTERVAL '50 days', email = NULL WHERE id = $1::uuid`, old)
	f.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, deactivated)

	entries, err := f.repo.ListErasedForExport(context.Background())
	if err != nil {
		t.Fatalf("ListErasedForExport: %v", err)
	}
	got := map[string]auth.ErasedListEntry{}
	for _, entry := range entries {
		got[entry.UserID] = entry
	}
	if len(got) != 2 {
		t.Fatalf("entries = %+v, want only the pending and the recent one", entries)
	}
	if entry := got[pending]; !entry.KeepName || time.Until(entry.EraseAfter) < 29*24*time.Hour {
		t.Fatalf("pending entry = %+v", entry)
	}
	if entry, ok := got[recent]; !ok || entry.KeepName || time.Since(entry.EraseAfter) < 9*24*time.Hour {
		t.Fatalf("recent entry = %+v", entry)
	}
	for i := 1; i < len(entries); i++ {
		if entries[i-1].UserID >= entries[i].UserID {
			t.Fatalf("entries are not in ID order, so an unchanged list could look changed: %+v", entries)
		}
	}
}
