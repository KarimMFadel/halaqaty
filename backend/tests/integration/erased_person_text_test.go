//go:build integration

package integration

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/jackc/pgx/v5"
)

const (
	keptNote = "FIRST-NOTE" // written by gradedTurn before the erasure
	newText  = "WRITTEN-AFTER-ERASURE"
	// keptNameReason is a correction reason that is allowed after the erasure.
	keptNameReason = "CORRECTED-WITH-KEPT-NAME"
)

func boolCount(b bool) int {
	if b {
		return 1
	}
	return 0
}

// erasingAccounts closes the student's account and returns the repository that
// erases it. beforeErase runs inside the erasure, which already holds its lock.
func (a *excuseAPI) erasingAccounts(keepName bool, beforeErase func(pgx.Tx) error) *auth.SessionRepository {
	a.t.Helper()
	a.closeStudent()
	a.Exec(`UPDATE users SET erase_after = NOW() - INTERVAL '1 minute', keep_name = $2 WHERE id = $1::uuid`, a.student, keepName)
	accounts := auth.NewSessionRepository(a.Pool)
	accounts.SetChatErasure(func(ctx context.Context, tx pgx.Tx, userID string) error {
		if beforeErase != nil {
			if err := beforeErase(tx); err != nil {
				return err
			}
		}
		return chat.EraseMessagesAndUploads(ctx, tx, userID)
	})
	return accounts
}

func (a *excuseAPI) eraseStudent(accounts *auth.SessionRepository) {
	a.t.Helper()
	if erased, err := accounts.EraseAccount(context.Background(), a.student); err != nil || !erased {
		a.t.Fatalf("erase account = %t, %v", erased, err)
	}
}

func (a *excuseAPI) expectNoNewText() {
	a.t.Helper()
	if got := a.count(`SELECT (SELECT count(*) FROM memorization_progress WHERE notes = $1) + (SELECT count(*) FROM recitation_queue_entries WHERE teacher_notes = $1)
		+ (SELECT count(*) FROM recitation_grade_changes WHERE $1 IN (previous_notes, new_notes)) + (SELECT count(*) FROM attendance_corrections WHERE reason = $1)`, newText); got != 0 {
		a.t.Errorf("%d fields hold text written after the erasure", got)
	}
}

func gradeBody(version int64, fields string) string {
	return fmt.Sprintf(`{%s,"expected_entry_version":%d}`, fields, version)
}

// FR-045, FR-055: only text that existed at erasure may stay, and only with a
// kept name. A grade screen opened before the erasure still knows the old note,
// and erasure does not change the entry's version.
func TestErasedPerson_GetsNoNewText(t *testing.T) {
	for name, tc := range map[string]struct {
		keepName    bool
		oldNoteBack int
		attendance  int
	}{
		"without a name": {false, http.StatusConflict, http.StatusNotFound},
		"name kept":      {true, http.StatusOK, http.StatusOK},
	} {
		t.Run(name, func(t *testing.T) {
			a := newExcuseAPI(t)
			session, entry, version := gradedTurn(t, a)
			a.eraseStudent(a.erasingAccounts(tc.keepName, nil))

			a.expect(gradeEntry(a, a.teacher, session, entry, gradeBody(version, `"notes":"`+newText+`"`)), http.StatusConflict)
			a.expect(gradeEntry(a, a.teacher, session, entry, gradeBody(version, `"grade":"repeat","notes":"`+newText+`"`)), http.StatusConflict)
			a.expect(gradeEntry(a, a.teacher, session, entry, gradeBody(version, `"grade":"repeat","notes":"`+keptNote+`"`)), tc.oldNoteBack)
			if tc.oldNoteBack == http.StatusOK {
				version++
			}
			a.expect(gradeEntry(a, a.teacher, session, entry, gradeBody(version, `"grade":"excellent"`)), http.StatusOK)
			// Karim, 2026-12-21: with a kept name, attendance can still be corrected.
			a.expect(a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student,
				map[string]any{"status": "excused", "reason": keptNameReason}), tc.attendance)
			if got, want := a.count(`SELECT count(*) FROM attendance_corrections WHERE reason = $1`, keptNameReason), boolCount(tc.keepName); got != want {
				t.Errorf("corrections after the erasure = %d, want %d", got, want)
			}

			a.expectNoNewText()
			want := 0
			if tc.keepName {
				want = 1
			}
			if got := a.count(`SELECT count(*) FROM memorization_progress WHERE grade = 'excellent' AND notes = $1`, keptNote); got != want {
				t.Errorf("records with the old note = %d, want %d", got, want)
			}
		})
	}
}

func TestErasedPerson_CompletionTakesNoNote(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	turns, entry := recitingTurn(a, a.startAdHoc())
	a.Exec(`UPDATE users SET deleted_at = NOW(), erase_after = NOW(), erased_at = NOW() WHERE id = $1::uuid`, a.student)
	grade, note := queue.GradeGood, newText

	_, err := turns.Complete(ctx, entry.ID, entry.Version, a.teacher, &grade, &note, nil)
	var refused *queue.QueueError
	if !errors.As(err, &refused) || refused.Code != queue.QueueErrorCodeInvalidTransition {
		t.Fatalf("completion with a note = %v, want %s", err, queue.QueueErrorCodeInvalidTransition)
	}
	if _, err := turns.Complete(ctx, entry.ID, entry.Version, a.teacher, &grade, nil, nil); err != nil {
		t.Fatalf("completion without a note: %v", err)
	}
	a.expectNoNewText()
}

// Text sent while the erasure runs must wait for it, and then be refused.
func TestErasedPerson_TextWaitsForAnErasureInProgress(t *testing.T) {
	for name, write := range map[string]func(a *excuseAPI, session, entry string, version int64) *httptest.ResponseRecorder{
		"grade correction": func(a *excuseAPI, session, entry string, version int64) *httptest.ResponseRecorder {
			return gradeEntry(a, a.teacher, session, entry, gradeBody(version, `"grade":"repeat","notes":"`+newText+`"`))
		},
		"attendance correction": func(a *excuseAPI, session, _ string, _ int64) *httptest.ResponseRecorder {
			return a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+a.student, map[string]any{"status": "excused", "reason": newText})
		},
	} {
		t.Run(name, func(t *testing.T) {
			a := newExcuseAPI(t)
			session, entry, version := gradedTurn(t, a)
			written := make(chan *httptest.ResponseRecorder, 1)
			accounts := a.erasingAccounts(false, func(tx pgx.Tx) error {
				var backend int
				if err := tx.QueryRow(context.Background(), `SELECT pg_backend_pid()`).Scan(&backend); err != nil {
					return err
				}
				go func() { written <- write(a, session, entry, version) }()
				a.waiterOn(backend)
				return nil
			})
			a.eraseStudent(accounts)

			if rec := <-written; rec.Code != http.StatusConflict && rec.Code != http.StatusNotFound {
				t.Errorf("text during the erasure = %d %s, want a refusal", rec.Code, rec.Body.String())
			}
			a.expectNoNewText()
		})
	}
}
