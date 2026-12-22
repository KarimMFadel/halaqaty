package rbac

import (
	"context"
	"errors"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

// The profile gate (ADR-040): a person who has not finished the profile and
// date of birth cannot become a circle member, so cannot reach circle chat,
// direct messages or live sessions, which all require membership.

func TestProfileGate_CreateCircleRefusesIncompleteCreator(t *testing.T) {
	store := newStubStore()
	store.incompleteProfiles = map[string]bool{unitCreatorID: true}
	svc := NewService(store, nil)

	_, err := svc.CreateCircle(context.Background(), unitCreatorID, CreateCircleRequest{Name: "Circle"})
	if !errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want %v", err, ErrProfileIncomplete)
	}
	if len(store.circles) != 0 {
		t.Fatalf("circle created despite incomplete profile: %+v", store.circles)
	}
}

func TestProfileGate_CreateCircleTreatsIncompleteBackupAsUnknown(t *testing.T) {
	store := newStubStore()
	store.incompleteProfiles = map[string]bool{unitSupervisorID: true}
	svc := NewService(store, nil)

	_, err := svc.CreateCircle(context.Background(), unitCreatorID, CreateCircleRequest{
		Name:                   "Circle",
		BackupSupervisorUserID: strPtr(unitSupervisorID),
	})
	var validation *ValidationError
	if !errors.As(err, &validation) {
		t.Fatalf("error: got %v want a validation error", err)
	}
	if got := validation.Fields[httpconst.FieldBackupSupervisor]; got != httpconst.ErrorMessageCircleAssigneeUnknown {
		t.Fatalf("backup supervisor field: got %q want %q", got, httpconst.ErrorMessageCircleAssigneeUnknown)
	}
	if len(store.circles) != 0 {
		t.Fatalf("circle created with an incomplete backup supervisor: %+v", store.circles)
	}
}

func TestProfileGate_JoinByCodeRefusesIncompleteProfile(t *testing.T) {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", InviteCode: "HLQ-7X2K"}
	store.incompleteProfiles = map[string]bool{unitStudentID: true}
	svc := NewService(store, nil)

	_, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if !errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want %v", err, ErrProfileIncomplete)
	}
	if _, ok := store.members[unitCircleID][unitStudentID]; ok {
		t.Fatal("membership added despite incomplete profile")
	}
}

func TestProfileGate_JoinPublicCircleRefusesIncompleteProfile(t *testing.T) {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle"}
	store.incompleteProfiles = map[string]bool{unitStudentID: true}
	svc := NewService(store, nil)

	_, err := svc.JoinPublicCircle(context.Background(), unitStudentID, unitCircleID)
	if !errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want %v", err, ErrProfileIncomplete)
	}
	if _, ok := store.members[unitCircleID][unitStudentID]; ok {
		t.Fatal("membership added despite incomplete profile")
	}
}

func TestProfileGate_AcceptInvitationRefusesIncompleteProfile(t *testing.T) {
	store, svc := invitationService()
	invitation, err := svc.CreateCircleInvitation(context.Background(), unitCreatorID, unitCircleID, CreateCircleInvitationRequest{
		RecipientUserID: unitTeacherBID, Role: RoleStudent,
	})
	if err != nil {
		t.Fatalf("create invitation: %v", err)
	}
	store.incompleteProfiles = map[string]bool{unitTeacherBID: true}

	_, err = svc.AcceptCircleInvitation(context.Background(), unitTeacherBID, invitation.ID)
	if !errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want %v", err, ErrProfileIncomplete)
	}
	if _, ok := store.members[unitCircleID][unitTeacherBID]; ok {
		t.Fatal("membership added despite incomplete profile")
	}
	if got := store.invitations[invitation.ID].State; got != "pending" {
		t.Fatalf("invitation state: got %q want pending", got)
	}
}

func TestProfileGate_AddStudentMemberRefusesIncompleteProfile(t *testing.T) {
	store, svc := assignRoleSetup()
	delete(store.members[unitCircleID], unitStudentID)
	store.incompleteProfiles = map[string]bool{unitStudentID: true}

	err := svc.AddStudentMember(context.Background(), unitCircleID, unitStudentID)
	if !errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want %v", err, ErrProfileIncomplete)
	}
}

func TestProfileGate_StoreErrorIsWrappedNotTreatedAsComplete(t *testing.T) {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", InviteCode: "HLQ-7X2K"}
	storeErr := errors.New("database unavailable")
	store.profileErr = storeErr
	svc := NewService(store, nil)

	_, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if !errors.Is(err, storeErr) || errors.Is(err, ErrProfileIncomplete) {
		t.Fatalf("error: got %v want the wrapped store error", err)
	}
	if _, ok := store.members[unitCircleID][unitStudentID]; ok {
		t.Fatal("membership added although the profile check failed")
	}
}

func TestProfileGate_HandlerAnswers403ProfileIncomplete(t *testing.T) {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", InviteCode: "HLQ-7X2K"}
	store.incompleteProfiles = map[string]bool{unitStudentID: true}
	handler := NewHandler(NewService(store, nil))

	req := withUserPrincipal(newHandlerRequest(http.MethodPost, "/circles/join", `{"invite_code":"HLQ-7X2K"}`), unitStudentID)
	rec := httptest.NewRecorder()
	handler.JoinCircle(rec, req)

	if rec.Code != http.StatusForbidden {
		t.Fatalf("status: got %d want %d, body %s", rec.Code, http.StatusForbidden, rec.Body.String())
	}
	env := decodeErrorEnvelope(t, rec)
	if env.Error.Code != httpconst.ErrorCodeProfileIncomplete {
		t.Fatalf("error code: got %q want %q", env.Error.Code, httpconst.ErrorCodeProfileIncomplete)
	}
	if env.Error.Message != httpconst.ErrorMessageProfileIncomplete {
		t.Fatalf("error message: got %q want %q", env.Error.Message, httpconst.ErrorMessageProfileIncomplete)
	}
}
