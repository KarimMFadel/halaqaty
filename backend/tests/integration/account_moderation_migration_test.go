//go:build integration

package integration

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// The down migration would let a person whom staff closed return, so it refuses
// until nobody is closed; then up, down and up again all work (ADR-045).
func TestAccountModerationMigration_DownRefusesWhileSomeoneIsClosed(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	run := func(file string) error {
		t.Helper()
		sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", file))
		if err != nil {
			t.Fatal(err)
		}
		tx, err := f.Pool.Begin(t.Context())
		if err != nil {
			t.Fatal(err)
		}
		defer func() { _ = tx.Rollback(t.Context()) }()
		if _, err := tx.Exec(t.Context(), string(sql)); err != nil {
			return err
		}
		return tx.Commit(t.Context())
	}
	const up, down = "000044_account_moderation.up.sql", "000044_account_moderation.down.sql"
	person := f.User("Closed")
	if _, err := f.Pool.Exec(t.Context(), `UPDATE users SET closed_by_staff_at = NOW() WHERE id = $1::uuid`, person); err == nil {
		t.Fatal("an open account was marked as closed by staff")
	}
	f.Exec(`UPDATE users SET deleted_at = NOW(), closed_by_staff_at = NOW() WHERE id = $1::uuid`, person)
	if err := run(down); err == nil || !strings.Contains(err.Error(), "closed by staff") {
		t.Fatalf("down = %v, want a refusal", err)
	}
	f.Exec(`UPDATE users SET deleted_at = NULL, closed_by_staff_at = NULL WHERE id = $1::uuid`, person)
	for _, file := range []string{down, up} {
		if err := run(file); err != nil {
			t.Fatalf("%s: %v", file, err)
		}
	}
}
