//go:build integration

package integration

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

func (e *circleRoleEnv) leaveCircle(t *testing.T, actor, circleID string) (int, string) {
	t.Helper()
	resp := e.joinCircle(t, actor, "/circles/"+circleID+"/leave", "")
	return resp.Code, resp.Body.String()
}

func (e *circleRoleEnv) count(t *testing.T, sql string, args ...any) int {
	t.Helper()
	var n int
	if err := e.pool.QueryRow(context.Background(), sql, args...).Scan(&n); err != nil {
		t.Fatalf("count %s: %v", sql, err)
	}
	return n
}

func TestCircleLeave_StudentLeavesAndHistoryIsKept(t *testing.T) {
	env := setupCircleRoleEnv(t)
	ctx := context.Background()
	circle := env.createCircle(t, "creator", `{"name":"Leave History"}`)
	student := env.userIDs["student"]
	if err := env.svc.AddStudentMember(ctx, circle.ID, student); err != nil {
		t.Fatalf("add student: %v", err)
	}
	var sessionID string
	if err := env.pool.QueryRow(ctx, `INSERT INTO sessions (circle_id, created_by, status, actual_start, actual_end)
		VALUES ($1::uuid, $2::uuid, 'ended', NOW() - INTERVAL '1 hour', NOW()) RETURNING id::text`,
		circle.ID, env.userIDs["creator"]).Scan(&sessionID); err != nil {
		t.Fatalf("seed session: %v", err)
	}
	if _, err := env.pool.Exec(ctx, `INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		VALUES ($1::uuid, $2::uuid, 'start_snapshot', 'present', 'present', NOW())`, sessionID, student); err != nil {
		t.Fatalf("seed attendance: %v", err)
	}
	var roundID string
	if err := env.pool.QueryRow(ctx, `INSERT INTO recitation_queue (session_id, round_number, round_type, surah_id, from_ayah, to_ayah, grading_required, lifecycle, created_by)
		VALUES ($1::uuid, 1, 'revision', 1, 1, 7, TRUE, 'finalized', $2::uuid) RETURNING id::text`,
		sessionID, env.userIDs["creator"]).Scan(&roundID); err != nil {
		t.Fatalf("seed round: %v", err)
	}
	if _, err := env.pool.Exec(ctx, `INSERT INTO recitation_queue_entries (queue_id, student_id, position, status, grade, completed_at, resolved_by)
		VALUES ($1::uuid, $2::uuid, 1, 'completed', 'good', NOW(), $3::uuid)`, roundID, student, env.userIDs["creator"]); err != nil {
		t.Fatalf("seed recitation: %v", err)
	}

	if code, body := env.leaveCircle(t, "student", circle.ID); code != http.StatusNoContent {
		t.Fatalf("student leave: got %d body=%s", code, body)
	}
	if n := env.count(t, `SELECT COUNT(*) FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circle.ID, student); n != 0 {
		t.Fatalf("student still a member after leaving")
	}
	if n := env.count(t, `SELECT COUNT(*) FROM session_attendance WHERE user_id = $1::uuid`, student); n != 1 {
		t.Fatalf("attendance rows after leaving: got %d want 1", n)
	}
	if n := env.count(t, `SELECT COUNT(*) FROM recitation_queue_entries WHERE student_id = $1::uuid`, student); n != 1 {
		t.Fatalf("recitation rows after leaving: got %d want 1", n)
	}
	if code, body := env.leaveCircle(t, "student", circle.ID); code != http.StatusForbidden {
		t.Fatalf("leaving again: got %d want 403 body=%s", code, body)
	}
	if resp := env.joinCircle(t, "student", "/circles/"+circle.ID+"/join", ""); resp.Code != http.StatusCreated {
		t.Fatalf("rejoin after leaving: got %d body=%s", resp.Code, resp.Body.String())
	}
}

func TestCircleLeave_OwnerIsRefusedAndOtherTeacherLeaves(t *testing.T) {
	env := setupCircleRoleEnv(t)
	ctx := context.Background()
	circle := env.createCircle(t, "creator", `{"name":"Leave Teacher"}`)

	code, body := env.leaveCircle(t, "creator", circle.ID)
	if code != http.StatusConflict || !strings.Contains(body, httpconst.ErrorCodeCircleOwnerLeave) {
		t.Fatalf("owner leave: got %d body=%s", code, body)
	}

	invitation, err := env.svc.CreateCircleInvitation(ctx, env.userIDs["creator"], circle.ID,
		rbac.CreateCircleInvitationRequest{RecipientUserID: env.userIDs["outsider"], Role: rbac.RoleTeacher})
	if err != nil {
		t.Fatalf("invite teacher: %v", err)
	}
	if _, err := env.svc.AcceptCircleInvitation(ctx, env.userIDs["outsider"], invitation.ID); err != nil {
		t.Fatalf("accept teacher invitation: %v", err)
	}
	code, body = env.leaveCircle(t, "creator", circle.ID)
	if code != http.StatusConflict || !strings.Contains(body, httpconst.ErrorCodeCircleOwnerLeave) {
		t.Fatalf("owner leave with another teacher: got %d body=%s", code, body)
	}
	if n := env.count(t, `SELECT COUNT(*) FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid`, circle.ID, env.userIDs["creator"]); n != 1 {
		t.Fatal("a refused owner leave removed the owner")
	}

	if code, body := env.leaveCircle(t, "outsider", circle.ID); code != http.StatusNoContent {
		t.Fatalf("non-owner teacher leave: got %d body=%s", code, body)
	}
	found, err := env.repo.FindCircleByID(ctx, circle.ID)
	if err != nil {
		t.Fatalf("find circle: %v", err)
	}
	if found.TeacherID != env.userIDs["creator"] {
		t.Fatalf("owner after a non-owner leaves: got %s want the creator", found.TeacherID)
	}
	if n := env.count(t, `SELECT COUNT(*) FROM circle_staff_periods WHERE circle_id = $1::uuid AND user_id = $2::uuid AND ended_at IS NOT NULL`,
		circle.ID, env.userIDs["outsider"]); n != 1 {
		t.Fatalf("closed staff periods for the leaving teacher: got %d want 1", n)
	}
}

func TestCircleOwner_CannotBeDemotedOrRemoved(t *testing.T) {
	env := setupCircleRoleEnv(t)
	ctx := context.Background()
	circle := env.createCircle(t, "creator", `{"name":"Owner Guard"}`)
	acceptCircleTeacher(t, env, circle.ID, "creator", "teacher_a")
	owner := env.userIDs["creator"]

	resp := env.putRole(t, "teacher_a", circle.ID, owner, rbac.RoleSupervisor)
	if resp.Code != http.StatusConflict || !strings.Contains(resp.Body.String(), httpconst.ErrorCodeCircleOwnerProtected) {
		t.Fatalf("demote owner: got %d body=%s", resp.Code, resp.Body.String())
	}
	if err := env.svc.RemoveMember(ctx, env.userIDs["teacher_a"], circle.ID, owner); !errors.Is(err, rbac.ErrOwnerProtected) {
		t.Fatalf("remove owner: got %v want ErrOwnerProtected", err)
	}
	found, err := env.repo.FindCircleByID(ctx, circle.ID)
	if err != nil {
		t.Fatalf("find circle: %v", err)
	}
	if found.TeacherID != owner {
		t.Fatalf("owner after refused changes: got %s want the creator", found.TeacherID)
	}
	if n := env.count(t, `SELECT COUNT(*) FROM circle_members WHERE circle_id = $1::uuid AND user_id = $2::uuid AND role = 'teacher'`, circle.ID, owner); n != 1 {
		t.Fatal("the owner lost the teacher role")
	}

	acceptCircleTeacher(t, env, circle.ID, "creator", "teacher_b")
	if found, _ := env.repo.FindCircleByID(ctx, circle.ID); found.TeacherID != owner {
		t.Fatalf("accepting a teacher invitation moved ownership to %s", found.TeacherID)
	}
}

func TestCircleCreate_RefusedAtTheMembershipLimit(t *testing.T) {
	env := setupCircleRoleEnv(t)
	for i := 0; i < 10; i++ {
		env.createCircle(t, "creator2", fmt.Sprintf(`{"name":"Limit %d"}`, i))
	}
	resp := doJSONRequest(t, env.mux, http.MethodPost, "/circles", `{"name":"Eleventh"}`, map[string]string{
		httpconst.HeaderAuthorization: env.tokens["creator2"],
		httpconst.HeaderSessionID:     env.sessions["creator2"],
		httpconst.HeaderContentType:   httpconst.ContentTypeApplicationJSON,
	})
	if resp.Code != http.StatusConflict {
		t.Fatalf("eleventh circle: got %d body=%s", resp.Code, resp.Body.String())
	}
	if n := env.count(t, `SELECT COUNT(*) FROM circles WHERE teacher_id = $1::uuid`, env.userIDs["creator2"]); n != 10 {
		t.Fatalf("circles owned after the refusal: got %d want 10", n)
	}

	resp = doJSONRequest(t, env.mux, http.MethodPost, "/circles",
		fmt.Sprintf(`{"name":"Backup Full","backup_supervisor_user_id":%q}`, env.userIDs["creator2"]), map[string]string{
			httpconst.HeaderAuthorization: env.tokens["creator"],
			httpconst.HeaderSessionID:     env.sessions["creator"],
			httpconst.HeaderContentType:   httpconst.ContentTypeApplicationJSON,
		})
	if resp.Code != http.StatusConflict {
		t.Fatalf("circle with a full backup supervisor: got %d body=%s", resp.Code, resp.Body.String())
	}
}
