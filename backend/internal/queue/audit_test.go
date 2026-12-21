//go:build integration

package queue

import (
	"context"
	"errors"
	"fmt"
	"reflect"
	"slices"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

type gradeCorrectionAuditRecord struct {
	actorID, sessionID, entryID string
	shape                       logging.GradeCorrectionShape
}

type queueAuditCapture struct {
	policyAuditCapture
	optOutAuditCapture
	corrections []gradeCorrectionAuditRecord
}

func (c *queueAuditCapture) GradeCorrected(_ context.Context, actorID, sessionID, entryID string, shape logging.GradeCorrectionShape) {
	c.corrections = append(c.corrections, gradeCorrectionAuditRecord{actorID, sessionID, entryID, shape})
}

func TestTurnServiceCorrect_AuditsOnlyEffectiveChangeShape(t *testing.T) {
	good, excellent := GradeGood, GradeExcellent
	same, other, clearNote := "original note", "corrected note", ""

	tests := []struct {
		name  string
		grade *Grade
		notes *string
		want  *logging.GradeCorrectionShape
	}{
		{"grade replaced", &excellent, nil, &logging.GradeCorrectionShape{FieldsChanged: []string{"grade"}, GradeChanged: true, PriorGradePresent: true}},
		{"note replaced", nil, &other, &logging.GradeCorrectionShape{FieldsChanged: []string{"note"}, NoteChanged: true, PriorGradePresent: true}},
		{"note cleared", nil, &clearNote, &logging.GradeCorrectionShape{FieldsChanged: []string{"note"}, NoteCleared: true, PriorGradePresent: true}},
		{"grade and note replaced", &excellent, &other, &logging.GradeCorrectionShape{FieldsChanged: []string{"grade", "note"}, GradeChanged: true, NoteChanged: true, PriorGradePresent: true}},
		{"identical values", &good, &same, nil},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			repo, teacherID, sessionID, students, _, _ := createTurnServiceFixture(t, 1)
			audit := &queueAuditCapture{}
			service := NewTurnServiceWithAudit(repo, audit)
			_, entry := createTurnServiceActiveRound(t, repo, sessionID, teacherID, students[0], true)
			completed, err := service.Complete(context.Background(), entry.ID, entry.Version, teacherID, &good, &same, nil)
			if err != nil {
				t.Fatalf("complete: %v", err)
			}

			if _, err := service.Correct(context.Background(), entry.ID, completed.Version, teacherID, tt.grade, tt.notes); err != nil {
				t.Fatalf("correct: %v", err)
			}

			var want []gradeCorrectionAuditRecord
			if tt.want != nil {
				want = []gradeCorrectionAuditRecord{{teacherID, sessionID, entry.ID, *tt.want}}
			}
			if !reflect.DeepEqual(audit.corrections, want) {
				t.Fatalf("correction audit = %+v, want %+v", audit.corrections, want)
			}
		})
	}
}

func TestTurnServiceCorrect_AuditsFirstGradeOnUngradedEntry(t *testing.T) {
	repo, teacherID, sessionID, students, _, _ := createTurnServiceFixture(t, 1)
	audit := &queueAuditCapture{}
	service := NewTurnServiceWithAudit(repo, audit)
	_, entry := createTurnServiceActiveRound(t, repo, sessionID, teacherID, students[0], false)
	completed, err := service.Complete(context.Background(), entry.ID, entry.Version, teacherID, nil, nil, nil)
	if err != nil {
		t.Fatalf("complete without grade: %v", err)
	}
	grade, clearNote := GradeGood, ""

	if _, err := service.Correct(context.Background(), entry.ID, completed.Version, teacherID, &grade, &clearNote); err != nil {
		t.Fatalf("add first grade: %v", err)
	}

	want := []gradeCorrectionAuditRecord{{teacherID, sessionID, entry.ID, logging.GradeCorrectionShape{FieldsChanged: []string{"grade"}, GradeChanged: true}}}
	if !reflect.DeepEqual(audit.corrections, want) {
		t.Fatalf("correction audit = %+v, want %+v", audit.corrections, want)
	}
}

func TestTurnServiceCorrect_ClearingEmptyNoteIsNotAudited(t *testing.T) {
	repo, teacherID, sessionID, students, _, _ := createTurnServiceFixture(t, 1)
	audit := &queueAuditCapture{}
	service := NewTurnServiceWithAudit(repo, audit)
	_, entry := createTurnServiceActiveRound(t, repo, sessionID, teacherID, students[0], true)
	grade, empty := GradeGood, ""
	completed, err := service.Complete(context.Background(), entry.ID, entry.Version, teacherID, &grade, &empty, nil)
	if err != nil {
		t.Fatalf("complete with empty note: %v", err)
	}

	if _, err := service.Correct(context.Background(), entry.ID, completed.Version, teacherID, nil, &empty); err != nil {
		t.Fatalf("clear empty note: %v", err)
	}

	if len(audit.corrections) != 0 {
		t.Fatalf("clearing an empty note was audited: %+v", audit.corrections)
	}
}

func TestTurnServiceCorrect_RejectedCorrectionIsNotAudited(t *testing.T) {
	repo, teacherID, sessionID, students, _, _ := createTurnServiceFixture(t, 1)
	audit := &queueAuditCapture{}
	service := NewTurnServiceWithAudit(repo, audit)
	_, entry := createTurnServiceActiveRound(t, repo, sessionID, teacherID, students[0], true)
	grade, newGrade := GradeGood, GradeExcellent
	completed, err := service.Complete(context.Background(), entry.ID, entry.Version, teacherID, &grade, nil, nil)
	if err != nil {
		t.Fatalf("complete: %v", err)
	}

	if _, err := service.Correct(context.Background(), entry.ID, entry.Version, teacherID, &newGrade, nil); err == nil {
		t.Fatal("stale correction succeeded")
	}
	setGradeCorrectionPolicy(t, repo, sessionID, GradeCorrectionImmutable)
	if _, err := service.Correct(context.Background(), entry.ID, completed.Version, teacherID, &newGrade, nil); err == nil {
		t.Fatal("immutable correction succeeded")
	}

	if len(audit.corrections) != 0 {
		t.Fatalf("rejected corrections were audited: %+v", audit.corrections)
	}
}

// The handler runs idempotent commands inside an outer transaction that also
// stores the receipt, so a service must not audit before that one commits.
func TestQueueAudit_FollowsOutermostTransactionOutcome(t *testing.T) {
	errRollback := errors.New("receipt write failed")
	for _, tt := range []struct {
		name       string
		outerErr   error
		wantEvents int
	}{
		{"commit emits each record once", nil, 1},
		{"rollback emits nothing", errRollback, 0},
	} {
		t.Run(tt.name, func(t *testing.T) {
			ctx := context.Background()
			repo, teacherID, sessionID, students, _, _ := createTurnServiceFixture(t, 1)
			audit := &queueAuditCapture{}
			turns := NewTurnServiceWithAudit(repo, audit)
			policies := NewPolicyServiceWithAudit(repo, audit)
			_, entry := createTurnServiceActiveRound(t, repo, sessionID, teacherID, students[0], true)
			grade, newGrade := GradeGood, GradeExcellent
			completed, err := turns.Complete(ctx, entry.ID, entry.Version, teacherID, &grade, nil, nil)
			if err != nil {
				t.Fatalf("complete: %v", err)
			}
			current, err := repo.SessionPolicy(ctx, sessionID)
			if err != nil {
				t.Fatalf("load policy: %v", err)
			}
			next := current.Policy
			next.GradeVisibility = GradeVisibilityAllParticipants

			err = repo.WithTx(ctx, func(tx *Tx) error {
				txCtx := contextWithQueueTx(ctx, tx)
				if _, err := policies.Update(txCtx, sessionID, teacherID, current.Policy.Version, next); err != nil {
					t.Fatalf("update policy: %v", err)
				}
				if _, err := turns.Correct(txCtx, entry.ID, completed.Version, teacherID, &newGrade, nil); err != nil {
					t.Fatalf("correct: %v", err)
				}
				if len(audit.changes) != 0 || len(audit.corrections) != 0 {
					t.Errorf("audited before commit: policy=%v corrections=%v", audit.changes, audit.corrections)
				}
				return tt.outerErr
			})

			if !errors.Is(err, tt.outerErr) {
				t.Fatalf("outer transaction error = %v, want %v", err, tt.outerErr)
			}
			if len(audit.changes) != tt.wantEvents || len(audit.corrections) != tt.wantEvents {
				t.Fatalf("audit records: policy=%d corrections=%d, want %d each", len(audit.changes), len(audit.corrections), tt.wantEvents)
			}
		})
	}
}

func TestOptOutAudit_FollowsOutermostTransactionOutcome(t *testing.T) {
	errRollback := errors.New("receipt write failed")
	for _, policy := range []OptOutPolicy{OptOutPolicyApprovalRequired, OptOutPolicyAutoApprove} {
		for _, outerErr := range []error{nil, errRollback} {
			t.Run(fmt.Sprintf("%s outer error %v", policy, outerErr), func(t *testing.T) {
				ctx := context.Background()
				f := newOptOutFixture(t, policy, 1)
				audit := &queueAuditCapture{}
				service := NewOptOutServiceWithAudit(f.repo, audit)
				student := qFirstStudent(t, f)
				entry := f.entryFor(t, student)
				var wantRequested, wantDecided []string

				err := f.repo.WithTx(ctx, func(tx *Tx) error {
					txCtx := contextWithQueueTx(ctx, tx)
					result, err := service.Request(txCtx, f.session, student)
					if err != nil {
						t.Fatalf("request opt-out: %v", err)
					}
					decision := OptOutRequestStatusApproved
					if policy == OptOutPolicyApprovalRequired {
						decision = OptOutRequestStatusDeclined
						if _, err := service.DecideForSession(txCtx, f.session, result.Request.ID, f.teacher, decision, entry.Version); err != nil {
							t.Fatalf("decline opt-out: %v", err)
						}
						wantRequested = []string{entry.ID}
					}
					wantDecided = []string{result.Request.ID + "=" + string(decision)}
					if len(audit.requested) != 0 || len(audit.decided) != 0 {
						t.Errorf("audited before commit: requested=%v decided=%v", audit.requested, audit.decided)
					}
					return outerErr
				})

				if !errors.Is(err, outerErr) {
					t.Fatalf("outer transaction error = %v, want %v", err, outerErr)
				}
				if outerErr != nil {
					wantRequested, wantDecided = nil, nil
				}
				if !slices.Equal(audit.requested, wantRequested) || !slices.Equal(audit.decided, wantDecided) {
					t.Fatalf("audit requested=%v decided=%v, want %v and %v", audit.requested, audit.decided, wantRequested, wantDecided)
				}
			})
		}
	}
}
