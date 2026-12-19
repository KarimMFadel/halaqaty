//go:build integration

package integration

import (
	"context"
	"errors"
	"fmt"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/jackc/pgx/v5/pgconn"
)

const lockWaitTimeout = 10 * time.Second

func (e *sessionIntegEnv) archiveService(audit rbac.AuditLogger) *rbac.Service {
	return rbac.NewService(rbac.NewRepository(e.pool), audit)
}

func (e *sessionIntegEnv) scheduledSession(t *testing.T) string {
	t.Helper()
	created, err := e.svc.CreateAdHocSession(context.Background(), e.userIDs["teacher"], e.circleID)
	if err != nil {
		t.Fatalf("create session: %v", err)
	}
	return created.ID
}

func (e *sessionIntegEnv) archivedAndActive(t *testing.T) (archived bool, activeSessions int) {
	t.Helper()
	if err := e.pool.QueryRow(context.Background(), `
		SELECT c.is_archived, (SELECT COUNT(*) FROM sessions s WHERE s.circle_id = c.id AND s.status = 'active')
		FROM circles c WHERE c.id = $1::uuid`, e.circleID).Scan(&archived, &activeSessions); err != nil {
		t.Fatalf("read circle state: %v", err)
	}
	return archived, activeSessions
}

// waitForBlockedQueries returns once want backends of this schema wait on a lock.
func (e *sessionIntegEnv) waitForBlockedQueries(t *testing.T, want int) {
	t.Helper()
	deadline := time.Now().Add(lockWaitTimeout)
	for time.Now().Before(deadline) {
		var blocked int
		if err := e.pool.QueryRow(context.Background(), `
			SELECT COUNT(DISTINCT l.pid) FROM pg_locks l JOIN pg_stat_activity a ON a.pid = l.pid
			WHERE NOT l.granted AND a.datname = current_database()
			  AND EXISTS (
				SELECT 1 FROM pg_locks held JOIN pg_class c ON c.oid = held.relation
				WHERE held.pid = l.pid AND c.relnamespace = $1::regnamespace
			  )`, e.schema).Scan(&blocked); err != nil {
			t.Fatalf("inspect locks: %v", err)
		}
		if blocked >= want {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Fatalf("fewer than %d queries blocked on a lock", want)
}

func TestCircleArchive_RefusedOnlyWhileASessionIsActive(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx := context.Background()
	audit := &recordedCircleAudit{}
	service := env.archiveService(audit)
	teacher := env.userIDs["teacher"]
	// A session that never started must not block archiving.
	env.scheduledSession(t)
	sessionID := env.scheduledSession(t)
	if _, _, err := env.svc.StartSession(ctx, teacher, sessionID); err != nil {
		t.Fatalf("start session: %v", err)
	}

	if err := service.ArchiveCircle(ctx, teacher, env.circleID); !errors.Is(err, rbac.ErrCircleSessionActive) {
		t.Fatalf("archive during a session: got %v, want ErrCircleSessionActive", err)
	}
	if archived, _ := env.archivedAndActive(t); archived {
		t.Fatal("refused archive must leave the circle open")
	}
	if got := audit.count(logging.ActionCircleArchive); got != 0 {
		t.Fatalf("refused archive audit events: got %d, want 0", got)
	}

	if _, err := env.svc.EndSession(ctx, teacher, sessionID, sessions.EndReasonManual); err != nil {
		t.Fatalf("end session: %v", err)
	}
	if err := service.ArchiveCircle(ctx, teacher, env.circleID); err != nil {
		t.Fatalf("archive after the session ended: %v", err)
	}
	if archived, _ := env.archivedAndActive(t); !archived {
		t.Fatal("circle must be archived after the session ended")
	}
}

func TestCircleArchive_ActiveSessionInAnotherCircleDoesNotBlock(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx := context.Background()
	if _, err := env.pool.Exec(ctx, `
		INSERT INTO sessions (circle_id, created_by, status, actual_start, media_room_ref)
		SELECT id, teacher_id, 'active', NOW(), 'other-room' FROM circles WHERE id <> $1::uuid`, env.circleID); err != nil {
		t.Fatalf("seed other circle session: %v", err)
	}
	if err := env.archiveService(nil).ArchiveCircle(ctx, env.userIDs["teacher"], env.circleID); err != nil {
		t.Fatalf("archive: %v", err)
	}
}

func TestCircleArchive_WaitsForAnUncommittedSessionStart(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx, cancel := context.WithTimeout(context.Background(), 2*lockWaitTimeout)
	defer cancel()
	teacher := env.userIDs["teacher"]
	sessionID := env.scheduledSession(t)
	env.gw.ensureStart = make(chan struct{}, 1)
	env.gw.ensureWait = make(chan struct{})

	startDone := make(chan error, 1)
	go func() {
		_, _, err := env.svc.StartSession(ctx, teacher, sessionID)
		startDone <- err
	}()
	<-env.gw.ensureStart
	archiveDone := make(chan error, 1)
	go func() { archiveDone <- env.archiveService(nil).ArchiveCircle(ctx, teacher, env.circleID) }()
	select {
	case err := <-archiveDone:
		t.Errorf("archive finished during an uncommitted start: %v", err)
		archiveDone <- err
	case <-time.After(200 * time.Millisecond):
	}
	close(env.gw.ensureWait)

	if err := <-startDone; err != nil {
		t.Fatalf("start: %v", err)
	}
	if err := <-archiveDone; !errors.Is(err, rbac.ErrCircleSessionActive) {
		t.Fatalf("archive after the start committed: got %v, want ErrCircleSessionActive", err)
	}
}

func TestSessionStart_RefusedWhenArchiveCommitsFirst(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx, cancel := context.WithTimeout(context.Background(), 2*lockWaitTimeout)
	defer cancel()
	sessionID := env.scheduledSession(t)
	tx, err := env.pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin archive: %v", err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, env.circleID); err != nil {
		t.Fatalf("archive: %v", err)
	}

	// The uncommitted archive is invisible to the service's first check.
	startDone := make(chan error, 1)
	go func() {
		_, _, err := env.svc.StartSession(ctx, env.userIDs["teacher"], sessionID)
		startDone <- err
	}()
	env.waitForBlockedQueries(t, 1)
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("commit archive: %v", err)
	}

	if err := <-startDone; !errors.Is(err, sessions.ErrCircleArchived) {
		t.Fatalf("start after the archive committed: got %v, want ErrCircleArchived", err)
	}
	if _, active := env.archivedAndActive(t); active != 0 {
		t.Fatalf("active sessions in the archived circle: got %d, want 0", active)
	}
	if got := env.gw.issuedCount(); got != 0 {
		t.Fatalf("media connections issued: got %d, want 0", got)
	}
}

// TestCircleArchive_RaceWithSessionStartAndQueueChange runs the three
// transactions that lock the circle and the session together, with the
// production attendance hook. One of archive and start must lose with its
// domain error; a deadlock would surface as any other error.
func TestCircleArchive_RaceWithSessionStartAndQueueChange(t *testing.T) {
	env := setupSessionIntegEnv(t)
	env.repo.SetAttendanceLifecycle(attendance.NewRepository(env.pool))
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	teacher := env.userIDs["teacher"]
	service := env.archiveService(nil)
	rounds := queue.NewRoundService(queue.NewQueueRepository(env.pool))

	for i := range 25 {
		if _, err := env.pool.Exec(ctx, `UPDATE circles SET is_archived = FALSE WHERE id = $1::uuid`, env.circleID); err != nil {
			t.Fatalf("reopen circle: %v", err)
		}
		sessionID := env.scheduledSession(t)
		var archiveErr, startErr, prepareErr error
		runTogether(
			func() { archiveErr = service.ArchiveCircle(ctx, teacher, env.circleID) },
			func() { _, _, startErr = env.svc.StartSession(ctx, teacher, sessionID) },
			func() {
				_, prepareErr = rounds.Prepare(ctx, queue.PrepareRoundInput{SessionID: sessionID, Type: queue.RoundTypeRevision,
					SurahID: 1, FromAyah: 1, ToAyah: 7, SurahAyahCount: 7, CreatedBy: teacher})
			},
		)

		archived, active := env.archivedAndActive(t)
		if archived == (active > 0) {
			t.Fatalf("round %d: archived=%t with %d active sessions (archive: %v, start: %v)", i, archived, active, archiveErr, startErr)
		}
		if archived && (archiveErr != nil || !errors.Is(startErr, sessions.ErrCircleArchived)) {
			t.Fatalf("round %d: archive won but archive=%v start=%v", i, archiveErr, startErr)
		}
		if !archived && (startErr != nil || !errors.Is(archiveErr, rbac.ErrCircleSessionActive)) {
			t.Fatalf("round %d: start won but archive=%v start=%v", i, archiveErr, startErr)
		}
		var queueErr *queue.QueueError
		if prepareErr != nil && !errors.As(prepareErr, &queueErr) {
			t.Fatalf("round %d: prepare: %v", i, prepareErr)
		}
		if active > 0 {
			if _, err := env.svc.EndSession(ctx, teacher, sessionID, sessions.EndReasonManual); err != nil {
				t.Fatalf("round %d: end session: %v", i, err)
			}
		}
	}
}

// TestQueueChange_DoesNotDeadlockWithMembershipChanges covers the paths that
// lock a user before the circle, while queue changes reference users.
func TestQueueChange_DoesNotDeadlockWithMembershipChanges(t *testing.T) {
	for _, withJoin := range []bool{false, true} {
		t.Run(fmt.Sprintf("join=%t", withJoin), func(t *testing.T) {
			env := setupSessionIntegEnv(t)
			ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
			defer cancel()
			teacher, student := env.userIDs["teacher"], env.userIDs["student"]
			members := env.archiveService(nil)
			rounds := queue.NewRoundService(queue.NewQueueRepository(env.pool))
			sessionID := env.scheduledSession(t)
			join := func() error { return nil }
			if withJoin {
				if _, _, err := env.svc.StartSession(ctx, teacher, sessionID); err != nil {
					t.Fatalf("start session: %v", err)
				}
				join = func() error {
					_, _, err := env.svc.JoinSession(ctx, student, sessionID)
					return err
				}
			}
			for i := range 40 {
				role := []string{rbac.RoleSupervisor, rbac.RoleStudent}[i%2]
				var roleErr, prepareErr, joinErr error
				runTogether(
					func() { _, roleErr = members.AssignRole(ctx, teacher, env.circleID, student, role) },
					func() {
						time.Sleep(time.Duration(i%10) * 300 * time.Microsecond)
						_, prepareErr = rounds.Prepare(ctx, queue.PrepareRoundInput{SessionID: sessionID, Type: queue.RoundTypeRevision,
							SurahID: 1, FromAyah: 1, ToAyah: 7, SurahAyahCount: 7, CreatedBy: teacher})
					},
					func() { joinErr = join() },
				)
				for _, err := range []error{roleErr, prepareErr, joinErr} {
					var pgErr *pgconn.PgError
					if errors.As(err, &pgErr) {
						t.Fatalf("round %d: %v", i, err)
					}
				}
			}
		})
	}
}

func runTogether(actions ...func()) {
	ready := make(chan struct{})
	done := make(chan struct{}, len(actions))
	for _, action := range actions {
		go func() {
			<-ready
			action()
			done <- struct{}{}
		}()
	}
	close(ready)
	for range actions {
		<-done
	}
}

// TestGradeCorrection_RefusedWhenArchiveCommitsFirst covers an ended session,
// where nothing but the archive lock orders a correction against archiving.
func TestGradeCorrection_RefusedWhenArchiveCommitsFirst(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx, cancel := context.WithTimeout(context.Background(), 2*lockWaitTimeout)
	defer cancel()
	entryID := env.completedEntryInEndedSession(t)
	turns := queue.NewTurnService(queue.NewQueueRepository(env.pool))
	// Holding the circle row stops the archive after it took the archive lock.
	tx, err := env.pool.Begin(ctx)
	if err != nil {
		t.Fatalf("begin circle hold: %v", err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `SELECT 1 FROM circles WHERE id = $1::uuid FOR UPDATE`, env.circleID); err != nil {
		t.Fatalf("hold circle: %v", err)
	}
	archiveDone := make(chan error, 1)
	go func() {
		archiveDone <- env.archiveService(nil).ArchiveCircle(ctx, env.userIDs["teacher"], env.circleID)
	}()
	env.waitForBlockedQueries(t, 1)

	correctionDone := make(chan error, 1)
	go func() {
		grade := queue.GradeExcellent
		_, err := turns.Correct(ctx, entryID, 1, env.userIDs["teacher"], &grade, nil)
		correctionDone <- err
	}()
	env.waitForBlockedQueries(t, 2)
	if err := tx.Commit(ctx); err != nil {
		t.Fatalf("release circle: %v", err)
	}
	if err := <-archiveDone; err != nil {
		t.Fatalf("archive: %v", err)
	}

	var queueErr *queue.QueueError
	if err := <-correctionDone; !errors.As(err, &queueErr) || queueErr.Code != queue.QueueErrorCodeCircleArchived {
		t.Fatalf("correction after the archive committed: got %v, want circle archived", err)
	}
	var grade string
	if err := env.pool.QueryRow(ctx, `SELECT grade FROM recitation_queue_entries WHERE id = $1::uuid`, entryID).Scan(&grade); err != nil {
		t.Fatalf("read grade: %v", err)
	}
	if grade != string(queue.GradeGood) {
		t.Fatalf("grade after refused correction: got %q, want %q", grade, queue.GradeGood)
	}
}

func (e *sessionIntegEnv) completedEntryInEndedSession(t *testing.T) string {
	t.Helper()
	var entryID string
	if err := e.pool.QueryRow(context.Background(), fmt.Sprintf(`
		WITH s AS (
			INSERT INTO sessions (circle_id, created_by, status, actual_start, actual_end, end_reason, media_room_ref)
			VALUES ('%[1]s', '%[2]s', 'ended', NOW() - INTERVAL '1 hour', NOW(), 'manual', 'ended-room') RETURNING id
		), q AS (
			INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah,
				grading_required, lifecycle, created_by, activated_at, finalized_at)
			SELECT id, 1, 'revision', 1, 1, 7, TRUE, 'finalized', '%[2]s', NOW(), NOW() FROM s RETURNING id
		)
		INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, started_at, completed_at, resolved_by)
		SELECT id, '%[3]s', 1, 'completed', 'good', NOW(), NOW(), '%[2]s' FROM q RETURNING id::text`,
		e.circleID, e.userIDs["teacher"], e.userIDs["student"])).Scan(&entryID); err != nil {
		t.Fatalf("seed completed entry: %v", err)
	}
	return entryID
}
