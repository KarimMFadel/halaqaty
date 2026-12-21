//go:build integration

package attendance

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestCorrectionAccess_EveryRoleAndNamedRecords(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, supervisor := f.User("Teacher"), f.User("Supervisor")
	student, outsider, former := f.User("Student Name"), f.User("Outsider"), f.User("Former")
	circle := f.Circle("Circle", teacher)
	f.Join(circle, supervisor, "supervisor")
	f.Join(circle, student, "student")
	f.Join(circle, former, "teacher")
	f.Leave(circle, former)
	session := f.Session(circle, time.Now().Add(-2*time.Hour))
	f.Attend(session, student, "absent")
	// Staff can own attendance rows from a time when they were students.
	f.Attend(session, supervisor, "absent")
	f.Attend(session, teacher, "absent")
	service := NewCorrectionService(NewRepository(f.Pool))

	for _, tc := range []struct {
		name, actor, target string
		want                error
	}{
		{"teacher", teacher, student, nil},
		{"supervisor", supervisor, student, nil},
		{"student corrects own row", student, student, ErrAttendanceForbidden},
		{"student corrects another row", student, supervisor, ErrAttendanceForbidden},
		{"former student, now supervisor, corrects own row", supervisor, supervisor, ErrAttendanceForbidden},
		{"former student, now teacher, corrects own row", teacher, teacher, ErrAttendanceForbidden},
		{"outsider", outsider, student, ErrAttendanceForbidden},
		{"former teacher", former, student, ErrAttendanceForbidden},
	} {
		t.Run(tc.name, func(t *testing.T) {
			record, err := service.Correct(context.Background(), CorrectionCommand{
				ActorID: tc.actor, SessionID: session, UserID: tc.target,
				IdempotencyKey: tc.name, Status: StatusLate, Reason: "Arrived late",
			})
			if !errors.Is(err, tc.want) {
				t.Fatalf("error = %v, want %v", err, tc.want)
			}
			if tc.want == nil && (*record.DisplayName != "Student Name" || record.Correction == nil || *record.Correction.ActorID != tc.actor || record.Correction.Reason != "Arrived late" || record.Correction.At.IsZero()) {
				t.Fatalf("correction = %+v, want the named student and an audited actor", record)
			}
		})
	}

	records, err := service.List(context.Background(), session, supervisor)
	if err != nil {
		t.Fatal(err)
	}
	names := map[string]string{}
	for _, record := range records {
		names[*record.UserID] = *record.DisplayName
	}
	if len(records) != 3 || names[student] != "Student Name" || names[supervisor] != "Supervisor" {
		t.Fatalf("listed names = %v", names)
	}
}

func TestCorrection_WaitsForSimultaneousRoleChange(t *testing.T) {
	ctx := context.Background()
	f := testsupport.NewProgressFixture(t)
	teacher, supervisor, student := f.User("Teacher"), f.User("Supervisor"), f.User("Student")
	circle := f.Circle("Circle", teacher)
	f.Join(circle, supervisor, "supervisor")
	f.Join(circle, student, "student")
	session := f.Session(circle, time.Now().Add(-2*time.Hour))
	f.Attend(session, student, "absent")

	demotion, err := f.Pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	defer func() { _ = demotion.Rollback(ctx) }()
	if _, err := demotion.Exec(ctx, `UPDATE circle_members SET role='student' WHERE circle_id=$1::uuid AND user_id=$2::uuid`, circle, supervisor); err != nil {
		t.Fatal(err)
	}
	corrected := make(chan error, 1)
	go func() {
		_, err := NewCorrectionService(NewRepository(f.Pool)).Correct(ctx, CorrectionCommand{ActorID: supervisor, SessionID: session, UserID: student, IdempotencyKey: "race", Status: StatusPresent, Reason: "Race"})
		corrected <- err
	}()
	select {
	case err := <-corrected:
		t.Fatalf("correction did not wait for the role change: %v", err)
	case <-time.After(200 * time.Millisecond):
	}
	if err := demotion.Commit(ctx); err != nil {
		t.Fatal(err)
	}
	if err := <-corrected; !errors.Is(err, ErrAttendanceForbidden) {
		t.Fatalf("correction after demotion = %v, want forbidden", err)
	}
}
