//go:build integration

package attendance

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestAttendanceRepository_SnapshotLateJoinRevocationEndAndRetry(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "teacher")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	startedStudent := attendanceUser(t, pool, "started")
	laterStudent := attendanceUser(t, pool, "later")
	for _, student := range []string{startedStudent} {
		addAttendanceMember(t, pool, circle, student, "student")
	}
	repo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(repo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, session.ID, teacher)

	if source := attendanceSource(t, pool, session.ID, startedStudent); source != string(RosterSourceStartSnapshot) {
		t.Fatalf("start roster source = %q", source)
	}
	addAttendanceMember(t, pool, circle, laterStudent, "student")
	if _, _, err := sessionRepo.JoinSessionWithConnection(ctx, session.ID, laterStudent, sessions.MediaGrants{}, testIssue); err != nil {
		t.Fatalf("authorized later student join: %v", err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, laterStudent); err != nil {
		t.Fatal(err)
	}
	if source := attendanceSource(t, pool, session.ID, laterStudent); source != string(RosterSourceLaterParticipant) {
		t.Fatalf("later roster source = %q", source)
	}
	firstPresenceBefore := attendanceFirstPresence(t, pool, session.ID, laterStudent)

	if _, err := sessionRepo.EndSession(ctx, session.ID, sessions.EndReasonDurationLimit); err != nil {
		t.Fatalf("automatic end: %v", err)
	}
	if err := repo.Finalize(ctx, session.ID); err != nil {
		t.Fatalf("retry finalization: %v", err)
	}
	var rows, finalized int
	if err := pool.QueryRow(ctx, `SELECT count(*), count(finalized_at) FROM session_attendance WHERE session_id=$1::uuid`, session.ID).Scan(&rows, &finalized); err != nil {
		t.Fatal(err)
	}
	if rows != 2 || finalized != 2 {
		t.Fatalf("attendance rows/finalized = %d/%d, want 2/2", rows, finalized)
	}
	var presenceCount int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM session_participant_presence WHERE session_id=$1::uuid AND first_joined_at IS NOT NULL`, session.ID).Scan(&presenceCount); err != nil {
		t.Fatal(err)
	}
	if presenceCount != 2 {
		t.Fatalf("raw presence count = %d, want 2", presenceCount)
	}
	if after := attendanceFirstPresence(t, pool, session.ID, laterStudent); !after.Equal(firstPresenceBefore) {
		t.Fatalf("finalization changed raw first presence from %s to %s", firstPresenceBefore, after)
	}

	manual, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, manual.ID, teacher)
	if _, err := sessionRepo.EndSession(ctx, manual.ID, sessions.EndReasonManual); err != nil {
		t.Fatalf("manual end: %v", err)
	}
	var manualRows int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM session_attendance WHERE session_id=$1::uuid AND finalized_at IS NOT NULL`, manual.ID).Scan(&manualRows); err != nil || manualRows != 1 {
		t.Fatalf("manual end finalized rows = %d, err=%v, want 1", manualRows, err)
	}
}

func TestAttendanceRecovery_EndedSessionsRotatePastBoundedPage(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "recovery-teacher")
	circle := attendanceCircle(t, pool, teacher)
	attendanceRepo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	createdIDs := make(map[string]struct{}, sessions.RecoveryCandidateLimit+5)
	for range sessions.RecoveryCandidateLimit + 5 {
		session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
		if err != nil {
			t.Fatal(err)
		}
		if _, err := pool.Exec(ctx, `UPDATE sessions SET status='ended', actual_start=NOW()-INTERVAL '1 hour', actual_end=NOW(), updated_at=NOW()-INTERVAL '1 day' WHERE id=$1::uuid`, session.ID); err != nil {
			t.Fatal(err)
		}
		createdIDs[session.ID] = struct{}{}
	}
	firstPage, err := sessionRepo.ListRecoveryCandidates(ctx, sessions.SessionStatusEnded, sessions.RecoveryCandidateLimit)
	if err != nil {
		t.Fatal(err)
	}
	for _, candidate := range firstPage {
		if err := attendanceRepo.Finalize(ctx, candidate.ID); err != nil {
			t.Fatalf("finalize ended session %s: %v", candidate.ID, err)
		}
	}
	secondPage, err := sessionRepo.ListRecoveryCandidates(ctx, sessions.SessionStatusEnded, sessions.RecoveryCandidateLimit)
	if err != nil {
		t.Fatal(err)
	}
	firstIDs := make(map[string]struct{}, len(firstPage))
	for _, candidate := range firstPage {
		firstIDs[candidate.ID] = struct{}{}
	}
	seenUnfinalized := make(map[string]struct{}, 5)
	for _, candidate := range secondPage {
		if _, finalized := firstIDs[candidate.ID]; !finalized {
			seenUnfinalized[candidate.ID] = struct{}{}
		}
	}
	if len(seenUnfinalized) != 5 {
		t.Fatalf("second recovery page includes %d not-yet-finalized sessions, want all 5 beyond the first page", len(seenUnfinalized))
	}
	for sessionID := range createdIDs {
		if _, finalized := firstIDs[sessionID]; finalized {
			continue
		}
		if _, reached := seenUnfinalized[sessionID]; !reached {
			t.Fatalf("session %s beyond the first page was not reached on the next recovery sweep", sessionID)
		}
	}
}

func TestAttendanceRepository_RevocationBeforeJoinCommitDeniesAndPreservesNoRoster(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "race-teacher")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	student := attendanceUser(t, pool, "race-student")
	repo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(repo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, session.ID, teacher)
	addAttendanceMember(t, pool, circle, student, "student")

	revocation, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := revocation.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, student); err != nil {
		t.Fatal(err)
	}
	joined := make(chan error, 1)
	go func() {
		_, _, err := sessionRepo.JoinSessionWithConnection(ctx, session.ID, student, sessions.MediaGrants{}, testIssue)
		joined <- err
	}()
	select {
	case err := <-joined:
		_ = revocation.Rollback(ctx)
		t.Fatalf("join passed an uncommitted membership revocation lock: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := revocation.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-joined; !errors.Is(err, ErrStudentMembershipRequired) {
		t.Fatalf("join after committed revocation = %v, want ErrStudentMembershipRequired", err)
	}
	var presence, roster int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM session_participant_presence WHERE session_id=$1::uuid AND user_id=$2::uuid`, session.ID, student).Scan(&presence); err != nil {
		t.Fatal(err)
	}
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM session_attendance WHERE session_id=$1::uuid AND user_id=$2::uuid`, session.ID, student).Scan(&roster); err != nil {
		t.Fatal(err)
	}
	if presence != 0 || roster != 0 {
		t.Fatalf("revoked join left presence/roster rows = %d/%d", presence, roster)
	}
}

func TestAttendanceRepository_StartWaitsForMembershipRevocationBeforeSnapshot(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "start-race-teacher")
	student := attendanceUser(t, pool, "start-race-student")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	addAttendanceMember(t, pool, circle, student, "student")
	attendanceRepo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(attendanceRepo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	revocation, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = revocation.Rollback(ctx) }()
	if _, err := revocation.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, student); err != nil {
		t.Fatal(err)
	}
	started := make(chan error, 1)
	go func() {
		_, _, err := sessionRepo.StartSessionWithConnection(ctx, session.ID, teacher, sessions.MediaRoomRef("start-race-"+session.ID), sessions.MediaGrants{}, func(context.Context, sessions.MediaRoomRef, sessions.MediaMode) error { return nil }, testIssue)
		started <- err
	}()
	select {
	case err := <-started:
		t.Fatalf("start passed an uncommitted membership revocation: %v", err)
	case <-time.After(100 * time.Millisecond):
	}
	if err := revocation.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-started; err != nil {
		t.Fatal(err)
	}
	var rosterCount int
	if err := pool.QueryRow(ctx, `SELECT count(*) FROM session_attendance WHERE session_id=$1::uuid AND user_id=$2::uuid`, session.ID, student).Scan(&rosterCount); err != nil {
		t.Fatal(err)
	}
	if rosterCount != 0 {
		t.Fatalf("revoked student retained %d start-roster rows", rosterCount)
	}
}

func TestAttendanceRepository_StartWaitsForEnrollmentBeforeSnapshot(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "enroll-race-teacher")
	student := attendanceUser(t, pool, "enroll-race-student")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	attendanceRepo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(attendanceRepo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	enrollment, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = enrollment.Rollback(ctx) }()
	if _, err := enrollment.Exec(ctx, `INSERT INTO circle_members(circle_id,user_id,role) VALUES ($1::uuid,$2::uuid,'student')`, circle, student); err != nil {
		t.Fatal(err)
	}
	started := make(chan error, 1)
	go func() {
		_, _, err := sessionRepo.StartSessionWithConnection(ctx, session.ID, teacher, sessions.MediaRoomRef("enroll-race-"+session.ID), sessions.MediaGrants{}, func(context.Context, sessions.MediaRoomRef, sessions.MediaMode) error { return nil }, testIssue)
		started <- err
	}()
	select {
	case err := <-started:
		t.Fatalf("start passed an uncommitted enrollment: %v", err)
	case <-time.After(100 * time.Millisecond):
	}
	if err := enrollment.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-started; err != nil {
		t.Fatal(err)
	}
	if source := attendanceSource(t, pool, session.ID, student); source != string(RosterSourceStartSnapshot) {
		t.Fatalf("enrolled student roster source = %q, want start snapshot", source)
	}
}

func TestAttendanceRepository_JoinAfterLockWaitUsesAdmissionTimeForLateStatus(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "late-race-teacher")
	student := attendanceUser(t, pool, "late-race-student")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	addAttendanceMember(t, pool, circle, student, "student")
	attendanceRepo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(attendanceRepo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, session.ID, teacher)
	if _, err := pool.Exec(ctx, `UPDATE sessions SET actual_start=clock_timestamp()-INTERVAL '9 minutes 58 seconds' WHERE id=$1::uuid`, session.ID); err != nil {
		t.Fatal(err)
	}
	blocker, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = blocker.Rollback(ctx) }()
	if _, err := blocker.Exec(ctx, `UPDATE sessions SET updated_at=updated_at WHERE id=$1::uuid`, session.ID); err != nil {
		t.Fatal(err)
	}
	joined := make(chan error, 1)
	go func() {
		_, _, err := sessionRepo.JoinSessionWithConnection(ctx, session.ID, student, sessions.MediaGrants{}, testIssue)
		joined <- err
	}()
	select {
	case err := <-joined:
		t.Fatalf("join passed the held session row: %v", err)
	case <-time.After(100 * time.Millisecond):
	}
	deadline := time.Now().Add(5 * time.Second)
	for {
		var pastCutoff bool
		if err := pool.QueryRow(ctx, `SELECT clock_timestamp() >= actual_start + INTERVAL '10 minutes' FROM sessions WHERE id=$1::uuid`, session.ID).Scan(&pastCutoff); err != nil {
			t.Fatal(err)
		}
		if pastCutoff {
			break
		}
		if time.Now().After(deadline) {
			t.Fatal("ten-minute cutoff was not reached")
		}
		time.Sleep(20 * time.Millisecond)
	}
	if err := blocker.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-joined; err != nil {
		t.Fatal(err)
	}
	if _, err := sessionRepo.EndSession(ctx, session.ID, sessions.EndReasonManual); err != nil {
		t.Fatal(err)
	}
	var status string
	if err := pool.QueryRow(ctx, `SELECT effective_status FROM session_attendance WHERE session_id=$1::uuid AND user_id=$2::uuid`, session.ID, student).Scan(&status); err != nil {
		t.Fatal(err)
	}
	if status != string(StatusLate) {
		t.Fatalf("join admitted after ten-minute cutoff classified %q, want late", status)
	}
}

func TestAttendanceRepository_ReadScopesAndArchivedHistory(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "scope-teacher")
	circle := attendanceCircle(t, pool, teacher)
	supervisor := attendanceUser(t, pool, "scope-supervisor")
	studentOne := attendanceUser(t, pool, "scope-student-one")
	studentTwo := attendanceUser(t, pool, "scope-student-two")
	outsider := attendanceUser(t, pool, "scope-outsider")
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	addAttendanceMember(t, pool, circle, supervisor, "supervisor")
	addAttendanceMember(t, pool, circle, studentOne, "student")
	addAttendanceMember(t, pool, circle, studentTwo, "student")
	repo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(repo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, session.ID, teacher)
	if _, _, err := sessionRepo.JoinSessionWithConnection(ctx, session.ID, studentOne, sessions.MediaGrants{}, testIssue); err != nil {
		t.Fatal(err)
	}
	if _, err := sessionRepo.EndSession(ctx, session.ID, sessions.EndReasonManual); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct {
		actor string
		count int
	}{{teacher, 2}, {supervisor, 2}, {studentOne, 1}, {studentTwo, 1}} {
		records, err := repo.List(ctx, session.ID, tc.actor)
		if err != nil || len(records) != tc.count {
			t.Fatalf("attendance for %s = %d, %v; want %d", tc.actor, len(records), err, tc.count)
		}
	}
	if _, err := repo.List(ctx, session.ID, outsider); !errors.Is(err, ErrAttendanceNotFound) {
		t.Fatalf("non-member attendance error = %v, want concealed not-found", err)
	}
	if _, err := pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, studentOne); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.List(ctx, session.ID, studentOne); !errors.Is(err, ErrAttendanceNotFound) {
		t.Fatalf("revoked member attendance error = %v, want concealed not-found", err)
	}
	if _, err := pool.Exec(ctx, `UPDATE circles SET is_archived=TRUE WHERE id=$1::uuid`, circle); err != nil {
		t.Fatal(err)
	}
	if records, err := repo.List(ctx, session.ID, teacher); err != nil || len(records) != 2 {
		t.Fatalf("archived history read = %d, %v; want 2 records", len(records), err)
	}
	_, err = NewCorrectionService(repo).Correct(ctx, CorrectionCommand{
		ActorID: teacher, SessionID: session.ID, UserID: studentTwo,
		IdempotencyKey: "archived-correction", Status: StatusExcused, Reason: "Excused",
	})
	if !errors.Is(err, ErrAttendanceArchived) {
		t.Fatalf("archived correction error = %v, want read-only denial", err)
	}
}

// TestCorrectAttendance_SharesTheCircleLock keeps corrections compatible with
// queue completion, which references the circle while it holds the session lock.
func TestCorrectAttendance_SharesTheCircleLock(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "lock-teacher")
	student := attendanceUser(t, pool, "lock-student")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	addAttendanceMember(t, pool, circle, student, "student")
	repo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(repo)
	session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
	if err != nil {
		t.Fatal(err)
	}
	startAttendanceSession(t, sessionRepo, session.ID, teacher)
	if _, err := sessionRepo.EndSession(ctx, session.ID, sessions.EndReasonManual); err != nil {
		t.Fatal(err)
	}
	tx, err := pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `SELECT 1 FROM circles WHERE id=$1::uuid FOR KEY SHARE`, circle); err != nil {
		t.Fatal(err)
	}

	// Only the correction is bounded: a correction that waited on the circle
	// lock would otherwise hang. Setup, which applies every migration, must stay
	// outside this budget, or a slow database fails the test before it starts.
	correctionCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	defer cancel()
	if _, err := NewCorrectionService(repo).Correct(correctionCtx, CorrectionCommand{
		ActorID: teacher, SessionID: session.ID, UserID: student,
		IdempotencyKey: "shared-circle-lock", Status: StatusExcused, Reason: "Excused",
	}); err != nil {
		t.Fatalf("correction beside a shared circle lock: %v", err)
	}
}

func newAttendancePool(t *testing.T) *pgxpool.Pool {
	t.Helper()
	return testsupport.NewProgressFixture(t).Pool
}

func attendanceUser(t *testing.T, pool *pgxpool.Pool, label string) string {
	t.Helper()
	var id string
	if err := pool.QueryRow(context.Background(), `INSERT INTO users (firebase_uid,email) VALUES ($1,$2) RETURNING id::text`, "attendance-"+label, label+"@example.com").Scan(&id); err != nil {
		t.Fatal(err)
	}
	return id
}

func attendanceCircle(t *testing.T, pool *pgxpool.Pool, teacher string) string {
	t.Helper()
	var id string
	if err := pool.QueryRow(context.Background(), `INSERT INTO circles (name,teacher_id,invite_code) VALUES ('Attendance',$1::uuid,'HLQ-ATT001') RETURNING id::text`, teacher).Scan(&id); err != nil {
		t.Fatal(err)
	}
	return id
}

func addAttendanceMember(t *testing.T, pool *pgxpool.Pool, circle, user, role string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `INSERT INTO circle_members(circle_id,user_id,role) VALUES ($1::uuid,$2::uuid,$3)`, circle, user, role); err != nil {
		t.Fatal(err)
	}
}

func startAttendanceSession(t *testing.T, repo *sessions.Repository, sessionID, teacher string) {
	t.Helper()
	if _, _, err := repo.StartSessionWithConnection(context.Background(), sessionID, teacher, sessions.MediaRoomRef("attendance-room-"+sessionID), sessions.MediaGrants{}, func(context.Context, sessions.MediaRoomRef, sessions.MediaMode) error { return nil }, testIssue); err != nil {
		t.Fatal(err)
	}
}

func testIssue(context.Context, sessions.MediaRoomRef, sessions.MediaGrants) (sessions.MediaConnection, error) {
	return sessions.MediaConnection{Endpoint: "wss://example.test", Credential: "test", ExpiresAt: time.Now().Add(time.Hour)}, nil
}

func attendanceSource(t *testing.T, pool *pgxpool.Pool, sessionID, userID string) string {
	t.Helper()
	var source string
	if err := pool.QueryRow(context.Background(), `SELECT roster_source FROM session_attendance WHERE session_id=$1::uuid AND user_id=$2::uuid`, sessionID, userID).Scan(&source); err != nil {
		t.Fatal(err)
	}
	return source
}

func attendanceFirstPresence(t *testing.T, pool *pgxpool.Pool, sessionID, userID string) time.Time {
	t.Helper()
	var first time.Time
	if err := pool.QueryRow(context.Background(), `SELECT first_joined_at FROM session_participant_presence WHERE session_id=$1::uuid AND user_id=$2::uuid`, sessionID, userID).Scan(&first); err != nil {
		t.Fatal(err)
	}
	return first
}

func TestClosedActorMembershipLookups(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	actor := attendanceUser(t, pool, "closed-actor")
	circle := attendanceCircle(t, pool, actor)
	addAttendanceMember(t, pool, circle, actor, "teacher")
	session, err := sessions.NewSessionRepository(pool).CreateAdHocSession(ctx, circle, actor)
	if err != nil {
		t.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `UPDATE sessions SET status='active', actual_start=NOW() WHERE id=$1::uuid`, session.ID); err != nil {
		t.Fatal(err)
	}
	if _, err = pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
		t.Fatal(err)
	}
	for _, tc := range []struct{ name, query, scope string }{
		{"student", lockStudentMembershipQuery, session.ID},
		{"correction", lockAttendanceCorrectionMemberQuery, circle},
		{"read", attendanceReadScopeQuery, session.ID},
	} {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			active, err := pool.Query(ctx, tc.query, tc.scope, actor)
			if err != nil {
				t.Fatal(err)
			}
			if !active.Next() {
				t.Fatalf("active actor denied: %v", active.Err())
			}
			active.Close()
			if _, err := pool.Exec(ctx, `UPDATE users SET deleted_at=NOW() WHERE id=$1::uuid`, actor); err != nil {
				t.Fatal(err)
			}
			rows, err := pool.Query(ctx, tc.query, tc.scope, actor)
			if err != nil {
				t.Fatal(err)
			}
			defer rows.Close()
			if rows.Next() {
				t.Fatal("closed actor retained membership authorization")
			}
			if err := rows.Err(); err != nil {
				t.Fatal(err)
			}
		})
	}
}

// roomCloser is a media gateway that only closes rooms.
type roomCloser struct {
	sessions.SessionMediaGateway
	closed []sessions.MediaRoomRef
}

func (g *roomCloser) CloseRoom(_ context.Context, ref sessions.MediaRoomRef) error {
	g.closed = append(g.closed, ref)
	return nil
}

// The sweep must leave final attendance as it is, finish what is not final with
// the result the ending gives, and close every old room once after a start.
func TestAttendanceRecovery_SweepWritesOnlyAttendanceThatIsNotFinal(t *testing.T) {
	ctx := context.Background()
	pool := newAttendancePool(t)
	teacher := attendanceUser(t, pool, "sweep-teacher")
	circle := attendanceCircle(t, pool, teacher)
	addAttendanceMember(t, pool, circle, teacher, "teacher")
	present := attendanceUser(t, pool, "sweep-present")
	absent := attendanceUser(t, pool, "sweep-absent")
	addAttendanceMember(t, pool, circle, present, "student")
	addAttendanceMember(t, pool, circle, absent, "student")
	repo := NewRepository(pool)
	sessionRepo := sessions.NewSessionRepository(pool)
	sessionRepo.SetAttendanceLifecycle(repo)
	endedSession := func() string {
		t.Helper()
		session, err := sessionRepo.CreateAdHocSession(ctx, circle, teacher)
		if err != nil {
			t.Fatal(err)
		}
		startAttendanceSession(t, sessionRepo, session.ID, teacher)
		if _, _, err := sessionRepo.JoinSessionWithConnection(ctx, session.ID, present, sessions.MediaGrants{}, testIssue); err != nil {
			t.Fatal(err)
		}
		if _, err := sessionRepo.EndSession(ctx, session.ID, sessions.EndReasonManual); err != nil {
			t.Fatal(err)
		}
		return session.ID
	}
	snapshot := func(sessionID, columns string) string {
		t.Helper()
		var rows string
		if err := pool.QueryRow(ctx, `SELECT string_agg(ROW(`+columns+`)::text, ';' ORDER BY user_id) FROM session_attendance WHERE session_id = $1::uuid`, sessionID).Scan(&rows); err != nil {
			t.Fatal(err)
		}
		return rows
	}
	const everything = `user_id, base_status, effective_status, first_presence_at, roster_source, finalized_at, updated_at`
	const result = `user_id, base_status, effective_status, first_presence_at, finalized_at`
	final, unfinished := endedSession(), endedSession()
	if _, err := NewCorrectionService(repo).Correct(ctx, CorrectionCommand{ActorID: teacher, SessionID: final, UserID: absent, IdempotencyKey: "sweep-correction", Status: StatusExcused, Reason: "Approved"}); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE sessions SET actual_start = actual_start - INTERVAL '30 days', actual_end = actual_end - INTERVAL '30 days'`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE session_attendance SET first_presence_at = first_presence_at - INTERVAL '30 days', finalized_at = finalized_at - INTERVAL '30 days'`); err != nil {
		t.Fatal(err)
	}
	if _, err := pool.Exec(ctx, `UPDATE session_participant_presence SET first_joined_at = first_joined_at - INTERVAL '30 days'`); err != nil {
		t.Fatal(err)
	}
	finalBefore, wantResult := snapshot(final, everything), snapshot(unfinished, result)
	if _, err := pool.Exec(ctx, `UPDATE session_attendance SET base_status = NULL, effective_status = NULL, finalized_at = NULL, first_presence_at = NULL WHERE session_id = $1::uuid`, unfinished); err != nil {
		t.Fatal(err)
	}

	gateway := &roomCloser{}
	reconciler, err := sessions.NewReconciler(sessionRepo, gateway, []byte("key"))
	if err != nil {
		t.Fatal(err)
	}
	reconciler.SetAttendanceFinalizer(repo)
	for range 3 {
		if err := reconciler.Sweep(ctx); err != nil {
			t.Fatal(err)
		}
	}
	if after := snapshot(final, everything); after != finalBefore {
		t.Fatalf("final attendance changed\nfrom %s\nto   %s", finalBefore, after)
	}
	if after := snapshot(unfinished, result); after != wantResult {
		t.Fatalf("repaired attendance\n got %s\nwant %s", after, wantResult)
	}
	if len(gateway.closed) != 2 {
		t.Fatalf("closed %v in three sweeps, want each of the two rooms once", gateway.closed)
	}
	// Attendance that loses its final state later is found without a restart.
	if _, err := pool.Exec(ctx, `UPDATE session_attendance SET base_status = NULL, effective_status = NULL, finalized_at = NULL WHERE session_id = $1::uuid`, unfinished); err != nil {
		t.Fatal(err)
	}
	if err := reconciler.Sweep(ctx); err != nil {
		t.Fatal(err)
	}
	if after := snapshot(unfinished, result); after != wantResult || len(gateway.closed) != 2 {
		t.Fatalf("second repair = %s, closed %v; want %s and no more closings", after, gateway.closed, wantResult)
	}
}
