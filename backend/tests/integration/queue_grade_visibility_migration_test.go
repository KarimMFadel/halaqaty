//go:build integration

package integration

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	migration024Up   = "000024_remove_managers_only_grade_visibility.up.sql"
	migration024Down = "000024_remove_managers_only_grade_visibility.down.sql"
)

func TestGradeVisibilityMigration_ConvertsManagersOnlyAndTightensConstraint(t *testing.T) {
	ctx := context.Background()
	pool := openPool(t, ctx)
	defer pool.Close()
	conn := acquireConn(t, pool, ctx)
	defer conn.Release()

	schema := uniqueSchemaName(t)
	createSchema(t, conn, ctx, schema)
	defer dropSchema(t, pool, ctx, schema)
	for _, migration := range recitationQueueHeadMigrations {
		runMigrationFile(t, conn, ctx, migration)
	}

	userID := seedLiveSessionUser(t, conn, ctx, "grade-visibility")
	circleID := seedLiveSessionCircle(t, conn, ctx, userID)
	managersOnly := insertSessionWithGradeVisibility(t, conn, ctx, circleID, userID, "managers_only")
	managersAndStudent := insertSessionWithGradeVisibility(t, conn, ctx, circleID, userID, "managers_and_student")
	allParticipants := insertSessionWithGradeVisibility(t, conn, ctx, circleID, userID, "all_participants")

	runMigrationFile(t, conn, ctx, migration024Up)

	// Conversion is an effective policy change, so only that row's version moves.
	assertGradeVisibility(t, conn, ctx, managersOnly, "managers_and_student", 2)
	assertGradeVisibility(t, conn, ctx, managersAndStudent, "managers_and_student", 1)
	assertGradeVisibility(t, conn, ctx, allParticipants, "all_participants", 1)
	expectViolations(t, conn, ctx, []sqlViolationCase{{"removed managers_only", `
		INSERT INTO sessions (circle_id, created_by, queue_grade_visibility)
		VALUES ($1::uuid, $2::uuid, 'managers_only')`, "23514", []any{circleID, userID}}})

	runMigrationFile(t, conn, ctx, migration024Down)

	// Down restores the old constraint but cannot restore converted values.
	assertGradeVisibility(t, conn, ctx, managersOnly, "managers_and_student", 2)
	insertSessionWithGradeVisibility(t, conn, ctx, circleID, userID, "managers_only")
	expectViolations(t, conn, ctx, []sqlViolationCase{{"unknown value after down", `
		INSERT INTO sessions (circle_id, created_by, queue_grade_visibility)
		VALUES ($1::uuid, $2::uuid, 'nobody')`, "23514", []any{circleID, userID}}})
}

func insertSessionWithGradeVisibility(t *testing.T, conn *pgxpool.Conn, ctx context.Context, circleID, userID, visibility string) string {
	t.Helper()
	var id string
	if err := conn.QueryRow(ctx, `
		INSERT INTO sessions (circle_id, created_by, queue_grade_visibility)
		VALUES ($1::uuid, $2::uuid, $3)
		RETURNING id::text
	`, circleID, userID, visibility).Scan(&id); err != nil {
		t.Fatalf("insert session with grade visibility %q: %v", visibility, err)
	}
	return id
}

func assertGradeVisibility(t *testing.T, conn *pgxpool.Conn, ctx context.Context, sessionID, want string, wantVersion int64) {
	t.Helper()
	var got string
	var version int64
	if err := conn.QueryRow(ctx, `
		SELECT queue_grade_visibility, queue_policy_version FROM sessions WHERE id = $1::uuid
	`, sessionID).Scan(&got, &version); err != nil {
		t.Fatalf("read grade visibility: %v", err)
	}
	if got != want || version != wantVersion {
		t.Fatalf("session %s: grade visibility=%q version=%d, want %q version=%d", sessionID, got, version, want, wantVersion)
	}
}
