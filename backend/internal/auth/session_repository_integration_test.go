//go:build integration

package auth

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

func testManagerNoticeProjector(ctx context.Context, tx pgx.Tx, recipientID, circleID uuid.UUID, now time.Time) error {
	_, err := tx.Exec(ctx, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, created_at, push_expires_at, preference_override, delivery_state) VALUES ($1, 'circle_archived', $2, 'circle', $3, 'Circle archived', 'A circle you joined has been archived.', $4, $5, TRUE, 'pending_no_device')`, recipientID, "manager_deletion_circle_archived:"+circleID.String(), circleID, now, now.Add(30*24*time.Hour))
	return err
}

var authRepoMigrations = []string{
	"000010_auth_roles_profile.up.sql",
	"000011_auth_roles_profile_alignment.up.sql",
	"000012_auth_profiles_display_name.up.sql",
	"000013_create_circles.up.sql",
	"000014_circle_members_circle_fk.up.sql",
	"000015_circle_management.up.sql",
	"000016_live_sessions.up.sql",
	"000017_recitation_queue_system.up.sql",
	"000018_real_time_chat.up.sql",
	"000019_account_deletion_tombstone.up.sql",
	"000020_schedule_calendar_attendance.up.sql",
	"000021_notification_system.up.sql",
	"000022_circle_invitations.up.sql",
	"000023_queue_prompt_occurrences.up.sql",
	"000024_remove_managers_only_grade_visibility.up.sql",
	"000025_progress_history.up.sql",
	"000026_attendance_excuses.up.sql",
	"000030_account_closure_states.up.sql",
}

func TestSessionRepository_CloseManagerAccountRequiresHandoffAndAtomicNotices(t *testing.T) {
	repo := newSessionRepo(t)
	repo.SetManagerNoticeProjector(testManagerNoticeProjector)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "manager-closure")
	supervisor := seedAuthUser(t, repo, "manager-supervisor")
	member := seedAuthUser(t, repo, "manager-member")
	if err := repo.UpsertDeviceToken(ctx, manager, "manager-closure-token", "android", nil); err != nil {
		t.Fatal(err)
	}
	var circleID string
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Closure Circle', $1::uuid, 'CLOSE-1') RETURNING id::text`, manager).Scan(&circleID); err != nil {
		t.Fatal(err)
	}
	for _, row := range []struct{ user, role string }{{manager, "teacher"}, {supervisor, "supervisor"}, {member, "student"}} {
		if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, $3)`, circleID, row.user, row.role); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, nil); !errors.Is(err, ErrSupervisorHandoffRequired) {
		t.Fatalf("missing handoff = %v", err)
	}
	var archived, deleted bool
	if err := repo.pool.QueryRow(ctx, `SELECT c.is_archived, u.deleted_at IS NOT NULL FROM circles c JOIN users u ON u.id = c.teacher_id WHERE c.id = $1::uuid`, circleID).Scan(&archived, &deleted); err != nil {
		t.Fatal(err)
	}
	if archived || deleted {
		t.Fatal("missing handoff mutated circle or account")
	}
	handoff := SupervisorHandoff{CircleID: uuid.MustParse(circleID), SupervisorUserID: uuid.MustParse(supervisor)}
	for name, selections := range map[string][]SupervisorHandoff{
		"duplicate circle":  {handoff, handoff},
		"unrelated circle":  {{CircleID: uuid.New(), SupervisorUserID: handoff.SupervisorUserID}},
		"ineligible member": {{CircleID: handoff.CircleID, SupervisorUserID: uuid.MustParse(member)}},
	} {
		t.Run(name, func(t *testing.T) {
			if _, err := repo.CloseManagerAccount(ctx, manager, selections); !errors.Is(err, ErrSupervisorHandoffRequired) {
				t.Fatalf("invalid handoff = %v", err)
			}
			if err := repo.pool.QueryRow(ctx, `SELECT c.is_archived, u.deleted_at IS NOT NULL FROM circles c JOIN users u ON u.id = c.teacher_id WHERE c.id = $1::uuid`, circleID).Scan(&archived, &deleted); err != nil {
				t.Fatal(err)
			}
			if archived || deleted {
				t.Fatal("invalid handoff mutated circle or account")
			}
		})
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, supervisor); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{handoff}); !errors.Is(err, ErrSupervisorHandoffRequired) {
		t.Fatalf("inactive supervisor handoff = %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NULL WHERE id = $1::uuid`, supervisor); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, circleID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{handoff}); !errors.Is(err, ErrSupervisorHandoffRequired) {
		t.Fatalf("inactive circle handoff = %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived = FALSE WHERE id = $1::uuid`, circleID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{handoff}); err != nil {
		t.Fatalf("manager closure: %v", err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT c.is_archived, u.deleted_at IS NOT NULL FROM circles c JOIN users u ON u.id = c.teacher_id WHERE c.id = $1::uuid`, circleID).Scan(&archived, &deleted); err != nil {
		t.Fatal(err)
	}
	if !archived || !deleted {
		t.Fatal("manager closure did not archive and tombstone")
	}
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, manager).Scan(&count); err != nil || count != 0 {
		t.Fatalf("manager device tokens after closure = %d, err=%v", count, err)
	}
	if err := repo.UpsertDeviceToken(ctx, manager, "manager-closure-token", "android", nil); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("manager token registration after closure = %v, want %v", err, ErrAccountDeleted)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE source_ref_id = $1::uuid AND preference_override AND push_expires_at > NOW() + INTERVAL '29 days'`, circleID).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 2 {
		t.Fatalf("mandatory member notices = %d, want 2", count)
	}
}

func TestSessionRepository_CloseManagerAccountValidatesAllHandoffsBeforeProjection(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "manager-all-handoffs")
	supervisor := seedAuthUser(t, repo, "supervisor-all-handoffs")
	member := seedAuthUser(t, repo, "member-all-handoffs")
	ids := []uuid.UUID{uuid.MustParse("00000000-0000-0000-0000-000000000001"), uuid.MustParse("00000000-0000-0000-0000-000000000002")}
	for i, id := range ids {
		if _, err := repo.pool.Exec(ctx, `INSERT INTO circles (id, name, teacher_id, invite_code) VALUES ($1, 'Closure', $2, $3)`, id, manager, fmt.Sprintf("ALL-%d", i)); err != nil {
			t.Fatal(err)
		}
		if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1, $2, 'supervisor'), ($1, $3, 'student')`, id, supervisor, member); err != nil {
			t.Fatal(err)
		}
	}
	projections := 0
	repo.SetManagerNoticeProjector(func(ctx context.Context, tx pgx.Tx, recipient, circle uuid.UUID, now time.Time) error {
		projections++
		return testManagerNoticeProjector(ctx, tx, recipient, circle, now)
	})
	_, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{{ids[0], uuid.MustParse(supervisor)}, {ids[1], uuid.MustParse(member)}})
	if !errors.Is(err, ErrSupervisorHandoffRequired) {
		t.Fatalf("invalid second handoff: %v", err)
	}
	if projections != 0 {
		t.Fatalf("projected %d notices before validating all handoffs", projections)
	}
	var changed int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM circles WHERE id = ANY($1::uuid[]) AND is_archived`, ids).Scan(&changed); err != nil || changed != 0 {
		t.Fatalf("archived circles = %d: %v", changed, err)
	}
}

func TestSessionRepository_CloseManagerAccountWithNoOwnedCirclesRequiresManagerRole(t *testing.T) {
	repo := newSessionRepo(t)
	repo.SetManagerNoticeProjector(testManagerNoticeProjector)
	ctx := context.Background()
	owner := seedAuthUser(t, repo, "handoff-empty-owner")
	supervisor := seedAuthUser(t, repo, "handoff-empty-supervisor")
	student := seedAuthUser(t, repo, "handoff-empty-student")
	var circleID uuid.UUID
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Other Owner', $1::uuid, 'EMPTY-HANDOFF') RETURNING id`, owner).Scan(&circleID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1, $2::uuid, 'supervisor'), ($1, $3::uuid, 'student')`, circleID, supervisor, student); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.CloseManagerAccount(ctx, student, []SupervisorHandoff{}); !errors.Is(err, ErrManagerAccountRequired) {
		t.Fatalf("student closure through manager path: %v", err)
	}
	if _, err := repo.CloseManagerAccount(ctx, supervisor, []SupervisorHandoff{}); err != nil {
		t.Fatalf("manager closure with no owned active circles: %v", err)
	}
	var archived, supervisorDeleted, studentDeleted bool
	if err := repo.pool.QueryRow(ctx, `
		SELECT c.is_archived, supervisor.deleted_at IS NOT NULL, student.deleted_at IS NOT NULL
		FROM circles c JOIN users supervisor ON supervisor.id = $2::uuid JOIN users student ON student.id = $3::uuid
		WHERE c.id = $1 AND c.teacher_id = $4::uuid
	`, circleID, supervisor, student, owner).Scan(&archived, &supervisorDeleted, &studentDeleted); err != nil {
		t.Fatal(err)
	}
	if archived || !supervisorDeleted || studentDeleted {
		t.Fatalf("archived=%v supervisor deleted=%v student deleted=%v", archived, supervisorDeleted, studentDeleted)
	}
}

func TestSessionRepository_CloseManagerAccountDoesNotWaitForRecipientAfterCircleLock(t *testing.T) {
	repo := newSessionRepo(t)
	repo.SetManagerNoticeProjector(testManagerNoticeProjector)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "manager-recipient-lock")
	supervisor := seedAuthUser(t, repo, "supervisor-recipient-lock")
	member := seedAuthUser(t, repo, "member-recipient-lock")
	var circle uuid.UUID
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Closure', $1, 'LOCK-RECIPIENT') RETURNING id`, manager).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1, $2, 'supervisor'), ($1, $3, 'student')`, circle, supervisor, member); err != nil {
		t.Fatal(err)
	}
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `SELECT id FROM users WHERE id = $1 FOR UPDATE`, member); err != nil {
		t.Fatal(err)
	}
	deadline, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	_, err = repo.CloseManagerAccount(deadline, manager, []SupervisorHandoff{{circle, uuid.MustParse(supervisor)}})
	if !errors.Is(err, ErrManagerClosureBusy) {
		t.Fatalf("closure must fail promptly when recipient is locked, got %v", err)
	}
	probeCtx, probeCancel := context.WithTimeout(ctx, time.Second)
	defer probeCancel()
	if _, err := tx.Exec(probeCtx, `SELECT id FROM circles WHERE id = $1 FOR UPDATE`, circle); err != nil {
		t.Fatalf("circle lock remained held: %v", err)
	}
	var archived, deleted bool
	var notices int
	if err := repo.pool.QueryRow(ctx, `SELECT c.is_archived, u.deleted_at IS NOT NULL, (SELECT count(*) FROM notifications WHERE source_ref_id = c.id) FROM circles c JOIN users u ON u.id = c.teacher_id WHERE c.id = $1`, circle).Scan(&archived, &deleted, &notices); err != nil {
		t.Fatal(err)
	}
	if archived || deleted || notices != 0 {
		t.Fatalf("busy closure left archived=%v deleted=%v notices=%d", archived, deleted, notices)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{{circle, uuid.MustParse(supervisor)}}); err != nil {
		t.Fatalf("retry after recipient lock released: %v", err)
	}
}

func TestSessionRepository_CloseManagerAccountRollsBackOnNoticeFailure(t *testing.T) {
	repo := newSessionRepo(t)
	repo.SetManagerNoticeProjector(testManagerNoticeProjector)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "manager-notice-rollback")
	supervisor := seedAuthUser(t, repo, "supervisor-notice-rollback")
	var circleID string
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Rollback Circle', $1::uuid, 'CLOSE-2') RETURNING id::text`, manager).Scan(&circleID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'supervisor')`, circleID, supervisor); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `DROP TABLE notifications CASCADE`); err != nil {
		t.Fatal(err)
	}
	handoff := SupervisorHandoff{CircleID: uuid.MustParse(circleID), SupervisorUserID: uuid.MustParse(supervisor)}
	if _, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{handoff}); err == nil {
		t.Fatal("notice failure must reject deletion")
	}
	var archived, deleted bool
	if err := repo.pool.QueryRow(ctx, `SELECT c.is_archived, u.deleted_at IS NOT NULL FROM circles c JOIN users u ON u.id = c.teacher_id WHERE c.id = $1::uuid`, circleID).Scan(&archived, &deleted); err != nil {
		t.Fatal(err)
	}
	if archived || deleted {
		t.Fatal("notice failure mutated circle or account")
	}
}

func TestSessionRepository_CloseManagerAccountWaitsForSelectedSupervisorClosure(t *testing.T) {
	repo := newSessionRepo(t)
	repo.SetManagerNoticeProjector(testManagerNoticeProjector)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "manager-concurrent-supervisor")
	supervisor := seedAuthUser(t, repo, "closing-supervisor")
	var circleID string
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Concurrent Handoff', $1::uuid, 'CLOSE-3') RETURNING id::text`, manager).Scan(&circleID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'supervisor')`, circleID, supervisor); err != nil {
		t.Fatal(err)
	}
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, supervisor); err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() {
		_, err := repo.CloseManagerAccount(ctx, manager, []SupervisorHandoff{{CircleID: uuid.MustParse(circleID), SupervisorUserID: uuid.MustParse(supervisor)}})
		result <- err
	}()
	select {
	case err := <-result:
		t.Fatalf("closure bypassed selected supervisor lock: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-result; !errors.Is(err, ErrSupervisorHandoffRequired) {
		t.Fatalf("deleted supervisor accepted: %v", err)
	}
	var archived bool
	if err := repo.pool.QueryRow(ctx, `SELECT is_archived FROM circles WHERE id = $1::uuid`, circleID).Scan(&archived); err != nil {
		t.Fatal(err)
	}
	if archived {
		t.Fatal("failed supervisor handoff archived circle")
	}
}

func TestSessionRepository_CloseStudentAccountPreservesHistoryAndErasesPrivateData(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "closure-eligible")
	if err := repo.CreateEmptyProfile(ctx, userID); err != nil {
		t.Fatalf("create profile: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `
		UPDATE profiles
		SET display_name = 'Student', full_name = 'Private Name', country = 'EG',
		    phone = '+201000000000', bio = 'private bio', avatar_url = 'https://example.test/avatar',
		    preferred_language = 'en', timezone = 'Africa/Cairo', completed_at = NOW()
		WHERE user_id = $1::uuid;
	`, userID); err != nil {
		t.Fatalf("prepare profile: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `CREATE TABLE account_history_fixture (user_id UUID NOT NULL REFERENCES users(id) ON DELETE NO ACTION, content TEXT NOT NULL)`); err != nil {
		t.Fatalf("create history fixture: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO account_history_fixture (user_id, content) VALUES ($1::uuid, 'retained recitation')`, userID); err != nil {
		t.Fatalf("seed history: %v", err)
	}
	session := createRepoSession(t, repo, userID, nil)
	if err := repo.UpsertDeviceToken(ctx, userID, "student-closure-token", "android", nil); err != nil {
		t.Fatal(err)
	}

	firebaseUID, err := repo.CloseStudentAccount(ctx, userID)
	if err != nil {
		t.Fatalf("CloseStudentAccount: %v", err)
	}
	if firebaseUID != "firebase-auth-closure-eligible" {
		t.Fatalf("cleanup uid: got %q", firebaseUID)
	}
	var deletedAt, language, timezone string
	var email, fullName, country, phone, bio, avatarURL, displayName sql.NullString
	if err := repo.pool.QueryRow(ctx, `
		SELECT u.deleted_at::text, u.email, p.full_name, p.country, p.phone, p.bio,
		       p.avatar_url, p.display_name, p.preferred_language, p.timezone
		FROM users u JOIN profiles p ON p.user_id = u.id WHERE u.id = $1::uuid
	`, userID).Scan(&deletedAt, &email, &fullName, &country, &phone, &bio, &avatarURL, &displayName, &language, &timezone); err != nil {
		t.Fatalf("load closed account: %v", err)
	}
	if deletedAt == "" || email.Valid || fullName.Valid || country.Valid || phone.Valid || bio.Valid || avatarURL.Valid || !displayName.Valid || displayName.String != "Student" || language != "ar" || timezone != "UTC" {
		t.Fatalf("closed account retained unexpected data: deleted=%q email=%+v full=%+v country=%+v phone=%+v bio=%+v avatar=%+v display=%+v language=%q", deletedAt, email, fullName, country, phone, bio, avatarURL, displayName, language)
	}
	if _, err := repo.GetByID(ctx, session.ID); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("old backend session: got %v, want revoked/absent", err)
	}
	var tokenCount int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, userID).Scan(&tokenCount); err != nil || tokenCount != 0 {
		t.Fatalf("student device tokens after closure = %d, err=%v", tokenCount, err)
	}
	if err := repo.UpsertDeviceToken(ctx, userID, "student-closure-token", "android", nil); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("student token registration after closure = %v, want %v", err, ErrAccountDeleted)
	}
	if _, err := repo.GetUserProfileByUserID(ctx, userID); !errors.Is(err, ErrUserNotFound) {
		t.Fatalf("closed account profile: got %v, want %v", err, ErrUserNotFound)
	}
	if _, _, err := repo.UpsertUserByFirebaseUID(ctx, firebaseUID, "resurrect@example.com"); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("closed account registration replay: got %v, want %v", err, ErrAccountDeleted)
	}
	pending, err := repo.ListPendingFirebaseDeletions(ctx, nil, 1)
	if err != nil || len(pending) != 1 || pending[0].UserID != userID {
		t.Fatalf("first pending page: rows=%v err=%v", pending, err)
	}
	pending, err = repo.ListPendingFirebaseDeletions(ctx, &userID, 1)
	if err != nil || len(pending) != 0 {
		t.Fatalf("pending page after cursor: rows=%v err=%v", pending, err)
	}
	if err := repo.ClearDeletedAccountFirebaseUID(ctx, userID, firebaseUID); err != nil {
		t.Fatalf("clear deleted Firebase UID: %v", err)
	}
	if err := repo.CreateSession(ctx, Session{ID: uuid.NewString(), UserID: userID, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("closed account session creation: got %v, want %v", err, ErrAccountDeleted)
	}
	var history string
	if err := repo.pool.QueryRow(ctx, `SELECT content FROM account_history_fixture WHERE user_id = $1::uuid`, userID).Scan(&history); err != nil || history != "retained recitation" {
		t.Fatalf("history after closure: content=%q err=%v", history, err)
	}
}

func TestSessionRepository_CloseStudentAccountAllowsStudentWhoLeftActiveSession(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "closure-left-manager")
	student := seedAuthUser(t, repo, "closure-left-student")
	var circleID, sessionID string
	if err := repo.pool.QueryRow(ctx, `INSERT INTO circles (name, teacher_id, invite_code) VALUES ('Left Circle', $1::uuid, 'LEFT-1') RETURNING id::text`, manager).Scan(&circleID); err != nil {
		t.Fatalf("create circle: %v", err)
	}
	if err := repo.pool.QueryRow(ctx, `INSERT INTO sessions (circle_id, created_by, status, media_room_ref) VALUES ($1::uuid, $2::uuid, 'active', 'left-room') RETURNING id::text`, circleID, manager).Scan(&sessionID); err != nil {
		t.Fatalf("create active session: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO session_participant_presence (session_id, user_id, is_currently_present) VALUES ($1::uuid, $2::uuid, FALSE)`, sessionID, student); err != nil {
		t.Fatalf("create historical presence: %v", err)
	}
	if _, err := repo.CloseStudentAccount(ctx, student); err != nil {
		t.Fatalf("CloseStudentAccount for departed participant: %v", err)
	}
}

func TestSessionRepository_CloseStudentAccountRejectsManagerAndActiveMediaParticipant(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	manager := seedAuthUser(t, repo, "closure-manager")
	student := seedAuthUser(t, repo, "closure-live-student")
	var circleID, liveSessionID string
	if err := repo.pool.QueryRow(ctx, `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ('Closure Circle', $1::uuid, 'CLOSE-1') RETURNING id::text
	`, manager).Scan(&circleID); err != nil {
		t.Fatalf("create circle: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `
		INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'teacher');
	`, circleID, manager); err != nil {
		t.Fatalf("create manager membership: %v", err)
	}
	if _, err := repo.CloseStudentAccount(ctx, manager); !errors.Is(err, ErrAccountIneligible) {
		t.Fatalf("manager closure: got %v, want %v", err, ErrAccountIneligible)
	}
	if _, err := repo.pool.Exec(ctx, `
		INSERT INTO circle_members (circle_id, user_id, role) VALUES ($1::uuid, $2::uuid, 'student');
	`, circleID, student); err != nil {
		t.Fatalf("create student membership: %v", err)
	}
	if err := repo.pool.QueryRow(ctx, `
		INSERT INTO sessions (circle_id, created_by, status, media_room_ref)
		VALUES ($1::uuid, $2::uuid, 'active', 'closure-room') RETURNING id::text
	`, circleID, manager).Scan(&liveSessionID); err != nil {
		t.Fatalf("create active session: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `
		INSERT INTO session_participant_presence (session_id, user_id, is_currently_present)
		VALUES ($1::uuid, $2::uuid, TRUE)
	`, liveSessionID, student); err != nil {
		t.Fatalf("create active presence: %v", err)
	}
	if _, err := repo.CloseStudentAccount(ctx, student); !errors.Is(err, ErrAccountActiveSession) {
		t.Fatalf("active media participant closure: got %v, want %v", err, ErrAccountActiveSession)
	}
	var deletedAt *time.Time
	if err := repo.pool.QueryRow(ctx, `SELECT deleted_at FROM users WHERE id = $1::uuid`, student).Scan(&deletedAt); err != nil || deletedAt != nil {
		t.Fatalf("rejected closure mutated account: deleted_at=%v err=%v", deletedAt, err)
	}
}

func TestSessionRepository_CloseStudentAccountRollsBackWhenProfileScrubFails(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "closure-rollback")
	if err := repo.CreateEmptyProfile(ctx, userID); err != nil {
		t.Fatalf("create profile: %v", err)
	}
	session := createRepoSession(t, repo, userID, nil)
	if _, err := repo.pool.Exec(ctx, `
		CREATE FUNCTION reject_profile_scrub() RETURNS trigger LANGUAGE plpgsql AS $$
		BEGIN RAISE EXCEPTION 'reject profile scrub'; END $$;
		CREATE TRIGGER reject_profile_scrub BEFORE UPDATE ON profiles
		FOR EACH ROW EXECUTE FUNCTION reject_profile_scrub();
	`); err != nil {
		t.Fatalf("install scrub failure trigger: %v", err)
	}
	if _, err := repo.CloseStudentAccount(ctx, userID); err == nil {
		t.Fatal("CloseStudentAccount must fail when profile scrub fails")
	}
	var email string
	var deletedAt *time.Time
	if err := repo.pool.QueryRow(ctx, `SELECT email, deleted_at FROM users WHERE id = $1::uuid`, userID).Scan(&email, &deletedAt); err != nil || email != "closure-rollback@example.com" || deletedAt != nil {
		t.Fatalf("failed closure partially changed account: email=%q deleted_at=%v err=%v", email, deletedAt, err)
	}
	if _, err := repo.GetByID(ctx, session.ID); err != nil {
		t.Fatalf("failed closure revoked session: %v", err)
	}
}

func TestSessionRepository_CloseStudentAccountSerializesSessionCreation(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "closure-race")
	start := make(chan struct{})
	results := make(chan error, 32)
	var wg sync.WaitGroup
	for i := 0; i < cap(results); i++ {
		wg.Add(1)
		go func(i int) {
			defer wg.Done()
			<-start
			var err error
			if i%2 == 0 {
				_, _, err = repo.UpsertUserByFirebaseUID(ctx, "firebase-auth-closure-race", "closure-race@example.com")
			} else {
				err = repo.CreateSession(ctx, Session{
					ID: uuid.NewString(), UserID: userID,
					LastActivityAt: time.Now().UTC(), ExpiresAt: time.Now().UTC().Add(time.Hour),
				})
			}
			results <- err
		}(i)
	}
	close(start)
	if _, err := repo.CloseStudentAccount(ctx, userID); err != nil {
		t.Fatalf("CloseStudentAccount: %v", err)
	}
	wg.Wait()
	close(results)
	for err := range results {
		if err != nil && !errors.Is(err, ErrAccountDeleted) {
			t.Fatalf("concurrent session creation: %v", err)
		}
	}
	var sessions int
	if err := repo.pool.QueryRow(ctx, `SELECT COUNT(*) FROM user_sessions WHERE user_id = $1::uuid`, userID).Scan(&sessions); err != nil || sessions != 0 {
		t.Fatalf("sessions after closure race: count=%d err=%v", sessions, err)
	}
	if _, _, err := repo.UpsertUserByFirebaseUID(ctx, "firebase-auth-closure-race", "closure-race@example.com"); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("registration after closure race: got %v, want %v", err, ErrAccountDeleted)
	}
}

// Removing the identity of a deactivated or waiting account would make the
// promised return impossible.
func TestSessionRepository_FirebaseCleanupTouchesOnlyErasedAccounts(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	account := func(label, state string) string {
		t.Helper()
		id := seedAuthUser(t, repo, label)
		if _, err := repo.pool.Exec(ctx, `UPDATE users SET `+state+` WHERE id = $1::uuid`, id); err != nil {
			t.Fatalf("set %s: %v", label, err)
		}
		return id
	}
	protected := map[string]string{
		"open":        account("open", `updated_at = NOW()`),
		"deactivated": account("deactivated", `deleted_at = NOW() - INTERVAL '1 year'`),
		"waiting":     account("waiting", `deleted_at = NOW(), erase_after = NOW() + INTERVAL '30 days'`),
		"due":         account("due", `deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day'`),
	}
	erased := account("erased", `deleted_at = NOW(), erase_after = NOW(), erased_at = NOW()`)

	pending, err := repo.ListPendingFirebaseDeletions(ctx, nil, 10)
	if err != nil || len(pending) != 1 || pending[0].UserID != erased {
		t.Fatalf("accounts listed for identity removal = %v, err=%v, want only the erased one", pending, err)
	}
	for label, id := range protected {
		if err := repo.ClearDeletedAccountFirebaseUID(ctx, id, "firebase-auth-"+label); err != nil {
			t.Fatalf("clear %s: %v", label, err)
		}
		var kept bool
		if err := repo.pool.QueryRow(ctx, `SELECT firebase_uid IS NOT NULL FROM users WHERE id = $1::uuid`, id).Scan(&kept); err != nil || !kept {
			t.Errorf("%s account lost its sign-in identity (err=%v)", label, err)
		}
	}
}

// newSessionRepo opens an isolated schema with the auth migration chain
// applied and returns a session repository bound to that schema.
func newSessionRepo(t *testing.T) *SessionRepository {
	t.Helper()
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	schema := fmt.Sprintf("test_auth_repo_%d", time.Now().UnixNano())
	sep := "?"
	if strings.Contains(dbURL, sep) {
		sep = "&"
	}
	pool, err := pgxpool.New(ctx, dbURL+sep+"search_path="+schema)
	if err != nil {
		t.Fatalf("open pool: %v", err)
	}
	t.Cleanup(func() {
		_, _ = pool.Exec(context.Background(), "DROP SCHEMA IF EXISTS "+schema+" CASCADE")
		pool.Close()
	})
	if _, err := pool.Exec(ctx, "CREATE SCHEMA "+schema); err != nil {
		t.Fatalf("create schema: %v", err)
	}

	_, thisFile, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("could not determine test file path")
	}
	migrationsDir := filepath.Join(filepath.Dir(thisFile), "..", "..", "migrations")
	for _, name := range authRepoMigrations {
		sql, err := os.ReadFile(filepath.Join(migrationsDir, name))
		if err != nil {
			t.Fatalf("read migration %s: %v", name, err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("apply migration %s: %v", name, err)
		}
	}
	return NewSessionRepository(pool)
}

// seedAuthUser inserts one users row and returns its UUID.
func seedAuthUser(t *testing.T, repo *SessionRepository, label string) string {
	t.Helper()
	var id string
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO users (firebase_uid, email)
		VALUES ($1, $2)
		RETURNING id::text
	`, "firebase-auth-"+label, label+"@example.com").Scan(&id); err != nil {
		t.Fatalf("seed user %s: %v", label, err)
	}
	return id
}

// createRepoSession persists one session for userID with whole-second
// timestamps so round-trips compare exactly.
func createRepoSession(t *testing.T, repo *SessionRepository, userID string, deviceName *string) Session {
	t.Helper()
	session := Session{
		ID:             uuid.NewString(),
		UserID:         userID,
		DeviceName:     deviceName,
		LastActivityAt: time.Now().UTC().Truncate(time.Second),
		ExpiresAt:      time.Now().UTC().Add(24 * time.Hour).Truncate(time.Second),
	}
	if err := repo.CreateSession(context.Background(), session); err != nil {
		t.Fatalf("create session: %v", err)
	}
	return session
}

func TestSessionRepository_UpsertUserByFirebaseUID(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()

	user, inserted, err := repo.UpsertUserByFirebaseUID(ctx, "uid-upsert-1", "upsert1@example.com")
	if err != nil || !inserted {
		t.Fatalf("first upsert: got (%v, %v) want (nil, true)", err, inserted)
	}
	if user.ID == "" || user.FirebaseUID != "uid-upsert-1" || user.Email != "upsert1@example.com" {
		t.Fatalf("inserted user projection: %+v", user)
	}

	// Replay of the same Firebase identity must be idempotent and keep the ID.
	replayed, inserted, err := repo.UpsertUserByFirebaseUID(ctx, "uid-upsert-1", "upsert1@example.com")
	if err != nil || inserted {
		t.Fatalf("replay upsert: got (%v, %v) want (nil, false)", err, inserted)
	}
	if replayed.ID != user.ID {
		t.Fatalf("replay must keep user id: got %q want %q", replayed.ID, user.ID)
	}

	// Replay with a changed email refreshes the stored email.
	refreshed, _, err := repo.UpsertUserByFirebaseUID(ctx, "uid-upsert-1", "renamed@example.com")
	if err != nil {
		t.Fatalf("email refresh upsert: %v", err)
	}
	if refreshed.Email != "renamed@example.com" {
		t.Fatalf("email not refreshed: got %q", refreshed.Email)
	}

	// The same email bound to a different Firebase UID must be rejected.
	_, _, err = repo.UpsertUserByFirebaseUID(ctx, "uid-upsert-2", "renamed@example.com")
	if !errors.Is(err, ErrDuplicateEmail) {
		t.Fatalf("duplicate email: got %v want %v", err, ErrDuplicateEmail)
	}
}

func TestSessionRepository_DeviceTokenUpsertAndOwnerScopedRemoval(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	owner := seedAuthUser(t, repo, "fcm-owner")
	other := seedAuthUser(t, repo, "fcm-other")
	var sourceID = uuid.NewString()
	if _, err := repo.pool.Exec(ctx, `
		INSERT INTO notifications (
		    user_id, type, source_event_id, source_ref_type, source_ref_id,
		    title, body, push_expires_at
		) VALUES ($1::uuid, 'session_started', 'pending-source', 'session', $2::uuid,
		          'Session started', 'A session started', NOW() + INTERVAL '1 hour')
	`, owner, sourceID); err != nil {
		t.Fatalf("seed pending intent: %v", err)
	}
	if _, err := repo.pool.Exec(ctx, `INSERT INTO notifications (user_id, type, source_event_id, source_ref_type, source_ref_id, title, body, push_expires_at) VALUES ($1::uuid, 'queue_your_turn', 'queue-pending-source', 'session', $2::uuid, 'Your turn', 'Your turn', NOW() + INTERVAL '1 hour')`, owner, sourceID); err != nil {
		t.Fatalf("seed queue intent: %v", err)
	}
	label := "Browser"
	if err := repo.UpsertDeviceToken(ctx, owner, "opaque-token", "web", &label); err != nil {
		t.Fatalf("register token: %v", err)
	}
	updatedLabel := "Updated Browser"
	if err := repo.UpsertDeviceToken(ctx, owner, "opaque-token", "web", &updatedLabel); err != nil {
		t.Fatalf("refresh token: %v", err)
	}
	if err := repo.DeleteDeviceToken(ctx, other, "opaque-token"); err != nil {
		t.Fatalf("other user removal: %v", err)
	}
	var gotLabel string
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT device_label FROM device_tokens WHERE user_id = $1::uuid AND token = $2`, owner, "opaque-token").Scan(&gotLabel); err != nil {
		t.Fatalf("read retained token: %v", err)
	}
	if gotLabel != updatedLabel {
		t.Fatalf("refreshed label: got %q want %q", gotLabel, updatedLabel)
	}
	var deliveryState string
	if err := repo.pool.QueryRow(ctx, `SELECT delivery_state FROM notifications WHERE user_id = $1::uuid AND source_event_id = 'pending-source'`, owner).Scan(&deliveryState); err != nil || deliveryState != "pending_attempt" {
		t.Fatalf("pending delivery state: got %q err=%v", deliveryState, err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT delivery_state FROM notifications WHERE user_id = $1::uuid AND source_event_id = 'queue-pending-source'`, owner).Scan(&deliveryState); err != nil || deliveryState != "pending_no_device" {
		t.Fatalf("unverified queue delivery state: got %q err=%v", deliveryState, err)
	}
	if err := repo.DeleteDeviceToken(ctx, owner, "opaque-token"); err != nil {
		t.Fatalf("owner removal: %v", err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT COUNT(*) FROM device_tokens WHERE token = $1`, "opaque-token").Scan(&count); err != nil || count != 0 {
		t.Fatalf("remaining token rows: got %d, err=%v", count, err)
	}
}

func TestSessionRepository_DeviceTokenWakeAfterCommit(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "fcm-wake")
	calls := 0
	repo.SetDeviceTokenWake(func(ctx context.Context, gotUserID string) {
		calls++
		var count int
		if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, gotUserID).Scan(&count); err != nil || count != 1 || gotUserID != userID {
			t.Errorf("wake must observe committed registration for user: count=%d err=%v", count, err)
		}
	})
	if err := repo.UpsertDeviceToken(ctx, userID, "wake-token", "android", nil); err != nil {
		t.Fatal(err)
	}
	if calls != 1 {
		t.Fatalf("wake calls = %d, want 1", calls)
	}
	if err := repo.UpsertDeviceToken(ctx, uuid.NewString(), "other-token", "android", nil); !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("missing account: %v", err)
	}
	if calls != 1 {
		t.Fatalf("failed registration woke queue: %d calls", calls)
	}
}

func TestSessionRepository_DeviceTokenUpsertWaitsForAccountClosure(t *testing.T) {
	repo := newSessionRepo(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	userID := seedAuthUser(t, repo, "fcm-close-race")
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, userID); err != nil {
		t.Fatal(err)
	}
	registered := make(chan error, 1)
	go func() {
		registered <- repo.UpsertDeviceToken(ctx, userID, "overlap-token", "android", nil)
	}()
	select {
	case err := <-registered:
		t.Fatalf("token registration bypassed account row lock: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-registered; !errors.Is(err, ErrAccountDeleted) {
		t.Fatalf("overlapping registration = %v, want %v", err, ErrAccountDeleted)
	}
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM device_tokens WHERE user_id = $1::uuid`, userID).Scan(&count); err != nil || count != 0 {
		t.Fatalf("tokens after overlapping closure = %d, err=%v", count, err)
	}
}

func TestSessionRepository_GetUserByFirebaseUID(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	seeded := seedAuthUser(t, repo, "by-uid")

	user, err := repo.GetUserByFirebaseUID(ctx, "firebase-auth-by-uid")
	if err != nil {
		t.Fatalf("GetUserByFirebaseUID: %v", err)
	}
	if user.ID != seeded || user.Email != "by-uid@example.com" {
		t.Fatalf("user projection: got %+v want id %s", user, seeded)
	}

	if _, err := repo.GetUserByFirebaseUID(ctx, "firebase-auth-unknown"); !errors.Is(err, ErrUserNotFound) {
		t.Fatalf("unknown uid: got %v want %v", err, ErrUserNotFound)
	}
}

func TestSessionRepository_GetUserByEmail(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	seeded := seedAuthUser(t, repo, "by-email")

	user, err := repo.GetUserByEmail(ctx, "by-email@example.com")
	if err != nil {
		t.Fatalf("GetUserByEmail: %v", err)
	}
	if user.ID != seeded || user.FirebaseUID != "firebase-auth-by-email" {
		t.Fatalf("user projection: got %+v want id %s", user, seeded)
	}

	if _, err := repo.GetUserByEmail(ctx, "ghost@example.com"); !errors.Is(err, ErrUserNotFound) {
		t.Fatalf("unknown email: got %v want %v", err, ErrUserNotFound)
	}
}

func TestSessionRepository_CreateEmptyProfile(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "empty-profile")

	if err := repo.CreateEmptyProfile(ctx, userID); err != nil {
		t.Fatalf("CreateEmptyProfile: %v", err)
	}
	if err := repo.CreateEmptyProfile(ctx, userID); err != nil {
		t.Fatalf("CreateEmptyProfile replay must be idempotent: %v", err)
	}

	profile, err := repo.GetUserProfileByUserID(ctx, userID)
	if err != nil {
		t.Fatalf("GetUserProfileByUserID: %v", err)
	}
	if profile.ID != userID || profile.DisplayName != nil || profile.PreferredLanguage != "ar" || profile.Timezone != "UTC" {
		t.Fatalf("empty profile projection: %+v", profile)
	}
}

func TestSessionRepository_GetByIDAndUserID_RequiresOwnership(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	owner := seedAuthUser(t, repo, "session-owner")
	intruder := seedAuthUser(t, repo, "session-intruder")
	device := "Pixel 9"
	session := createRepoSession(t, repo, owner, &device)

	fetched, err := repo.GetByIDAndUserID(ctx, session.ID, owner)
	if err != nil {
		t.Fatalf("owner lookup: %v", err)
	}
	if fetched.UserID != owner || fetched.DeviceName == nil || *fetched.DeviceName != device {
		t.Fatalf("owned session projection: %+v", fetched)
	}

	if _, err := repo.GetByIDAndUserID(ctx, session.ID, intruder); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("foreign session must not resolve: got %v want %v", err, ErrSessionNotFound)
	}
	if _, err := repo.GetByIDAndUserID(ctx, uuid.NewString(), owner); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("unknown session: got %v want %v", err, ErrSessionNotFound)
	}
}

func TestSessionRepository_GetLocalUserIDByFirebaseUID(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	seeded := seedAuthUser(t, repo, "local-id")

	id, err := repo.GetLocalUserIDByFirebaseUID(ctx, "firebase-auth-local-id")
	if err != nil || id != seeded {
		t.Fatalf("local user id: got (%q, %v) want (%q, nil)", id, err, seeded)
	}

	if _, err := repo.GetLocalUserIDByFirebaseUID(ctx, "firebase-auth-missing"); !errors.Is(err, ErrUserNotFound) {
		t.Fatalf("unknown uid: got %v want %v", err, ErrUserNotFound)
	}
}

func TestSessionRepository_Touch_UpdatesActivityAndRequiresRow(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "touch-user")
	session := createRepoSession(t, repo, userID, nil)

	touched := time.Now().UTC().Add(time.Hour).Truncate(time.Second)
	if err := repo.Touch(ctx, session.ID, touched); err != nil {
		t.Fatalf("Touch: %v", err)
	}
	fetched, err := repo.GetByID(ctx, session.ID)
	if err != nil {
		t.Fatalf("GetByID: %v", err)
	}
	if !fetched.LastActivityAt.Equal(touched) {
		t.Fatalf("last activity: got %v want %v", fetched.LastActivityAt, touched)
	}

	if err := repo.Touch(ctx, uuid.NewString(), touched); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("unknown session touch: got %v want %v", err, ErrSessionNotFound)
	}
}

func TestSessionRepository_Revoke_MarksSessionAndRequiresRow(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "revoke-user")
	session := createRepoSession(t, repo, userID, nil)

	revokedAt := time.Now().UTC().Truncate(time.Second)
	if err := repo.Revoke(ctx, session.ID, revokedAt); err != nil {
		t.Fatalf("Revoke: %v", err)
	}
	fetched, err := repo.GetByID(ctx, session.ID)
	if err != nil {
		t.Fatalf("GetByID: %v", err)
	}
	if fetched.RevokedAt == nil || !fetched.RevokedAt.Equal(revokedAt) {
		t.Fatalf("revoked_at: got %v want %v", fetched.RevokedAt, revokedAt)
	}
	if !fetched.IsRevoked() {
		t.Fatal("session must report revoked")
	}

	if err := repo.Revoke(ctx, uuid.NewString(), revokedAt); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("unknown session revoke: got %v want %v", err, ErrSessionNotFound)
	}
}

func TestSessionRepository_DeviceNameRoundTrip(t *testing.T) {
	repo := newSessionRepo(t)
	ctx := context.Background()
	userID := seedAuthUser(t, repo, "device-user")

	device := "Samsung Tab"
	named := createRepoSession(t, repo, userID, &device)
	fetched, err := repo.GetByID(ctx, named.ID)
	if err != nil {
		t.Fatalf("GetByID named device: %v", err)
	}
	if fetched.DeviceName == nil || *fetched.DeviceName != device {
		t.Fatalf("device name: got %v want %q", fetched.DeviceName, device)
	}

	anonymous := createRepoSession(t, repo, userID, nil)
	fetched, err = repo.GetByID(ctx, anonymous.ID)
	if err != nil {
		t.Fatalf("GetByID anonymous device: %v", err)
	}
	if fetched.DeviceName != nil {
		t.Fatalf("nil device name must stay nil: got %q", *fetched.DeviceName)
	}

	if _, err := repo.GetByID(ctx, uuid.NewString()); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("unknown session: got %v want %v", err, ErrSessionNotFound)
	}
}

func TestSessionRepository_CancelledContext_WrapsOperationContext(t *testing.T) {
	repo := newSessionRepo(t)
	userID := seedAuthUser(t, repo, "cancel-user")

	cases := []struct {
		name       string
		run        func(context.Context) error
		wantPrefix string
	}{
		{
			name: "upsert user",
			run: func(ctx context.Context) error {
				_, _, err := repo.UpsertUserByFirebaseUID(ctx, "uid-cancel", "cancel@example.com")
				return err
			},
			wantPrefix: "upsert user by firebase uid",
		},
		{
			name:       "get user by firebase uid",
			run:        func(ctx context.Context) error { _, err := repo.GetUserByFirebaseUID(ctx, "uid-cancel"); return err },
			wantPrefix: "get user by firebase uid",
		},
		{
			name:       "get user by email",
			run:        func(ctx context.Context) error { _, err := repo.GetUserByEmail(ctx, "cancel@example.com"); return err },
			wantPrefix: "get user by email",
		},
		{
			name:       "create empty profile",
			run:        func(ctx context.Context) error { return repo.CreateEmptyProfile(ctx, userID) },
			wantPrefix: "create empty profile",
		},
		{
			name: "create session",
			run: func(ctx context.Context) error {
				return repo.CreateSession(ctx, Session{ID: uuid.NewString(), UserID: userID, ExpiresAt: time.Now()})
			},
			wantPrefix: "create session",
		},
		{
			name: "get by id and user",
			run: func(ctx context.Context) error {
				_, err := repo.GetByIDAndUserID(ctx, uuid.NewString(), userID)
				return err
			},
			wantPrefix: "scan session",
		},
		{
			name: "get local user id",
			run: func(ctx context.Context) error {
				_, err := repo.GetLocalUserIDByFirebaseUID(ctx, "uid-cancel")
				return err
			},
			wantPrefix: "get local user id",
		},
		{
			name:       "touch session",
			run:        func(ctx context.Context) error { return repo.Touch(ctx, uuid.NewString(), time.Now()) },
			wantPrefix: "touch session",
		},
		{
			name:       "revoke session",
			run:        func(ctx context.Context) error { return repo.Revoke(ctx, uuid.NewString(), time.Now()) },
			wantPrefix: "revoke session",
		},
	}

	for _, tc := range cases {
		tc := tc
		t.Run(tc.name, func(t *testing.T) {
			ctx, cancel := context.WithCancel(context.Background())
			cancel()
			err := tc.run(ctx)
			if err == nil {
				t.Fatal("expected error for cancelled context")
			}
			if !strings.HasPrefix(err.Error(), tc.wantPrefix) {
				t.Fatalf("error must carry operation context %q, got %v", tc.wantPrefix, err)
			}
		})
	}
}
