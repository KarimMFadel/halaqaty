//go:build integration

package integration

import (
	"context"
	"fmt"
	"os"
	"path/filepath"
	"testing"
)

const (
	migration034Up   = "000034_circle_capacity_thirty.up.sql"
	migration034Down = "000034_circle_capacity_thirty.down.sql"
)

func TestCircleCapacityMigration_LowersToThirtyAndKeepsEveryMember(t *testing.T) {
	f := newClosureMigrationFixture(t)
	f.migrate(t, migration030Up)
	f.exec(t, `UPDATE circles SET max_capacity = 50 WHERE id = $1::uuid`, f.circle)
	small := f.id(t, `INSERT INTO circles (name, teacher_id, invite_code, max_capacity)
		VALUES ('Small', $1::uuid, 'HLQ-SMAL', 12) RETURNING id::text`, f.owner)
	for i := 0; i < 34; i++ {
		f.join(t, f.user(t, fmt.Sprintf("capacity-student-%d", i)), "student")
	}
	before := f.memberCount(t)

	f.migrate(t, migration034Up)

	if got := f.capacity(t, f.circle); got != 30 {
		t.Fatalf("capacity above 30 after migration: got %d want 30", got)
	}
	if got := f.capacity(t, small); got != 12 {
		t.Fatalf("capacity below 30 changed: got %d want 12", got)
	}
	if after := f.memberCount(t); after != before {
		t.Fatalf("members after migration: got %d want %d", after, before)
	}
	defaulted := f.id(t, `INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ('Default', $1::uuid, 'HLQ-DFLT') RETURNING id::text`, f.owner)
	if got := f.capacity(t, defaulted); got != 30 {
		t.Fatalf("default capacity: got %d want 30", got)
	}
	f.expectRejected(t, "capacity 31", `UPDATE circles SET max_capacity = 31 WHERE id = $1::uuid`, small)

	sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration034Down))
	if err != nil {
		t.Fatal(err)
	}
	if err := f.execError(string(sql)); err != nil {
		t.Fatalf("down: %v", err)
	}
	f.exec(t, `UPDATE circles SET max_capacity = 200 WHERE id = $1::uuid`, small)
	f.migrate(t, migration034Up)
	if got := f.capacity(t, small); got != 30 {
		t.Fatalf("capacity after up-down-up: got %d want 30", got)
	}
}

func (f *closureMigrationFixture) capacity(t *testing.T, circleID string) int {
	t.Helper()
	var capacity int
	if err := f.pool.QueryRow(context.Background(), `SELECT max_capacity FROM circles WHERE id = $1::uuid`, circleID).Scan(&capacity); err != nil {
		t.Fatalf("read capacity: %v", err)
	}
	return capacity
}

func (f *closureMigrationFixture) memberCount(t *testing.T) int {
	t.Helper()
	var count int
	if err := f.pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM circle_members WHERE circle_id = $1::uuid`, f.circle).Scan(&count); err != nil {
		t.Fatalf("count members: %v", err)
	}
	return count
}
