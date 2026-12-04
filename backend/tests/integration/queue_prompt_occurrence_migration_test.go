//go:build integration

package integration

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/jackc/pgx/v5/pgconn"
)

const occurrenceUp = "000023_queue_prompt_occurrences.up.sql"
const occurrenceDown = "000023_queue_prompt_occurrences.down.sql"

func TestOccurrenceMigration(t *testing.T) {
	ctx := context.Background()
	pool := openPool(t, ctx)
	defer pool.Close()
	conn := acquireConn(t, pool, ctx)
	defer conn.Release()
	schema := uniqueSchemaName(t)
	createSchema(t, conn, ctx, schema)
	defer dropSchema(t, pool, ctx, schema)
	for _, migration := range append(notificationHeadMigrations, migration021Up, "000022_circle_invitations.up.sql") {
		runMigrationFile(t, conn, ctx, migration)
	}
	user := seedLiveSessionUser(t, conn, ctx, "occurrence-migration")
	recipient := seedLiveSessionUser(t, conn, ctx, "occurrence-recipient")
	circle := seedLiveSessionCircle(t, conn, ctx, user)
	session := insertLiveSession(t, conn, ctx, circle, user, "")
	round := insertRecitationRound(t, conn, ctx, session, user, "prepared", 1)
	entry := insertQueueEntry(t, conn, ctx, round, user, "waiting", 1)
	var parent string
	if err := conn.QueryRow(ctx, `INSERT INTO queue_event_outbox(event_id,session_id,round_id,event_type,round_version,event_metadata) VALUES(gen_random_uuid(),$1,$2,'queue.updated',1,'{}') RETURNING event_id::text`, session, round).Scan(&parent); err != nil {
		t.Fatal(err)
	}
	runMigrationFile(t, conn, ctx, occurrenceUp)
	var legacy bool
	if err := conn.QueryRow(ctx, `SELECT source_event_at IS NULL FROM queue_event_outbox WHERE event_id=$1`, parent).Scan(&legacy); err != nil || !legacy {
		t.Fatalf("legacy timestamp: %v %v", legacy, err)
	}
	for _, tc := range []struct {
		name, metadata, timestamp string
		valid                     bool
	}{
		{"legacy", `{}`, `NULL`, true}, {"legacy timestamp", `{}`, `now()`, false},
		{"v1 empty", `{"prompt_occurrences_version":1,"prompt_occurrences":[]}`, `now()`, true},
		{"missing array", `{"prompt_occurrences_version":1}`, `now()`, false},
		{"null array", `{"prompt_occurrences_version":1,"prompt_occurrences":null}`, `now()`, false},
		{"object array", `{"prompt_occurrences_version":1,"prompt_occurrences":{}}`, `now()`, false},
		{"missing time", `{"prompt_occurrences_version":1,"prompt_occurrences":[]}`, `NULL`, false},
		{"null version", `{"prompt_occurrences_version":null,"prompt_occurrences":[]}`, `now()`, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := conn.Exec(ctx, `INSERT INTO queue_event_outbox(event_id,session_id,round_id,event_type,round_version,event_metadata,source_event_at) VALUES(gen_random_uuid(),$1,$2,'queue.updated',1,$3::jsonb,`+tc.timestamp+`)`, session, round, tc.metadata)
			if (err == nil) != tc.valid {
				t.Fatalf("got %v, valid=%v", err, tc.valid)
			}
			if !tc.valid {
				assertOccurrenceConstraint(t, err, "ck_event_outbox_prompt_occurrences")
			}
		})
	}
	insert := `INSERT INTO queue_prompt_occurrence_index(projected_event_id,parent_event_id,occurrence_ordinal,prompt_type,recipient_id,queue_entry_id,invalidated_at) VALUES(gen_random_uuid(),$1,$2,$3,$4,$5,$6)`
	if _, err := conn.Exec(ctx, insert, parent, 0, "queue.next_soon", recipient, entry, nil); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		name       string
		ordinal    int
		kind       string
		invalid    any
		constraint string
	}{
		{"duplicate ordinal", 0, "queue.your_turn", nil, "uq_prompt_occurrence_parent_ordinal"},
		{"duplicate active next", 1, "queue.next_soon", nil, "uq_prompt_occurrence_active_next"},
		{"negative ordinal", -1, "queue.your_turn", nil, "queue_prompt_occurrence_index_occurrence_ordinal_check"},
		{"invalid type", 2, "queue.bad", nil, "queue_prompt_occurrence_index_prompt_type_check"},
		{"invalidated your turn", 2, "queue.your_turn", time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC), "ck_prompt_occurrence_your_turn_valid"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := conn.Exec(ctx, insert, parent, tc.ordinal, tc.kind, recipient, entry, tc.invalid)
			assertOccurrenceConstraint(t, err, tc.constraint)
		})
	}
	for _, tc := range []struct{ query, id, constraint string }{
		{`DELETE FROM queue_event_outbox WHERE event_id=$1`, parent, "queue_prompt_occurrence_index_parent_event_id_fkey"},
		{`DELETE FROM users WHERE id=$1`, recipient, "queue_prompt_occurrence_index_recipient_id_fkey"},
		{`DELETE FROM recitation_queue_entries WHERE id=$1`, entry, "queue_prompt_occurrence_index_queue_entry_id_fkey"},
	} {
		_, err := conn.Exec(ctx, tc.query, tc.id)
		assertOccurrenceConstraint(t, err, tc.constraint)
	}
	if err := execMigrationFile(conn, ctx, occurrenceDown); !isPgErrorCode(t, err, "P0001") {
		t.Fatalf("expected rollback safeguard, got %v", err)
	}
	if _, err := conn.Exec(ctx, `UPDATE queue_prompt_occurrence_index SET invalidated_at=now()`); err != nil {
		t.Fatal(err)
	}
	if _, err := conn.Exec(ctx, insert, parent, 1, "queue.next_soon", recipient, entry, nil); err != nil {
		t.Fatalf("new occurrence after invalidation: %v", err)
	}
	tx, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `DELETE FROM queue_prompt_occurrence_index`); err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(ctx, `DELETE FROM queue_event_outbox WHERE event_id=$1`, parent); err != nil {
		t.Fatal(err)
	}
	if err := tx.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	var retained int
	if err := conn.QueryRow(ctx, `SELECT count(*) FROM queue_prompt_occurrence_index WHERE parent_event_id=$1`, parent).Scan(&retained); err != nil || retained != 2 {
		t.Fatalf("rollback did not retain occurrences: %d %v", retained, err)
	}
	tx, err = conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `DELETE FROM queue_prompt_occurrence_index WHERE parent_event_id=$1`, parent); err != nil {
		t.Fatal(err)
	}
	if _, err := tx.Exec(ctx, `DELETE FROM queue_event_outbox WHERE event_id=$1`, parent); err != nil {
		t.Fatal(err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	var parents, occurrences int
	if err := conn.QueryRow(ctx, `SELECT (SELECT count(*) FROM queue_event_outbox WHERE event_id=$1), (SELECT count(*) FROM queue_prompt_occurrence_index WHERE parent_event_id=$1)`, parent).Scan(&parents, &occurrences); err != nil || parents != 0 || occurrences != 0 {
		t.Fatalf("committed cleanup retained parents=%d occurrences=%d: %v", parents, occurrences, err)
	}
	if err := execMigrationFile(conn, ctx, occurrenceDown); !isPgErrorCode(t, err, "P0001") {
		t.Fatalf("expected versioned data rollback safeguard, got %v", err)
	}
	if _, err := conn.Exec(ctx, `DELETE FROM queue_event_outbox WHERE source_event_at IS NOT NULL`); err != nil {
		t.Fatal(err)
	}
	runMigrationFile(t, conn, ctx, occurrenceDown)
	runMigrationFile(t, conn, ctx, occurrenceUp)
}

func assertOccurrenceConstraint(t *testing.T, err error, constraint string) {
	t.Helper()
	var pgErr *pgconn.PgError
	if !errors.As(err, &pgErr) || pgErr.ConstraintName != constraint {
		t.Fatalf("got %v, want constraint %s", err, constraint)
	}
}

func TestOccurrenceMigration_DownWaitsForConcurrentWriter(t *testing.T) {
	ctx := context.Background()
	pool := openPool(t, ctx)
	defer pool.Close()
	conn := acquireConn(t, pool, ctx)
	defer conn.Release()
	schema := uniqueSchemaName(t)
	createSchema(t, conn, ctx, schema)
	defer dropSchema(t, pool, ctx, schema)
	for _, migration := range append(notificationHeadMigrations, migration021Up, "000022_circle_invitations.up.sql", occurrenceUp) {
		runMigrationFile(t, conn, ctx, migration)
	}
	user := seedLiveSessionUser(t, conn, ctx, "occurrence-writer")
	circle := seedLiveSessionCircle(t, conn, ctx, user)
	session := insertLiveSession(t, conn, ctx, circle, user, "")
	round := insertRecitationRound(t, conn, ctx, session, user, "prepared", 1)
	writer, err := conn.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = writer.Rollback(ctx) }()
	if _, err := writer.Exec(ctx, `INSERT INTO queue_event_outbox(event_id,session_id,round_id,event_type,round_version,event_metadata,source_event_at) VALUES(gen_random_uuid(),$1,$2,'queue.updated',1,'{"prompt_occurrences_version":1,"prompt_occurrences":[]}',now())`, session, round); err != nil {
		t.Fatal(err)
	}
	down := acquireConn(t, pool, ctx)
	defer down.Release()
	if _, err := down.Exec(ctx, `SELECT set_config('search_path', $1, false)`, schema); err != nil {
		t.Fatal(err)
	}
	var pid int
	if err := down.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&pid); err != nil {
		t.Fatal(err)
	}
	downCtx, cancelDown := context.WithTimeout(ctx, 10*time.Second)
	result := make(chan error, 1)
	done := make(chan struct{})
	go func() {
		defer close(done)
		result <- execMigrationFile(down, downCtx, occurrenceDown)
	}()
	defer func() { cancelDown(); <-done }()
	deadline := time.After(10 * time.Second)
	for {
		var blocked bool
		if err := conn.QueryRow(ctx, `SELECT cardinality(pg_blocking_pids($1)) > 0`, pid).Scan(&blocked); err != nil {
			t.Fatal(err)
		}
		if blocked {
			break
		}
		select {
		case err := <-result:
			t.Fatalf("down did not wait for writer: %v", err)
		case <-deadline:
			t.Fatal("down did not block")
		case <-time.After(10 * time.Millisecond):
		}
	}
	if err := writer.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	select {
	case err := <-result:
		if !isPgErrorCode(t, err, "P0001") {
			t.Fatalf("down must refuse committed versioned write, got %v", err)
		}
	case <-downCtx.Done():
		t.Fatalf("down did not finish: %v", downCtx.Err())
	}
}
