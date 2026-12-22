package rbac

import (
	"context"
	"errors"
	"testing"
)

// ownerTestStore has the owner (teacher A), a second teacher B and a student.
func ownerTestStore() *stubStore {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", TeacherID: unitTeacherAID}
	store.members[unitCircleID] = map[string]string{
		unitTeacherAID: RoleTeacher, unitTeacherBID: RoleTeacher, unitStudentID: RoleStudent,
	}
	return store
}

func TestOwnerProtection_OwnerCannotBeDemoted(t *testing.T) {
	for _, role := range []string{RoleSupervisor, RoleStudent} {
		t.Run(role, func(t *testing.T) {
			store := ownerTestStore()
			_, err := NewService(store, nil).AssignRole(context.Background(), unitTeacherBID, unitCircleID, unitTeacherAID, role)
			if !errors.Is(err, ErrOwnerProtected) {
				t.Fatalf("demoting the owner: got %v want ErrOwnerProtected", err)
			}
			if store.members[unitCircleID][unitTeacherAID] != RoleTeacher || store.circles[unitCircleID].TeacherID != unitTeacherAID {
				t.Fatal("a refused demotion changed the owner's role or the owner")
			}
		})
	}
}

func TestOwnerProtection_OwnerCannotBeRemoved(t *testing.T) {
	store := ownerTestStore()
	err := NewService(store, nil).RemoveMember(context.Background(), unitTeacherBID, unitCircleID, unitTeacherAID)
	if !errors.Is(err, ErrOwnerProtected) {
		t.Fatalf("removing the owner: got %v want ErrOwnerProtected", err)
	}
	if _, still := store.members[unitCircleID][unitTeacherAID]; !still || store.circles[unitCircleID].TeacherID != unitTeacherAID {
		t.Fatal("a refused removal changed the membership or the owner")
	}
}

func TestOwnerProtection_OtherTeacherChangesKeepTheOwner(t *testing.T) {
	store := ownerTestStore()
	svc := NewService(store, nil)
	if _, err := svc.AssignRole(context.Background(), unitTeacherAID, unitCircleID, unitTeacherBID, RoleSupervisor); err != nil {
		t.Fatalf("demoting a non-owner teacher: %v", err)
	}
	if err := svc.RemoveMember(context.Background(), unitTeacherAID, unitCircleID, unitTeacherBID); err != nil {
		t.Fatalf("removing a non-owner member: %v", err)
	}
	if store.circles[unitCircleID].TeacherID != unitTeacherAID {
		t.Fatalf("owner after changes to others: got %q want unchanged", store.circles[unitCircleID].TeacherID)
	}
}

func TestCreateCircle_RespectsTheMembershipLimit(t *testing.T) {
	supervisor := unitSupervisorID
	cases := map[string]struct {
		full string
		req  CreateCircleRequest
	}{
		"creator at the limit":           {unitCreatorID, CreateCircleRequest{Name: "Eleventh"}},
		"backup supervisor at the limit": {unitSupervisorID, CreateCircleRequest{Name: "Eleventh", BackupSupervisorUserID: &supervisor}},
	}
	for name, tc := range cases {
		t.Run(name, func(t *testing.T) {
			store := newStubStore()
			joinOtherCircles(store, tc.full, maxActiveMemberships)
			before := len(store.circles)
			_, err := NewService(store, nil).CreateCircle(context.Background(), unitCreatorID, tc.req)
			if !errors.Is(err, ErrCircleLimit) {
				t.Fatalf("creating with a person at the limit: got %v want ErrCircleLimit", err)
			}
			if len(store.circles) != before {
				t.Fatal("a refused creation stored a circle")
			}
		})
	}
	t.Run("ninth existing circle still creates", func(t *testing.T) {
		store := newStubStore()
		joinOtherCircles(store, unitCreatorID, maxActiveMemberships-1)
		if _, err := NewService(store, nil).CreateCircle(context.Background(), unitCreatorID, CreateCircleRequest{Name: "Tenth"}); err != nil {
			t.Fatalf("creating the tenth circle: %v", err)
		}
	})
}
