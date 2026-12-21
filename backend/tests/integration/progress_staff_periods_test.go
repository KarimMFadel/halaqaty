//go:build integration

package integration

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

const (
	migration025Up   = "000025_progress_history.up.sql"
	migration025Down = "000025_progress_history.down.sql"
)

// staffPeriodFixture is a schema migrated up to, but not including, 000025, so
// each test controls the rows that exist when the backfill runs.
type staffPeriodFixture struct {
	pool   *pgxpool.Pool
	circle string
	owner  string
}

type staffPeriod struct {
	role      string
	source    string
	startedAt time.Time
	endedAt   *time.Time
}

func newStaffPeriodFixture(t *testing.T) *staffPeriodFixture {
	t.Helper()
	ctx := context.Background()
	requireDatabaseURL(t)
	schema := uniqueSchemaName(t) + "_staff"
	pool := openSchemaPool(t, ctx, schema)
	t.Cleanup(func() {
		dropSchema(t, pool, ctx, schema)
		pool.Close()
	})
	conn := acquireConn(t, pool, ctx)
	defer conn.Release()
	createSchema(t, conn, ctx, schema)
	for _, migration := range recitationQueueHeadMigrations {
		runMigrationFile(t, conn, ctx, migration)
	}
	for _, migration := range []string{migration018Up, migration019Up, migration020Up, migration021Up,
		"000022_circle_invitations.up.sql", occurrenceUp, migration024Up} {
		runMigrationFile(t, conn, ctx, migration)
	}
	owner := seedLiveSessionUser(t, conn, ctx, "owner")
	return &staffPeriodFixture{pool: pool, owner: owner, circle: seedLiveSessionCircle(t, conn, ctx, owner)}
}

func (f *staffPeriodFixture) migrate(t *testing.T, file string) {
	t.Helper()
	conn := acquireConn(t, f.pool, context.Background())
	defer conn.Release()
	runMigrationFile(t, conn, context.Background(), file)
}

func (f *staffPeriodFixture) user(t *testing.T, label string) string {
	t.Helper()
	conn := acquireConn(t, f.pool, context.Background())
	defer conn.Release()
	return seedLiveSessionUser(t, conn, context.Background(), label)
}

func (f *staffPeriodFixture) exec(t *testing.T, sql string, args ...any) {
	t.Helper()
	if _, err := f.pool.Exec(context.Background(), sql, args...); err != nil {
		t.Fatalf("exec %s: %v", sql, err)
	}
}

func (f *staffPeriodFixture) id(t *testing.T, sql string, args ...any) string {
	t.Helper()
	var id string
	if err := f.pool.QueryRow(context.Background(), sql, args...).Scan(&id); err != nil {
		t.Fatalf("query %s: %v", sql, err)
	}
	return id
}

func (f *staffPeriodFixture) join(t *testing.T, userID, role string) {
	t.Helper()
	f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, $3)`, f.circle, userID, role)
}

func (f *staffPeriodFixture) setRole(t *testing.T, userID, role string) {
	t.Helper()
	f.exec(t, `UPDATE circle_members SET role = $3 WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circle, userID, role)
}

func (f *staffPeriodFixture) leave(t *testing.T, userID string) {
	t.Helper()
	f.exec(t, `DELETE FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circle, userID)
}

func (f *staffPeriodFixture) periods(t *testing.T, userID string) []staffPeriod {
	t.Helper()
	rows, err := f.pool.Query(context.Background(), `
		SELECT COALESCE(role, ''), source, started_at, ended_at FROM circle_staff_periods
		WHERE circle_id = $1::uuid AND user_id = $2::uuid ORDER BY started_at, ended_at NULLS LAST`, f.circle, userID)
	if err != nil {
		t.Fatalf("list staff periods: %v", err)
	}
	periods, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (staffPeriod, error) {
		var period staffPeriod
		err := row.Scan(&period.role, &period.source, &period.startedAt, &period.endedAt)
		return period, err
	})
	if err != nil {
		t.Fatalf("read staff periods: %v", err)
	}
	return periods
}

// describePeriods renders "role:open" or "role:closed" in start order.
func describePeriods(periods []staffPeriod) []string {
	described := make([]string, 0, len(periods))
	for _, period := range periods {
		state := ":open"
		if period.endedAt != nil {
			state = ":closed"
		}
		described = append(described, period.role+state)
	}
	return described
}

func TestStaffPeriodTrigger_RecordsMembershipChanges(t *testing.T) {
	f := newStaffPeriodFixture(t)
	f.migrate(t, migration025Up)

	cases := []struct {
		name   string
		change func(t *testing.T, userID string)
		want   []string
	}{
		{"teacher joins", func(t *testing.T, id string) { f.join(t, id, "teacher") }, []string{"teacher:open"}},
		{"student joins", func(t *testing.T, id string) { f.join(t, id, "student") }, []string{}},
		{"supervisor removed", func(t *testing.T, id string) {
			f.join(t, id, "supervisor")
			f.leave(t, id)
		}, []string{"supervisor:closed"}},
		{"teacher becomes supervisor", func(t *testing.T, id string) {
			f.join(t, id, "teacher")
			f.setRole(t, id, "supervisor")
		}, []string{"teacher:closed", "supervisor:open"}},
		{"supervisor becomes student", func(t *testing.T, id string) {
			f.join(t, id, "supervisor")
			f.setRole(t, id, "student")
		}, []string{"supervisor:closed"}},
		{"student becomes supervisor", func(t *testing.T, id string) {
			f.join(t, id, "student")
			f.setRole(t, id, "supervisor")
		}, []string{"supervisor:open"}},
		{"same role written again", func(t *testing.T, id string) {
			f.join(t, id, "teacher")
			f.setRole(t, id, "teacher")
		}, []string{"teacher:open"}},
		{"teacher leaves and rejoins", func(t *testing.T, id string) {
			f.join(t, id, "teacher")
			f.leave(t, id)
			f.join(t, id, "teacher")
		}, []string{"teacher:closed", "teacher:open"}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			userID := f.user(t, strings.ReplaceAll(tc.name, " ", "-"))
			tc.change(t, userID)
			periods := f.periods(t, userID)
			if got := describePeriods(periods); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("periods = %v, want %v", got, tc.want)
			}
			for _, period := range periods {
				if period.source != "membership" {
					t.Fatalf("period source = %q, want membership", period.source)
				}
			}
		})
	}

	t.Run("role change closes and opens at one instant", func(t *testing.T) {
		userID := f.user(t, "instant")
		f.join(t, userID, "teacher")
		f.setRole(t, userID, "supervisor")
		periods := f.periods(t, userID)
		if !periods[0].endedAt.Equal(periods[1].startedAt) {
			t.Fatalf("gap between roles: ended %v, started %v", periods[0].endedAt, periods[1].startedAt)
		}
	})
}

// A removal whose transaction began first, then waited for a role change, must
// still end the new period after it started.
func TestStaffPeriodTrigger_RemovalAfterLockWaitEndsPeriodAfterItsStart(t *testing.T) {
	f := newStaffPeriodFixture(t)
	f.migrate(t, migration025Up)
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	userID := f.user(t, "lock-wait")
	f.join(t, userID, "supervisor")

	removal, err := f.pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin removal: %v", err)
	}
	defer func() { _ = removal.Rollback(context.Background()) }()
	var removalPID int
	if err := removal.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&removalPID); err != nil {
		t.Fatalf("read removal backend: %v", err)
	}

	roleChange, err := f.pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin role change: %v", err)
	}
	defer func() { _ = roleChange.Rollback(context.Background()) }()
	if _, err := roleChange.Exec(ctx, `UPDATE circle_members SET role = 'teacher' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circle, userID); err != nil {
		t.Fatalf("change role: %v", err)
	}

	removed := make(chan error, 1)
	go func() {
		_, err := removal.Exec(ctx, `DELETE FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, f.circle, userID)
		removed <- err
	}()
	waitForLock(t, ctx, f.pool, removalPID)
	if err := roleChange.Commit(ctx); err != nil {
		t.Fatalf("commit role change: %v", err)
	}
	if err := <-removed; err != nil {
		t.Fatalf("remove member after wait: %v", err)
	}
	if err := removal.Commit(ctx); err != nil {
		t.Fatalf("commit removal: %v", err)
	}

	periods := f.periods(t, userID)
	if got, want := describePeriods(periods), []string{"supervisor:closed", "teacher:closed"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("periods = %v, want %v", got, want)
	}
	if !periods[1].endedAt.After(periods[1].startedAt) {
		t.Fatalf("teacher period ended %v, not after its start %v", periods[1].endedAt, periods[1].startedAt)
	}
}

func waitForLock(t *testing.T, ctx context.Context, pool *pgxpool.Pool, pid int) {
	t.Helper()
	for {
		var waiting bool
		if err := pool.QueryRow(ctx, `SELECT COALESCE(wait_event_type = 'Lock', FALSE) FROM pg_stat_activity WHERE pid = $1`, pid).Scan(&waiting); err != nil {
			t.Fatalf("watch backend %d: %v", pid, err)
		}
		if waiting {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
}

func TestProgressHistoryMigration_BackfillsCurrentStaffAndProvableDepartures(t *testing.T) {
	f := newStaffPeriodFixture(t)
	day := func(n int) time.Time { return time.Date(2026, 3, n, 10, 0, 0, 0, time.UTC) }
	student := f.user(t, "student")
	f.join(t, student, "student")
	current := f.user(t, "current")
	f.exec(t, `INSERT INTO circle_members (circle_id, user_id, role, joined_at) VALUES ($1::uuid, $2::uuid, 'supervisor', $3)`, f.circle, current, day(1))

	creator, completer, skipper, approver, corrector, silent :=
		f.user(t, "creator"), f.user(t, "completer"), f.user(t, "skipper"), f.user(t, "approver"), f.user(t, "corrector"), f.user(t, "silent")
	session := func(createdBy string, at time.Time) string {
		return f.id(t, `INSERT INTO sessions (circle_id, created_by, created_at) VALUES ($1::uuid, $2::uuid, $3) RETURNING id::text`, f.circle, createdBy, at)
	}
	session(creator, day(2))
	live := session(creator, day(5))
	session(current, day(28))

	turn := func(number int, status, resolvedBy string, completedAt *time.Time, updatedAt time.Time) {
		round := f.id(t, `INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by)
			VALUES ($1::uuid, $2, 'revision', 1, 1, 7, FALSE, 'finalized', $3::uuid) RETURNING id::text`, live, number, f.owner)
		f.exec(t, `INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, completed_at, resolved_by, updated_at)
			VALUES ($1::uuid, $2::uuid, 1, $3, $4, $5::uuid, $6)`, round, student, status, completedAt, resolvedBy, updatedAt)
	}
	completedAt := day(6)
	// Someone else corrected this grade later; that must not extend access.
	turn(1, "completed", completer, &completedAt, day(20))
	turn(2, "skipped", skipper, nil, day(7))
	turn(3, "opted_out", approver, nil, day(8))
	// An automatic opt-out is resolved by the student and proves nothing.
	turn(4, "opted_out", student, nil, day(9))
	f.exec(t, `INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		VALUES ($1::uuid, $2::uuid, 'start_snapshot', 'absent', 'late', $3)`, live, student, day(5))
	f.exec(t, `INSERT INTO attendance_corrections (session_id, user_id, actor_id, at, reason, previous_status, new_status)
		VALUES ($1::uuid, $2::uuid, $3::uuid, $4, 'arrived', 'absent', 'late')`, live, student, corrector, day(10))

	f.migrate(t, migration025Up)

	closedAt := func(at time.Time) *time.Time { return &at }
	cases := []struct {
		name, userID string
		want         []staffPeriod
	}{
		{"current staff open from joining", current, []staffPeriod{{"supervisor", "membership", day(1), nil}}},
		{"session creator until the last one", creator, []staffPeriod{{"", "activity", day(2), closedAt(day(5))}}},
		{"completed turn uses completion time", completer, []staffPeriod{{"", "activity", day(6), closedAt(day(6))}}},
		{"skipped turn", skipper, []staffPeriod{{"", "activity", day(7), closedAt(day(7))}}},
		{"approved opt-out", approver, []staffPeriod{{"", "activity", day(8), closedAt(day(8))}}},
		{"attendance correction", corrector, []staffPeriod{{"", "activity", day(10), closedAt(day(10))}}},
		{"no recorded activity", silent, []staffPeriod{}},
		{"student with an automatic opt-out", student, []staffPeriod{}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := f.periods(t, tc.userID)
			if len(got) != len(tc.want) {
				t.Fatalf("periods = %+v, want %+v", got, tc.want)
			}
			for i, want := range tc.want {
				sameEnd := (got[i].endedAt == nil) == (want.endedAt == nil) && (want.endedAt == nil || got[i].endedAt.Equal(*want.endedAt))
				if got[i].role != want.role || got[i].source != want.source || !got[i].startedAt.Equal(want.startedAt) || !sameEnd {
					t.Fatalf("period = %+v, want %+v", got[i], want)
				}
			}
		})
	}
}

func TestProgressHistoryMigration_ConstraintsRejectInvalidHistory(t *testing.T) {
	f := newStaffPeriodFixture(t)
	f.migrate(t, migration025Up)
	teacher := f.user(t, "constraint-teacher")
	f.join(t, teacher, "teacher")
	entry := f.completedEntry(t, teacher)
	insertPeriod := `INSERT INTO circle_staff_periods (circle_id, user_id, role, started_at, ended_at, source) VALUES ($1::uuid, $2::uuid, $3, NOW(), $4, $5)`
	past := time.Now().Add(-time.Hour)
	later := time.Now().Add(time.Hour)
	assess := `INSERT INTO surah_assessments (student_id, circle_id, surah_id, outcome, assessed_by, idempotency_key) VALUES ($1::uuid, $2::uuid, 1, $3, $4::uuid, $5)`
	f.exec(t, assess, f.owner, f.circle, "memorized", teacher, "key-1")

	conn := acquireConn(t, f.pool, context.Background())
	defer conn.Release()
	expectViolations(t, conn, context.Background(), []sqlViolationCase{
		{"second open period", insertPeriod, "23505", []any{f.circle, teacher, "supervisor", nil, "membership"}},
		{"period ending before it starts", insertPeriod, "23514", []any{f.circle, f.owner, "teacher", past, "membership"}},
		{"open activity period", insertPeriod, "23514", []any{f.circle, f.owner, nil, nil, "activity"}},
		{"activity period with a role", insertPeriod, "23514", []any{f.circle, f.owner, "teacher", later, "activity"}},
		{"membership period without a role", insertPeriod, "23514", []any{f.circle, f.owner, nil, nil, "membership"}},
		{"grade change without a difference", `INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, changed_by) VALUES ($1::uuid, 'good', 'good', $2::uuid)`, "23514", []any{entry, teacher}},
		{"unknown grade", `INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, changed_by) VALUES ($1::uuid, 'good', 'perfect', $2::uuid)`, "23514", []any{entry, teacher}},
		{"unknown assessment outcome", assess, "23514", []any{f.owner, f.circle, "mastered", teacher, "key-2"}},
		{"reused assessment key", assess, "23505", []any{f.owner, f.circle, "deferred", teacher, "key-1"}},
	})
}

// completedEntry seeds one completed turn and returns its queue entry.
func (f *staffPeriodFixture) completedEntry(t *testing.T, teacherID string) string {
	t.Helper()
	session := f.id(t, `INSERT INTO sessions (circle_id, created_by) VALUES ($1::uuid, $2::uuid) RETURNING id::text`, f.circle, teacherID)
	round := f.id(t, `INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by)
		VALUES ($1::uuid, 1, 'revision', 1, 1, 7, TRUE, 'finalized', $2::uuid) RETURNING id::text`, session, teacherID)
	return f.id(t, `INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, completed_at, resolved_by)
		VALUES ($1::uuid, $2::uuid, 1, 'completed', 'good', NOW(), $3::uuid) RETURNING id::text`, round, f.owner, teacherID)
}

func TestProgressHistoryMigration_DownRefusesToDiscardHistory(t *testing.T) {
	cases := []struct {
		name string
		seed func(t *testing.T, f *staffPeriodFixture)
	}{
		{"closed membership period", func(t *testing.T, f *staffPeriodFixture) {
			userID := f.user(t, "left")
			f.join(t, userID, "teacher")
			f.leave(t, userID)
		}},
		{"grade change", func(t *testing.T, f *staffPeriodFixture) {
			f.exec(t, `INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, changed_by)
				VALUES ($1::uuid, 'good', 'excellent', $2::uuid)`, f.completedEntry(t, f.owner), f.owner)
		}},
		{"assessment", func(t *testing.T, f *staffPeriodFixture) {
			f.exec(t, `INSERT INTO surah_assessments (student_id, circle_id, surah_id, outcome, assessed_by, idempotency_key)
				VALUES ($1::uuid, $2::uuid, 1, 'memorized', $1::uuid, 'key')`, f.owner, f.circle)
		}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			f := newStaffPeriodFixture(t)
			f.migrate(t, migration025Up)
			tc.seed(t, f)
			down, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration025Down))
			if err != nil {
				t.Fatalf("read down migration: %v", err)
			}
			if _, err := f.pool.Exec(context.Background(), string(down)); !isPgErrorCode(t, err, "P0001") {
				t.Fatalf("down migration error = %v, want refusal", err)
			}
			if got := f.id(t, `SELECT to_regclass('circle_staff_periods')::text`); got != "circle_staff_periods" {
				t.Fatalf("refused down migration left %q", got)
			}
		})
	}
}

func TestProgressHistoryMigration_UpDownUpWithCurrentAndInferredStaff(t *testing.T) {
	f := newStaffPeriodFixture(t)
	teacher, departed := f.user(t, "teacher"), f.user(t, "departed")
	f.join(t, teacher, "teacher")
	f.exec(t, `INSERT INTO sessions (circle_id, created_by) VALUES ($1::uuid, $2::uuid)`, f.circle, departed)

	f.migrate(t, migration025Up)
	f.migrate(t, migration025Down)
	// Membership writes must work again without the trigger's table.
	f.setRole(t, teacher, "supervisor")
	f.migrate(t, migration025Up)

	if got, want := describePeriods(f.periods(t, teacher)), []string{"supervisor:open"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("current staff = %v, want %v", got, want)
	}
	if got, want := describePeriods(f.periods(t, departed)), []string{":closed"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("departed staff = %v, want %v", got, want)
	}
}
