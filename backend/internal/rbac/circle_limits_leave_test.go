package rbac

import (
	"context"
	"errors"
	"fmt"
	"testing"
)

// joinOtherCircles fills the stub store with n active circles the user belongs to.
func joinOtherCircles(store *stubStore, userID string, n int) {
	for i := 0; i < n; i++ {
		id := fmt.Sprintf("aaaaaaaa-aaaa-aaaa-aaaa-%012d", i)
		store.circles[id] = Circle{ID: id, Name: "Other"}
		store.members[id] = map[string]string{userID: RoleStudent}
	}
}

func limitTestStore(otherCircles int) *stubStore {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", InviteCode: "HLQ-7X2K", MaxCapacity: 30}
	store.members[unitCircleID] = map[string]string{unitTeacherAID: RoleTeacher}
	joinOtherCircles(store, unitStudentID, otherCircles)
	return store
}

func TestMembershipLimit_AllowsTenCircles(t *testing.T) {
	joins := map[string]func(*Service) error{
		"invite code": func(svc *Service) error {
			_, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
			return err
		},
		"public circle": func(svc *Service) error {
			_, err := svc.JoinPublicCircle(context.Background(), unitStudentID, unitCircleID)
			return err
		},
		"add student": func(svc *Service) error {
			return svc.AddStudentMember(context.Background(), unitCircleID, unitStudentID)
		},
	}
	for name, join := range joins {
		t.Run(name+" tenth circle joins", func(t *testing.T) {
			store := limitTestStore(maxActiveMemberships - 1)
			if err := join(NewService(store, nil)); err != nil {
				t.Fatalf("joining the tenth circle: %v", err)
			}
		})
		t.Run(name+" eleventh circle refused", func(t *testing.T) {
			store := limitTestStore(maxActiveMemberships)
			if err := join(NewService(store, nil)); !errors.Is(err, ErrCircleLimit) {
				t.Fatalf("joining the eleventh circle: got %v want ErrCircleLimit", err)
			}
		})
	}
	if maxActiveMemberships != 10 {
		t.Fatalf("membership limit: got %d want 10", maxActiveMemberships)
	}
}

func TestMembershipLimit_InvitationAcceptanceUsesTheSameLimit(t *testing.T) {
	for _, tc := range []struct {
		others  int
		wantErr error
	}{{maxActiveMemberships - 1, nil}, {maxActiveMemberships, ErrCircleLimit}} {
		store := limitTestStore(tc.others)
		svc := NewService(store, nil)
		invitation, err := svc.CreateCircleInvitation(context.Background(), unitTeacherAID, unitCircleID,
			CreateCircleInvitationRequest{RecipientUserID: unitStudentID, Role: RoleStudent})
		if err != nil {
			t.Fatalf("CreateCircleInvitation: %v", err)
		}
		_, err = svc.AcceptCircleInvitation(context.Background(), unitStudentID, invitation.ID)
		if !errors.Is(err, tc.wantErr) {
			t.Fatalf("accept with %d other circles: got %v want %v", tc.others, err, tc.wantErr)
		}
	}
}

func TestCircleCapacity_DefaultsAndCapsAtThirty(t *testing.T) {
	settings, fields := normalizeCircleSettings(CreateCircleRequest{})
	if len(fields) != 0 || settings.MaxCapacity != 30 {
		t.Fatalf("default capacity: got %d fields=%v want 30", settings.MaxCapacity, fields)
	}
	for capacity, valid := range map[int]bool{1: false, 2: true, 30: true, 31: false, 50: false, 200: false} {
		_, fields := normalizeCircleSettings(CreateCircleRequest{MaxCapacity: capacity})
		_, invalid := fields["max_capacity"]
		if invalid == valid {
			t.Errorf("capacity %d: valid=%v, fields=%v", capacity, valid, fields)
		}
	}
}

func TestCircleCapacity_UpdateAboveThirtyIsRefused(t *testing.T) {
	store := limitTestStore(0)
	capacity := 31
	_, err := NewService(store, nil).UpdateCircle(context.Background(), unitTeacherAID, unitCircleID, UpdateCircleRequest{MaxCapacity: &capacity})
	var validation *ValidationError
	if !errors.As(err, &validation) || validation.Fields["max_capacity"] == "" {
		t.Fatalf("update to 31: got %v want a max_capacity validation error", err)
	}
}

func TestCircleCapacity_UnsetCapacityMeansThirty(t *testing.T) {
	store := limitTestStore(0)
	circle := store.circles[unitCircleID]
	circle.MaxCapacity = 0
	store.circles[unitCircleID] = circle
	for i := 0; i < 30; i++ {
		store.members[unitCircleID][fmt.Sprintf("bbbbbbbb-bbbb-bbbb-bbbb-%012d", i)] = RoleStudent
	}
	_, err := NewService(store, nil).JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if !errors.Is(err, ErrCircleFull) {
		t.Fatalf("join with 30 students and no stored capacity: got %v want ErrCircleFull", err)
	}
}

func leaveTestStore(members map[string]string) *stubStore {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", TeacherID: unitTeacherAID}
	store.members[unitCircleID] = members
	return store
}

func TestLeaveCircle_StudentAndSupervisorLeave(t *testing.T) {
	for _, leaver := range []string{unitStudentID, unitSupervisorID} {
		store := leaveTestStore(map[string]string{
			unitTeacherAID: RoleTeacher, unitSupervisorID: RoleSupervisor, unitStudentID: RoleStudent,
		})
		if err := NewService(store, nil).LeaveCircle(context.Background(), leaver, unitCircleID); err != nil {
			t.Fatalf("LeaveCircle(%s): %v", leaver, err)
		}
		if _, still := store.members[unitCircleID][leaver]; still {
			t.Fatalf("%s is still a member after leaving", leaver)
		}
		if store.circles[unitCircleID].TeacherID != unitTeacherAID {
			t.Fatal("a non-teacher leaving must not change the owner")
		}
	}
}

func TestLeaveCircle_OwnerIsRefused(t *testing.T) {
	for name, members := range map[string]map[string]string{
		"alone":                    {unitTeacherAID: RoleTeacher, unitSupervisorID: RoleSupervisor, unitStudentID: RoleStudent},
		"another teacher accepted": {unitTeacherAID: RoleTeacher, unitTeacherBID: RoleTeacher, unitStudentID: RoleStudent},
	} {
		t.Run(name, func(t *testing.T) {
			store := leaveTestStore(members)
			err := NewService(store, nil).LeaveCircle(context.Background(), unitTeacherAID, unitCircleID)
			if !errors.Is(err, ErrOwnerLeave) {
				t.Fatalf("owner leaving: got %v want ErrOwnerLeave", err)
			}
			if store.members[unitCircleID][unitTeacherAID] != RoleTeacher || store.circles[unitCircleID].TeacherID != unitTeacherAID {
				t.Fatal("a refused owner leave changed the membership or the owner")
			}
		})
	}
}

func TestLeaveCircle_NonOwnerTeacherLeavesAndOwnerStays(t *testing.T) {
	store := leaveTestStore(map[string]string{unitTeacherAID: RoleTeacher, unitTeacherBID: RoleTeacher, unitStudentID: RoleStudent})
	if err := NewService(store, nil).LeaveCircle(context.Background(), unitTeacherBID, unitCircleID); err != nil {
		t.Fatalf("LeaveCircle: %v", err)
	}
	if _, still := store.members[unitCircleID][unitTeacherBID]; still {
		t.Fatal("the teacher is still a member after leaving")
	}
	if store.circles[unitCircleID].TeacherID != unitTeacherAID {
		t.Fatalf("owner after a non-owner leaves: got %q want unchanged", store.circles[unitCircleID].TeacherID)
	}
}

func TestLeaveCircle_LastEligibleTeacherIsRefused(t *testing.T) {
	store := leaveTestStore(map[string]string{unitTeacherAID: RoleTeacher, unitTeacherBID: RoleTeacher})
	delete(store.users, unitTeacherAID) // the owner's account is closed, so B is the last eligible teacher
	err := NewService(store, nil).LeaveCircle(context.Background(), unitTeacherBID, unitCircleID)
	if !errors.Is(err, ErrLastTeacherLeave) {
		t.Fatalf("last eligible teacher leaving: got %v want ErrLastTeacherLeave", err)
	}
}

func TestLeaveCircle_Refusals(t *testing.T) {
	cases := []struct {
		name     string
		userID   string
		circleID string
		archived bool
		want     error
	}{
		{"not a member", unitCreatorID, unitCircleID, false, ErrForbidden},
		{"invalid circle id", unitStudentID, "not-a-uuid", false, ErrCircleNotFound},
		{"unknown circle", unitStudentID, "99999999-9999-9999-9999-999999999999", false, ErrCircleNotFound},
		{"archived circle", unitStudentID, unitCircleID, true, ErrCircleArchived},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			store := leaveTestStore(map[string]string{unitTeacherAID: RoleTeacher, unitStudentID: RoleStudent})
			circle := store.circles[unitCircleID]
			circle.IsArchived = tc.archived
			store.circles[unitCircleID] = circle
			err := NewService(store, nil).LeaveCircle(context.Background(), tc.userID, tc.circleID)
			if !errors.Is(err, tc.want) {
				t.Fatalf("got %v want %v", err, tc.want)
			}
			if _, still := store.members[unitCircleID][unitStudentID]; !still {
				t.Fatal("a refused leave removed a member")
			}
		})
	}
}
