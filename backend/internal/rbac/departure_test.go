package rbac

import (
	"context"
	"errors"
	"testing"
)

type departureRecorder struct{ departed []string }

func (r *departureRecorder) MemberDeparted(_ context.Context, circleID, userID string) {
	r.departed = append(r.departed, circleID+"/"+userID)
}

func departureStore() *stubStore {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", TeacherID: unitTeacherAID}
	store.members[unitCircleID] = map[string]string{unitTeacherAID: RoleTeacher, unitStudentID: RoleStudent}
	return store
}

// T100: someone who leaves or is removed is dropped from a live session of the
// circle after the commit, instead of keeping media access for up to an hour.
func TestDeparture_LeavingOrRemovalTellsTheObserver(t *testing.T) {
	for name, depart := range map[string]func(*Service) error{
		"leave": func(svc *Service) error { return svc.LeaveCircle(context.Background(), unitStudentID, unitCircleID) },
		"remove": func(svc *Service) error {
			return svc.RemoveMember(context.Background(), unitTeacherAID, unitCircleID, unitStudentID)
		},
	} {
		t.Run(name, func(t *testing.T) {
			observer := &departureRecorder{}
			svc := NewService(departureStore(), nil)
			svc.SetDepartureObserver(observer)
			if err := depart(svc); err != nil {
				t.Fatalf("%s: %v", name, err)
			}
			if len(observer.departed) != 1 || observer.departed[0] != unitCircleID+"/"+unitStudentID {
				t.Fatalf("observer calls: %v", observer.departed)
			}
		})
	}
}

func TestDeparture_RefusedDepartureTellsNobody(t *testing.T) {
	observer := &departureRecorder{}
	svc := NewService(departureStore(), nil)
	svc.SetDepartureObserver(observer)
	if err := svc.LeaveCircle(context.Background(), unitTeacherAID, unitCircleID); !errors.Is(err, ErrOwnerLeave) {
		t.Fatalf("owner leave: got %v want ErrOwnerLeave", err)
	}
	if err := svc.RemoveMember(context.Background(), unitStudentID, unitCircleID, unitTeacherAID); err == nil {
		t.Fatal("a student must not remove a teacher")
	}
	if len(observer.departed) != 0 {
		t.Fatalf("observer must not run for a refused departure: %v", observer.departed)
	}
}

func TestDeparture_NoObserverIsFine(t *testing.T) {
	if err := NewService(departureStore(), nil).LeaveCircle(context.Background(), unitStudentID, unitCircleID); err != nil {
		t.Fatalf("leave without observer: %v", err)
	}
}
