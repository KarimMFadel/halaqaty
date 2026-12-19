//go:build integration

package rbac

import (
	"context"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
)

func TestRepository_LockUserWaitsForClosureAndRejectsDeletedTarget(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	userID := seedIntegrationUser(t, repo, "closure-role-race")
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, userID); err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() { result <- repo.LockUser(ctx, userID) }()
	select {
	case err := <-result:
		t.Fatalf("role lock bypassed in-flight closure: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-result; !errors.Is(err, ErrMemberNotFound) {
		t.Fatalf("deleted role target = %v", err)
	}
}

func TestAcceptCircleInvitation_WaitsForInviterClosure(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate test")
	}
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000022_circle_invitations.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	owner := seedIntegrationUser(t, repo, "invite-owner")
	inviter := seedIntegrationUser(t, repo, "invite-closed-teacher")
	recipient := seedIntegrationUser(t, repo, "invite-recipient")
	circle := seedIntegrationCircle(t, repo, "Invite Closure", owner, "INV-CLOSE")
	seedIntegrationMember(t, repo, circle, owner, RoleTeacher)
	seedIntegrationMember(t, repo, circle, inviter, RoleTeacher)
	invitation, err := repo.ReplacePendingInvitation(ctx, circle, inviter, recipient, RoleTeacher)
	if err != nil {
		t.Fatal(err)
	}
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, inviter); err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() {
		_, err := NewService(repo, nil).AcceptCircleInvitation(ctx, recipient, invitation.ID)
		result <- err
	}()
	select {
	case err := <-result:
		t.Fatalf("accept bypassed in-flight closure: %v", err)
	case <-time.After(100 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-result; !errors.Is(err, ErrInvitationConflict) {
		t.Fatalf("accept after closure = %v, want conflict", err)
	}
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT COUNT(*) FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circle, recipient).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 0 {
		t.Fatal("closed inviter created a membership")
	}
	stored, err := repo.FindInvitation(ctx, invitation.ID)
	if err != nil || stored.State != "pending" {
		t.Fatalf("invitation changed: %+v, %v", stored, err)
	}
}

// TestAcceptCircleInvitation_ConcurrentCreationDoesNotDeadlock covers the circle/user FK lock order.
func TestAcceptCircleInvitation_ConcurrentCreationDoesNotDeadlock(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	_, file, _, _ := runtime.Caller(0)
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000022_circle_invitations.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	inviter := seedIntegrationUser(t, repo, "invite-lock-owner")
	recipient := seedIntegrationUser(t, repo, "invite-lock-recipient")
	other := seedIntegrationUser(t, repo, "invite-lock-other")
	circle := seedIntegrationCircle(t, repo, "Invite Lock", inviter, "INV-LOCK")
	seedIntegrationMember(t, repo, circle, inviter, RoleTeacher)
	invitation, err := repo.ReplacePendingInvitation(ctx, circle, inviter, recipient, RoleStudent)
	if err != nil {
		t.Fatal(err)
	}
	locked := make(chan int32, 1)
	resume := make(chan struct{})
	creation := make(chan error, 1)
	go func() {
		_, err := NewService(&pauseCircleRepository{Repository: repo, locked: locked, resume: resume}, nil).CreateCircleInvitation(ctx, inviter, circle, CreateCircleInvitationRequest{RecipientUserID: other, Role: RoleStudent})
		creation <- err
	}()
	var blockerPID int32
	select {
	case blockerPID = <-locked:
	case err := <-creation:
		t.Fatalf("creation ended before circle lock: %v", err)
	case <-ctx.Done():
		t.Fatal("creation did not lock circle")
	}
	acceptance := make(chan error, 1)
	go func() {
		_, err := NewService(repo, nil).AcceptCircleInvitation(ctx, recipient, invitation.ID)
		acceptance <- err
	}()
	for {
		var waiting bool
		err := repo.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND $1 = ANY(pg_blocking_pids(pid)) AND query LIKE '%FROM circles WHERE id = $1::uuid FOR UPDATE%')`, blockerPID).Scan(&waiting)
		if err != nil {
			t.Fatal(err)
		}
		if waiting {
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal("acceptance did not wait on circle")
		case <-time.After(10 * time.Millisecond):
		}
	}
	close(resume)
	if err := <-creation; err != nil {
		t.Fatalf("create invitation: %v", err)
	}
	if err := <-acceptance; err != nil {
		t.Fatalf("accept invitation: %v", err)
	}
}

type pauseCircleRepository struct {
	*Repository
	locked chan int32
	resume chan struct{}
}

func TestCreateCircleInvitation_ConcurrentRecipientLockDoesNotDeadlock(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	_, file, _, _ := runtime.Caller(0)
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000022_circle_invitations.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	inviter := seedIntegrationUser(t, repo, "recipient-lock-owner")
	recipient := seedIntegrationUser(t, repo, "recipient-lock-recipient")
	circle := seedIntegrationCircle(t, repo, "Recipient Lock", inviter, "REC-LOCK")
	seedIntegrationMember(t, repo, circle, inviter, RoleTeacher)
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `SELECT id FROM users WHERE id = $1::uuid FOR UPDATE`, recipient); err != nil {
		t.Fatal(err)
	}
	var blockerPID int32
	if err := tx.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&blockerPID); err != nil {
		t.Fatal(err)
	}
	creation := make(chan error, 1)
	go func() {
		_, err := NewService(repo, nil).CreateCircleInvitation(ctx, inviter, circle, CreateCircleInvitationRequest{RecipientUserID: recipient, Role: RoleStudent})
		creation <- err
	}()
	for {
		var waiting bool
		if err := repo.pool.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM pg_stat_activity WHERE datname = current_database() AND $1 = ANY(pg_blocking_pids(pid)) AND query LIKE '%FROM users%' AND query LIKE '%FOR SHARE%')`, blockerPID).Scan(&waiting); err != nil {
			t.Fatal(err)
		}
		if waiting {
			break
		}
		select {
		case <-ctx.Done():
			t.Fatal("creation did not wait for recipient")
		case <-time.After(10 * time.Millisecond):
		}
	}
	if _, err := tx.Exec(ctx, `SELECT id FROM circles WHERE id = $1::uuid FOR UPDATE`, circle); err != nil {
		t.Fatalf("lock circle after recipient: %v", err)
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-creation; err != nil {
		t.Fatalf("create invitation: %v", err)
	}
}

func (r *pauseCircleRepository) WithinTransaction(ctx context.Context, fn func(Store) error) error {
	return r.Repository.WithinTransaction(ctx, func(tx Store) error {
		return fn(&pauseCircleRepository{Repository: tx.(*Repository), locked: r.locked, resume: r.resume})
	})
}

func (r *pauseCircleRepository) FindCircleByIDForUpdate(ctx context.Context, id string) (Circle, error) {
	circle, err := r.Repository.FindCircleByIDForUpdate(ctx, id)
	if err == nil {
		var pid int32
		if err := r.Repository.q.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&pid); err != nil {
			return Circle{}, err
		}
		r.locked <- pid
		select {
		case <-r.resume:
		case <-ctx.Done():
			return Circle{}, ctx.Err()
		}
	}
	return circle, err
}

func TestCreateCircle_WaitsForAccountClosureAndDoesNotCreateOrphan(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	creator := seedIntegrationUser(t, repo, "create-closure-race")
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, creator); err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() {
		_, createErr := NewService(repo, nil).CreateCircle(ctx, creator, CreateCircleRequest{Name: "Closure Race"})
		result <- createErr
	}()
	select {
	case err := <-result:
		t.Fatalf("circle create bypassed in-flight closure: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-result; !errors.Is(err, ErrMemberNotFound) {
		t.Fatalf("create after closure = %v, want missing active creator", err)
	}
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT COUNT(*) FROM circles WHERE teacher_id = $1::uuid`, creator).Scan(&count); err != nil {
		t.Fatal(err)
	}
	if count != 0 {
		t.Fatalf("created %d circles owned by closed account", count)
	}
}

func TestAssignRole_ClosedReplacementCannotBecomePrimaryTeacher(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	primary := seedIntegrationUser(t, repo, "primary-replacement-race")
	replacement := seedIntegrationUser(t, repo, "closed-replacement-race")
	actor := seedIntegrationUser(t, repo, "actor-replacement-race")
	circleID := seedIntegrationCircle(t, repo, "Replacement Race", primary, "HLQ-RPR01")
	seedIntegrationMember(t, repo, circleID, primary, RoleTeacher)
	seedIntegrationMember(t, repo, circleID, replacement, RoleTeacher)
	seedIntegrationMember(t, repo, circleID, actor, RoleSupervisor)
	tx, err := repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = tx.Rollback(context.Background()) }()
	if _, err := tx.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, replacement); err != nil {
		t.Fatal(err)
	}
	result := make(chan error, 1)
	go func() {
		_, roleErr := NewService(repo, nil).AssignRole(ctx, actor, circleID, primary, RoleStudent)
		result <- roleErr
	}()
	select {
	case err := <-result:
		t.Fatalf("primary teacher change bypassed in-flight closure: %v", err)
	case <-time.After(50 * time.Millisecond):
	}
	if err := tx.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-result; !errors.Is(err, ErrFinalTeacher) {
		t.Fatalf("role change with closed replacement = %v, want final teacher", err)
	}
	var owner string
	if err := repo.pool.QueryRow(ctx, `SELECT teacher_id::text FROM circles WHERE id = $1::uuid`, circleID).Scan(&owner); err != nil {
		t.Fatal(err)
	}
	if owner != primary {
		t.Fatalf("primary teacher changed to %s after candidate closure", owner)
	}
}

func TestAssignRole_UnauthorizedActorCannotProbeTargetAccount(t *testing.T) {
	repo := newIntegrationRepository(t)
	manager := seedIntegrationUser(t, repo, "role-probe-manager")
	outsider := seedIntegrationUser(t, repo, "role-probe-outsider")
	target := seedIntegrationUser(t, repo, "role-probe-target")
	circleID := seedIntegrationCircle(t, repo, "Role Probe", manager, "ROLE-PROBE")
	seedIntegrationMember(t, repo, circleID, manager, RoleTeacher)
	service := NewService(repo, nil)
	for _, targetID := range []string{target, uuid.NewString()} {
		_, err := service.AssignRole(context.Background(), outsider, circleID, targetID, RoleSupervisor)
		if !errors.Is(err, ErrForbidden) {
			t.Fatalf("target %s disclosed account state: %v", targetID, err)
		}
	}
}

var rbacRepoMigrations = []string{
	"000010_auth_roles_profile.up.sql",
	"000011_auth_roles_profile_alignment.up.sql",
	"000012_auth_profiles_display_name.up.sql",
	"000013_create_circles.up.sql",
	"000014_circle_members_circle_fk.up.sql",
	"000015_circle_management.up.sql",
	"000016_live_sessions.up.sql",
	"000019_account_deletion_tombstone.up.sql",
}

// newIntegrationRepository opens an isolated schema with the auth + circle
// migration chain applied and returns a repository bound to that schema.
func newIntegrationRepository(t *testing.T) *Repository {
	t.Helper()
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		t.Skip("DATABASE_URL is not set")
	}
	ctx := context.Background()
	schema := fmt.Sprintf("test_rbac_repo_%d", time.Now().UnixNano())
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
	for _, name := range rbacRepoMigrations {
		sql, err := os.ReadFile(filepath.Join(migrationsDir, name))
		if err != nil {
			t.Fatalf("read migration %s: %v", name, err)
		}
		if _, err := pool.Exec(ctx, string(sql)); err != nil {
			t.Fatalf("apply migration %s: %v", name, err)
		}
	}
	return NewRepository(pool)
}

func seedIntegrationUser(t *testing.T, repo *Repository, label string) string {
	t.Helper()
	var id string
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO users (firebase_uid, email)
		VALUES ($1, $2)
		RETURNING id::text
	`, "firebase-rbac-"+label, label+"-rbac@example.com").Scan(&id); err != nil {
		t.Fatalf("seed user %s: %v", label, err)
	}
	return id
}

func seedIntegrationProfile(t *testing.T, repo *Repository, userID string, displayName, fullName *string) {
	t.Helper()
	if _, err := repo.pool.Exec(context.Background(), `
		INSERT INTO profiles (user_id, display_name, full_name)
		VALUES ($1::uuid, $2, $3)
	`, userID, displayName, fullName); err != nil {
		t.Fatalf("seed profile for %s: %v", userID, err)
	}
}

func seedIntegrationCircle(t *testing.T, repo *Repository, name, teacherID, inviteCode string) string {
	t.Helper()
	var id string
	if err := repo.pool.QueryRow(context.Background(), `
		INSERT INTO circles (name, teacher_id, invite_code)
		VALUES ($1, $2::uuid, $3)
		RETURNING id::text
	`, name, teacherID, inviteCode).Scan(&id); err != nil {
		t.Fatalf("seed circle %s: %v", name, err)
	}
	return id
}

func seedIntegrationMember(t *testing.T, repo *Repository, circleID, userID, role string) {
	t.Helper()
	if _, err := repo.pool.Exec(context.Background(), `
		INSERT INTO circle_members (circle_id, user_id, role)
		VALUES ($1::uuid, $2::uuid, $3)
	`, circleID, userID, role); err != nil {
		t.Fatalf("seed member %s in %s: %v", userID, circleID, err)
	}
}

func TestRepository_RoleInCircle_ReturnsRoleForMembersOnly(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "role-teacher")
	outsider := seedIntegrationUser(t, repo, "role-outsider")
	circle := seedIntegrationCircle(t, repo, "Role Circle", teacher, "HLQ-ROLE1")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)

	role, err := repo.RoleInCircle(ctx, circle, teacher)
	if err != nil || role != RoleTeacher {
		t.Fatalf("member role: got (%q, %v) want (%q, nil)", role, err, RoleTeacher)
	}

	role, err = repo.RoleInCircle(ctx, circle, outsider)
	if err != nil || role != "" {
		t.Fatalf("non-member role: got (%q, %v) want (\"\", nil)", role, err)
	}
}

func TestRepository_ClosedUserCannotListCirclesOrInvitations(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate test")
	}
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000022_circle_invitations.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatal(err)
	}
	teacher := seedIntegrationUser(t, repo, "list-teacher")
	user := seedIntegrationUser(t, repo, "list-closed")
	circle := seedIntegrationCircle(t, repo, "List Circle", teacher, "HLQ-LIST1")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	seedIntegrationMember(t, repo, circle, user, RoleStudent)
	if _, err := repo.pool.Exec(ctx, `INSERT INTO circle_invitations (circle_id, inviter_user_id, recipient_user_id, role) VALUES ($1::uuid, $2::uuid, $3::uuid, 'student')`, circle, teacher, user); err != nil {
		t.Fatal(err)
	}
	check := func(want int) {
		t.Helper()
		circles, err := repo.ListUserCircles(ctx, user, "")
		if err != nil || len(circles) != want {
			t.Errorf("circles = %v, %v; want %d", circles, err, want)
		}
		invitations, err := repo.ListPendingUserInvitations(ctx, user)
		if err != nil || len(invitations) != want {
			t.Errorf("invitations = %v, %v; want %d", invitations, err, want)
		}
	}
	check(1)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, user); err != nil {
		t.Fatal(err)
	}
	check(0)
}
func TestService_ClosedTeacherCannotRefreshInvite(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "closed-refresh")
	circle := seedIntegrationCircle(t, repo, "Closed Refresh Circle", teacher, "HLQ-CLSR1")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, teacher); err != nil {
		t.Fatal(err)
	}
	if _, err := NewService(repo, nil).RefreshInviteCode(ctx, teacher, circle); !errors.Is(err, ErrForbidden) {
		t.Fatalf("refresh error = %v, want forbidden", err)
	}
}
func TestRepository_ClosedUserHasNoMembershipAuthorization(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	user := seedIntegrationUser(t, repo, "closed-auth")
	circle := seedIntegrationCircle(t, repo, "Closed Auth Circle", user, "HLQ-CLSA1")
	seedIntegrationMember(t, repo, circle, user, RoleTeacher)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, user); err != nil {
		t.Fatal(err)
	}
	if role, err := repo.RoleInCircle(ctx, circle, user); err != nil || role != "" {
		t.Errorf("RoleInCircle = %q, %v; want empty role", role, err)
	}
	if role, err := repo.ActiveRoleInCircle(ctx, circle, user); err != nil || role != "" {
		t.Errorf("ActiveRoleInCircle = %q, %v; want empty role", role, err)
	}
	if member, err := repo.IsMember(ctx, circle, user); err != nil || member {
		t.Errorf("IsMember = %v, %v; want false", member, err)
	}
	if ids, err := repo.ListCircleIDs(ctx, user); err != nil || len(ids) != 0 {
		t.Errorf("ListCircleIDs = %v, %v; want none", ids, err)
	}
	if _, err := repo.MembershipStartedAt(ctx, circle, user); err == nil {
		t.Error("MembershipStartedAt succeeded for closed user")
	}
}

// TestRepository_ActiveRoleInCircle_ArchivedCircle pins the archived predicate
// against real PostgreSQL: RoleInCircle keeps answering for a retained member
// of an archived circle (membership-only reads and moderation), while
// ActiveRoleInCircle answers "" so new-activity authorization fails closed
// (ADR-011).
func TestRepository_ActiveRoleInCircle_ArchivedCircle(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "active-role-teacher")
	outsider := seedIntegrationUser(t, repo, "active-role-outsider")
	circle := seedIntegrationCircle(t, repo, "Active Role Circle", teacher, "HLQ-ACTR1")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)

	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, circle); err != nil {
		t.Fatalf("archive circle: %v", err)
	}

	role, err := repo.RoleInCircle(ctx, circle, teacher)
	if err != nil || role != RoleTeacher {
		t.Fatalf("archived member RoleInCircle: got (%q, %v) want (%q, nil)", role, err, RoleTeacher)
	}
	role, err = repo.ActiveRoleInCircle(ctx, circle, teacher)
	if err != nil || role != "" {
		t.Fatalf("archived member ActiveRoleInCircle: got (%q, %v) want (\"\", nil)", role, err)
	}
	role, err = repo.ActiveRoleInCircle(ctx, circle, outsider)
	if err != nil || role != "" {
		t.Fatalf("non-member ActiveRoleInCircle: got (%q, %v) want (\"\", nil)", role, err)
	}
}

func TestCircleJoinAndArchiveNotificationsUseCommittedEligibleRecipients(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	_, file, _, ok := runtime.Caller(0)
	if !ok {
		t.Fatal("locate integration test")
	}
	migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", "000021_notification_system.up.sql"))
	if err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
		t.Fatalf("apply F-008 migration: %v", err)
	}
	notificationRepo := notifications.NewRepository(repo.pool)
	repo.SetNotificationRepository(notificationRepo)
	teacher := seedIntegrationUser(t, repo, "notification-teacher")
	student := seedIntegrationUser(t, repo, "notification-student")
	outsider := seedIntegrationUser(t, repo, "notification-outsider")
	formerMember := seedIntegrationUser(t, repo, "notification-former")
	circle := seedIntegrationCircle(t, repo, "Notification Circle", teacher, "HLQ-NOTI1")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	seedIntegrationMember(t, repo, circle, formerMember, RoleStudent)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, formerMember); err != nil {
		t.Fatalf("soft-delete former member: %v", err)
	}
	service := NewService(repo, nil)
	if _, err := service.JoinPublicCircle(ctx, student, circle); err != nil {
		t.Fatalf("join public circle: %v", err)
	}
	page, err := notificationRepo.List(ctx, teacher, nil, 10)
	if err != nil || len(page.Items) != 1 || page.Items[0].Type != notifications.EventStudentJoinedCircle {
		t.Fatalf("teacher join notifications = %+v, error=%v", page, err)
	}
	if page.UnreadCount != 1 {
		t.Fatalf("teacher join unread=%d, want 1", page.UnreadCount)
	}
	// The soft-deleted former member is not an eligible recipient at commit
	// time: the projection must exclude them from the join AND archive sets.
	formerPage, err := notificationRepo.List(ctx, formerMember, nil, 10)
	if err != nil || len(formerPage.Items) != 0 {
		t.Fatalf("former member notices after join = %+v, error=%v; want none", formerPage.Items, err)
	}
	if err := service.ArchiveCircle(ctx, teacher, circle); err != nil {
		t.Fatalf("archive circle: %v", err)
	}
	for _, userID := range []string{teacher, student} {
		page, err := notificationRepo.List(ctx, userID, nil, 10)
		if err != nil {
			t.Fatal(err)
		}
		want := map[notifications.EventType]bool{notifications.EventCircleArchived: false}
		if userID == teacher {
			want[notifications.EventStudentJoinedCircle] = false
		}
		for _, item := range page.Items {
			if _, exists := want[item.Type]; exists {
				want[item.Type] = item.SourceRef.ID.String() == circle
			}
		}
		for eventType, found := range want {
			if !found {
				t.Errorf("user %s missing %s notification: %+v", userID, eventType, page.Items)
			}
		}
	}
	// The soft-deleted former member is ineligible for the archive projection
	// as well: zero notices across both lifecycle events.
	formerPage, err = notificationRepo.List(ctx, formerMember, nil, 10)
	if err != nil || len(formerPage.Items) != 0 {
		t.Fatalf("former member notices after archive = %+v, error=%v; want none", formerPage.Items, err)
	}
	// Push-intent channel fact: history rows for push-enabled matrix rows
	// start as live dispatch intents awaiting a device.
	var pushState string
	if err := repo.pool.QueryRow(ctx, `
SELECT delivery_state FROM notifications
WHERE user_id = $1::uuid AND type = 'circle_archived'`, student).Scan(&pushState); err != nil {
		t.Fatal(err)
	}
	if pushState != "pending_no_device" {
		t.Fatalf("archived push intent state=%q, want pending_no_device", pushState)
	}
	page, err = notificationRepo.List(ctx, outsider, nil, 10)
	if err != nil || len(page.Items) != 0 {
		t.Fatalf("outsider received circle notices: %+v, error=%v", page, err)
	}
}

func TestRepository_ListCircleIDs_ReturnsMembershipSet(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	member := seedIntegrationUser(t, repo, "list-member")
	loner := seedIntegrationUser(t, repo, "list-loner")
	first := seedIntegrationCircle(t, repo, "First Circle", member, "HLQ-LST01")
	second := seedIntegrationCircle(t, repo, "Second Circle", member, "HLQ-LST02")
	seedIntegrationMember(t, repo, first, member, RoleStudent)
	seedIntegrationMember(t, repo, second, member, RoleSupervisor)

	ids, err := repo.ListCircleIDs(ctx, member)
	if err != nil {
		t.Fatalf("ListCircleIDs: %v", err)
	}
	sort.Strings(ids)
	want := []string{first, second}
	sort.Strings(want)
	if len(ids) != 2 || ids[0] != want[0] || ids[1] != want[1] {
		t.Fatalf("circle IDs: got %v want %v", ids, want)
	}

	ids, err = repo.ListCircleIDs(ctx, loner)
	if err != nil {
		t.Fatalf("ListCircleIDs for non-member: %v", err)
	}
	if ids == nil || len(ids) != 0 {
		t.Fatalf("non-member circle IDs: got %v want empty non-nil slice", ids)
	}
}

func TestRepository_UpdateCircle_PersistsSettings(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "update-teacher")
	circle := seedIntegrationCircle(t, repo, "Update Circle", teacher, "HLQ-UPD01")
	description := "evening circle"
	rules := "mutual respect"

	updated, err := repo.UpdateCircle(ctx, circle, "Renamed Circle", CircleSettings{
		Description: &description, Rules: &rules, MaxCapacity: 40, IsPrivate: true,
		GenderRestriction: "female", Language: "en", GradingPolicy: "optional",
	})
	if err != nil {
		t.Fatalf("UpdateCircle: %v", err)
	}
	if updated.Name != "Renamed Circle" || updated.MaxCapacity != 40 || !updated.IsPrivate ||
		updated.GenderRestriction != "female" || updated.Language != "en" || updated.GradingPolicy != "optional" {
		t.Fatalf("returned projection not updated: %+v", updated)
	}
	if updated.Description == nil || *updated.Description != description {
		t.Fatalf("description: got %v want %q", updated.Description, description)
	}
	if updated.InviteCode != "HLQ-UPD01" {
		t.Fatalf("update must not rotate invite code: got %q", updated.InviteCode)
	}

	reread, err := repo.FindCircleByID(ctx, circle)
	if err != nil {
		t.Fatalf("FindCircleByID: %v", err)
	}
	if reread.Name != "Renamed Circle" || reread.MaxCapacity != 40 || !reread.IsPrivate {
		t.Fatalf("settings not persisted: %+v", reread)
	}
}

func TestRepository_RefreshInviteCode_ReplacesOnlyActiveCode(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "refresh-teacher")
	circle := seedIntegrationCircle(t, repo, "Refresh Circle", teacher, "HLQ-OLD01")

	if err := repo.RefreshInviteCode(ctx, circle, "HLQ-NEW09"); err != nil {
		t.Fatalf("RefreshInviteCode: %v", err)
	}
	if found, err := repo.FindCircleByInviteCode(ctx, "HLQ-NEW09"); err != nil || found.ID != circle {
		t.Fatalf("new code lookup: got (%q, %v)", found.ID, err)
	}
	if _, err := repo.FindCircleByInviteCode(ctx, "HLQ-OLD01"); err != ErrCircleNotFound {
		t.Fatalf("old code must stop resolving: got %v want %v", err, ErrCircleNotFound)
	}
}

func TestRepository_RemoveMember_DeletesOnlyTargetMembership(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "remove-teacher")
	leaver := seedIntegrationUser(t, repo, "remove-leaver")
	circle := seedIntegrationCircle(t, repo, "Remove Circle", teacher, "HLQ-RMV01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	seedIntegrationMember(t, repo, circle, leaver, RoleStudent)

	if err := repo.RemoveMember(ctx, circle, leaver); err != nil {
		t.Fatalf("RemoveMember: %v", err)
	}

	if role, err := repo.RoleInCircle(ctx, circle, leaver); err != nil || role != "" {
		t.Fatalf("removed member still resolves: got (%q, %v)", role, err)
	}
	members, err := repo.ListMembers(ctx, circle)
	if err != nil {
		t.Fatalf("ListMembers: %v", err)
	}
	if len(members) != 1 || members[0].UserID != teacher {
		t.Fatalf("remaining members: got %+v want only teacher", members)
	}
}

func TestRepository_ArchiveCircle_PreservesMembershipHistory(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "archive-teacher")
	student := seedIntegrationUser(t, repo, "archive-student")
	circle := seedIntegrationCircle(t, repo, "Archive Circle", teacher, "HLQ-ARC01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	seedIntegrationMember(t, repo, circle, student, RoleStudent)

	if err := repo.ArchiveCircle(ctx, circle); err != nil {
		t.Fatalf("ArchiveCircle: %v", err)
	}

	archived, err := repo.FindCircleByID(ctx, circle)
	if err != nil {
		t.Fatalf("FindCircleByID: %v", err)
	}
	if !archived.IsArchived {
		t.Fatal("circle must be flagged archived")
	}
	if role, err := repo.RoleInCircle(ctx, circle, student); err != nil || role != RoleStudent {
		t.Fatalf("archive must retain membership history: got (%q, %v)", role, err)
	}
}

func TestRepository_SearchUsers_MatchesDisplayName(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	karim := seedIntegrationUser(t, repo, "search-karim")
	sara := seedIntegrationUser(t, repo, "search-sara")
	omar := seedIntegrationUser(t, repo, "search-omar")
	seedIntegrationProfile(t, repo, karim, strPtr("Karim Teacher"), nil)
	seedIntegrationProfile(t, repo, sara, strPtr("Sara Reciter"), nil)
	// Omar has no display name; search must fall back to full_name.
	seedIntegrationProfile(t, repo, omar, nil, strPtr("Omar Fallback"))

	users, err := repo.SearchUsers(ctx, "kar", 20)
	if err != nil {
		t.Fatalf("SearchUsers: %v", err)
	}
	if len(users) != 1 || users[0].ID != karim || users[0].DisplayName != "Karim Teacher" {
		t.Fatalf("display-name match: got %+v", users)
	}

	users, err = repo.SearchUsers(ctx, "omar fall", 20)
	if err != nil {
		t.Fatalf("SearchUsers fallback: %v", err)
	}
	if len(users) != 1 || users[0].ID != omar || users[0].DisplayName != "Omar Fallback" {
		t.Fatalf("full_name fallback match: got %+v", users)
	}

	users, err = repo.SearchUsers(ctx, "zzz-no-match", 20)
	if err != nil {
		t.Fatalf("SearchUsers no match: %v", err)
	}
	if len(users) != 0 {
		t.Fatalf("expected no matches, got %+v", users)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at = NOW(), firebase_uid = NULL, email = NULL WHERE id = $1::uuid`, omar); err != nil {
		t.Fatalf("tombstone fallback-search user: %v", err)
	}
	users, err = repo.SearchUsers(ctx, "omar fall", 20)
	if err != nil || len(users) != 0 {
		t.Fatalf("tombstoned user still searchable: got %+v, err=%v", users, err)
	}
}

func TestRepository_CircleExists_ReportsRowPresence(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "exists-teacher")
	circle := seedIntegrationCircle(t, repo, "Exists Circle", teacher, "HLQ-EXS01")

	if exists, err := repo.CircleExists(ctx, circle); err != nil || !exists {
		t.Fatalf("existing circle: got (%v, %v) want (true, nil)", exists, err)
	}
	if exists, err := repo.CircleExists(ctx, uuid.NewString()); err != nil || exists {
		t.Fatalf("unknown circle: got (%v, %v) want (false, nil)", exists, err)
	}
}

func TestRepository_UpdateMemberRole_PersistsChange(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "promote-teacher")
	student := seedIntegrationUser(t, repo, "promote-student")
	circle := seedIntegrationCircle(t, repo, "Promote Circle", teacher, "HLQ-PRM01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	seedIntegrationMember(t, repo, circle, student, RoleStudent)

	if err := repo.UpdateMemberRole(ctx, circle, student, RoleSupervisor); err != nil {
		t.Fatalf("UpdateMemberRole: %v", err)
	}
	if role, err := repo.RoleInCircle(ctx, circle, student); err != nil || role != RoleSupervisor {
		t.Fatalf("role after update: got (%q, %v) want (%q, nil)", role, err, RoleSupervisor)
	}
}

func TestRepository_CancelledContext_WrapsOperationContext(t *testing.T) {
	repo := newIntegrationRepository(t)
	circle := seedIntegrationCircle(t, repo, "Cancel Circle", seedIntegrationUser(t, repo, "cancel-user"), "HLQ-CCL01")

	cases := []struct {
		name       string
		run        func(context.Context) error
		wantPrefix string
	}{
		{
			name: "role in circle",
			run: func(ctx context.Context) error {
				_, err := repo.RoleInCircle(ctx, circle, uuid.NewString())
				return err
			},
			wantPrefix: "read circle role",
		},
		{
			name:       "list circle ids",
			run:        func(ctx context.Context) error { _, err := repo.ListCircleIDs(ctx, uuid.NewString()); return err },
			wantPrefix: "list user circles",
		},
		{
			name: "update circle",
			run: func(ctx context.Context) error {
				_, err := repo.UpdateCircle(ctx, circle, "X", CircleSettings{MaxCapacity: 10})
				return err
			},
			wantPrefix: "find circle",
		},
		{
			name:       "refresh invite code",
			run:        func(ctx context.Context) error { return repo.RefreshInviteCode(ctx, circle, "HLQ-CCL02") },
			wantPrefix: "refresh invite code",
		},
		{
			name:       "remove member",
			run:        func(ctx context.Context) error { return repo.RemoveMember(ctx, circle, uuid.NewString()) },
			wantPrefix: "remove circle member",
		},
		{
			name:       "archive circle",
			run:        func(ctx context.Context) error { return repo.ArchiveCircle(ctx, circle) },
			wantPrefix: "archive circle",
		},
		{
			name:       "search users",
			run:        func(ctx context.Context) error { _, err := repo.SearchUsers(ctx, "kar", 20); return err },
			wantPrefix: "search users",
		},
		{
			name:       "circle exists",
			run:        func(ctx context.Context) error { _, err := repo.CircleExists(ctx, circle); return err },
			wantPrefix: "check circle existence",
		},
		{
			name: "update member role",
			run: func(ctx context.Context) error {
				return repo.UpdateMemberRole(ctx, circle, uuid.NewString(), RoleStudent)
			},
			wantPrefix: "update circle member role",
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

func TestInvitationNotificationTransactionAndEligibility(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	_, file, _, _ := runtime.Caller(0)
	for _, name := range []string{"000021_notification_system.up.sql", "000022_circle_invitations.up.sql"} {
		migration, err := os.ReadFile(filepath.Join(filepath.Dir(file), "..", "..", "migrations", name))
		if err != nil {
			t.Fatal(err)
		}
		if _, err := repo.pool.Exec(ctx, string(migration)); err != nil {
			t.Fatal(err)
		}
	}
	repo.SetNotificationRepository(notifications.NewRepository(repo.pool))
	teacher := seedIntegrationUser(t, repo, "invite-notice-teacher")
	recipient := seedIntegrationUser(t, repo, "invite-notice-recipient")
	outsider := seedIntegrationUser(t, repo, "invite-notice-outsider")
	circle := seedIntegrationCircle(t, repo, "Invitation", teacher, "HLQ-INV01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	service := NewService(repo, nil)
	request := CreateCircleInvitationRequest{RecipientUserID: recipient, Role: RoleStudent}
	invitation, err := service.CreateCircleInvitation(ctx, teacher, circle, request)
	if err != nil {
		t.Fatal(err)
	}
	intent := notifications.DispatchIntent{Type: notifications.EventCircleInvitation, UserID: uuid.MustParse(recipient), SourceRef: notifications.SourceRef{Type: notifications.SourceInvitation, ID: uuid.MustParse(invitation.ID)}}
	check := func(want bool) {
		t.Helper()
		got, err := repo.InvitationEligibilityRecheck(ctx, intent)
		if err != nil || got != want {
			t.Fatalf("eligible=%v err=%v want=%v", got, err, want)
		}
	}
	check(true)
	var count int
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE type='circle_invitation' AND user_id=$1 AND source_ref_id=$2 AND delivery_state='pending_no_device'`, recipient, invitation.ID).Scan(&count); err != nil || count != 1 {
		t.Fatalf("recipient push intents=%d err=%v", count, err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE type='circle_invitation' AND user_id=$1`, outsider).Scan(&count); err != nil || count != 0 {
		t.Fatalf("outsider notices=%d err=%v", count, err)
	}
	if err := repo.WithinTransaction(ctx, func(tx Store) error { return tx.(*Repository).ProjectCircleInvitation(ctx, invitation) }); err != nil {
		t.Fatal(err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM notifications WHERE type='circle_invitation' AND source_ref_id=$1`, invitation.ID).Scan(&count); err != nil || count != 1 {
		t.Fatalf("deduplicated notices=%d err=%v", count, err)
	}
	intent.UserID = uuid.MustParse(outsider)
	check(false)
	intent.UserID = uuid.MustParse(recipient)
	if _, err := repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1 AND user_id=$2`, circle, teacher); err != nil {
		t.Fatal(err)
	}
	check(false)
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	check(true)
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_invitations SET role='teacher' WHERE id=$1`, invitation.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_members SET role='student' WHERE circle_id=$1 AND user_id=$2`, circle, teacher); err != nil {
		t.Fatal(err)
	}
	check(false)
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_members SET role='teacher' WHERE circle_id=$1 AND user_id=$2`, circle, teacher); err != nil {
		t.Fatal(err)
	}
	check(true)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=now() WHERE id=$1`, teacher); err != nil {
		t.Fatal(err)
	}
	check(false)
	if _, err := repo.pool.Exec(ctx, `UPDATE users SET deleted_at=NULL WHERE id=$1`, teacher); err != nil {
		t.Fatal(err)
	}
	check(true)
	for _, state := range []string{"revoked", "superseded", "accepted"} {
		if _, err := repo.pool.Exec(ctx, `UPDATE circle_invitations SET state=$2, resolved_at=now() WHERE id=$1`, invitation.ID, state); err != nil {
			t.Fatal(err)
		}
		check(false)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_invitations SET state='pending', resolved_at=NULL WHERE id=$1`, invitation.ID); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived=true WHERE id=$1`, circle); err != nil {
		t.Fatal(err)
	}
	check(false)
	if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived=false WHERE id=$1`, circle); err != nil {
		t.Fatal(err)
	}
	if _, err := repo.pool.Exec(ctx, `CREATE FUNCTION reject_invitation_notice() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RAISE EXCEPTION 'projection failed'; END $$; CREATE TRIGGER reject_invitation_notice BEFORE INSERT ON notifications FOR EACH ROW EXECUTE FUNCTION reject_invitation_notice()`); err != nil {
		t.Fatal(err)
	}
	if _, err := service.CreateCircleInvitation(ctx, teacher, circle, request); err == nil {
		t.Fatal("expected projection failure")
	}
	var state string
	if err := repo.pool.QueryRow(ctx, `SELECT state FROM circle_invitations WHERE id=$1`, invitation.ID).Scan(&state); err != nil || state != "pending" {
		t.Fatalf("prior state=%s err=%v", state, err)
	}
	if err := repo.pool.QueryRow(ctx, `SELECT count(*) FROM circle_invitations WHERE circle_id=$1`, circle).Scan(&count); err != nil || count != 1 {
		t.Fatalf("invitations after rollback=%d err=%v", count, err)
	}
}

func TestStudentJoinedCircleNotificationEligibility(t *testing.T) {
	repo := newIntegrationRepository(t)
	ctx := context.Background()
	teacher := seedIntegrationUser(t, repo, "join-eligible-teacher")
	circle := seedIntegrationCircle(t, repo, "Join eligibility", teacher, "HLQ-JEL01")
	seedIntegrationMember(t, repo, circle, teacher, RoleTeacher)
	intent := notifications.DispatchIntent{Type: notifications.EventStudentJoinedCircle, UserID: uuid.MustParse(teacher), SourceRef: notifications.SourceRef{Type: notifications.SourceCircle, ID: uuid.MustParse(circle)}}
	check := func(want bool) {
		t.Helper()
		got, err := repo.StudentJoinedCircleEligibilityRecheck(ctx, intent)
		if err != nil || got != want {
			t.Fatalf("eligible=%v err=%v want=%v", got, err, want)
		}
	}
	check(true)
	for _, archived := range []bool{true, false} {
		if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived=$2 WHERE id=$1`, circle, archived); err != nil {
			t.Fatal(err)
		}
		check(!archived)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_members SET role='student' WHERE circle_id=$1 AND user_id=$2`, circle, teacher); err != nil {
		t.Fatal(err)
	}
	check(false)
	if _, err := repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id=$1 AND user_id=$2`, circle, teacher); err != nil {
		t.Fatal(err)
	}
	check(false)
	canceled, cancel := context.WithCancel(ctx)
	cancel()
	if ok, err := repo.StudentJoinedCircleEligibilityRecheck(canceled, intent); err == nil || ok {
		t.Fatalf("canceled query eligible=%v err=%v", ok, err)
	}
}
