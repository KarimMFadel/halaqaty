//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"reflect"
	"sync"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const (
	assignMulk1to15 = `{"new_memorization":{"surah_id":67,"from_ayah":1,"to_ayah":15}}`
	assignNuh       = `{"revision":{"surah_id":71,"from_ayah":1,"to_ayah":28}}`
)

func (a *progressAPI) assign(callerID, circle, student, body string) *httptest.ResponseRecorder {
	return a.request(http.MethodPatch, callerID, "/circles/"+circle+"/assignments/"+student, body, "")
}

func (a *progressAPI) mustAssign(t *testing.T, callerID, circle, student, body string) progress.StudentAssignment {
	t.Helper()
	rec := a.assign(callerID, circle, student, body)
	var got progress.StudentAssignment
	if err := json.Unmarshal(rec.Body.Bytes(), &got); rec.Code != http.StatusOK || err != nil {
		t.Fatalf("status %d, decode error %v, body %s; want 200", rec.Code, err, rec.Body.String())
	}
	return got
}

// partRanges reduces each part to its name, its range, and the rest after a slash.
func partRanges(parts []progress.AssignmentPart) []string {
	got := []string{}
	for _, part := range parts {
		text := string(part.Part) + " " + rangeText(part.Range)
		if part.Rest != nil {
			text += " / " + rangeText(*part.Rest)
		}
		got = append(got, text)
	}
	return got
}

func rangeText(r progress.AssignedRange) string {
	raw, _ := json.Marshal(r)
	return string(raw)
}

func (a *progressAPI) circleParts(t *testing.T, callerID, circle, student string) []string {
	t.Helper()
	for _, listed := range readProgress[progress.StudentAssignmentList](t, a, callerID, "/circles/"+circle+"/assignments").Data {
		if listed.StudentID == student {
			return partRanges(listed.Parts)
		}
	}
	t.Fatalf("student %s is not listed", student)
	return nil
}

func (a *progressAPI) myAssignments(t *testing.T, student string) []progress.MyAssignment {
	t.Helper()
	return readProgress[progress.MyAssignmentList](t, a, student, "/students/me/assignments").Data
}

func TestAssignment_StaffSetAndTheStudentSees(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student, classmate := a.User("Teacher"), a.User("Supervisor"), a.User("Student"), a.User("Classmate")
	circle, other := a.Circle("Circle", teacher), a.Circle("Another", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	a.Join(circle, classmate, "student")
	a.Join(other, student, "student")

	stored := a.mustAssign(t, supervisor, circle, student, assignMulk1to15)
	if stored.StudentID != student || len(stored.Parts) != 1 || time.Since(stored.Parts[0].SetAt) > time.Minute {
		t.Fatalf("stored = %+v", stored)
	}
	const mulk = `new_memorization {"surah_id":67,"from_ayah":1,"to_ayah":15}`
	const across = `old_revision {"surah_id":78,"from_ayah":30,"to_surah_id":79,"to_ayah":20}`
	a.mustAssign(t, teacher, circle, student, `{"old_revision":{"surah_id":78,"from_ayah":30,"to_surah_id":79,"to_ayah":20},"revision":{"surah_id":71,"from_ayah":1,"to_surah_id":71,"to_ayah":28}}`)
	a.mustAssign(t, teacher, other, student, assignNuh)

	mine := a.myAssignments(t, student)
	if len(mine) != 2 || mine[0].CircleName != "Another" || mine[1].CircleID != circle {
		t.Fatalf("my assignments = %+v, want both circles by name", mine)
	}
	if got, want := partRanges(mine[1].Parts), []string{mulk, `revision {"surah_id":71,"from_ayah":1,"to_ayah":28}`, across}; !reflect.DeepEqual(got, want) {
		t.Fatalf("parts = %v, want %v", got, want)
	}

	// Clearing one part and changing another leaves the third.
	a.mustAssign(t, teacher, circle, student, `{"revision":null,"new_memorization":{"surah_id":67,"from_ayah":16,"to_ayah":30}}`)
	if got, want := a.circleParts(t, supervisor, circle, student), []string{`new_memorization {"surah_id":67,"from_ayah":16,"to_ayah":30}`, across}; !reflect.DeepEqual(got, want) {
		t.Fatalf("parts after the change = %v, want %v", got, want)
	}
	if got := a.circleParts(t, teacher, circle, classmate); len(got) != 0 {
		t.Fatalf("classmate's parts = %v, want none", got)
	}
	if got := a.myAssignments(t, classmate); len(got) != 0 {
		t.Fatalf("classmate sees %+v", got)
	}
	a.mustAssign(t, teacher, other, student, `{"revision":null}`)
	if got := a.myAssignments(t, student); len(got) != 1 {
		t.Fatalf("a circle with nothing open is still listed: %+v", got)
	}
}

func TestAssignment_RefusesEveryoneElse(t *testing.T) {
	w := newMatrixWorld(t)
	w.mustAssign(t, w.teacher, w.home, w.student, assignMulk1to15)
	closed := w.User("Closed account")
	w.Join(w.home, closed, "student")
	w.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closed)
	formerStudent := w.User("Former student")
	const missing = "00000000-0000-0000-0000-0000000000ff"

	for name, caller := range map[string]string{
		"the student": w.student, "another student": w.newcomer, "former teacher": w.former,
		"teacher of the student's other circle": w.otherTeacher, "stranger": w.stranger,
	} {
		if rec := w.get(caller, "/circles/"+w.home+"/assignments"); rec.Code != http.StatusForbidden {
			t.Errorf("%s reads the circle: status %d, want 403", name, rec.Code)
		}
		if rec := w.assign(caller, w.home, w.student, assignNuh); rec.Code != http.StatusForbidden {
			t.Errorf("%s changes it: status %d, want 403", name, rec.Code)
		}
	}
	for name, student := range map[string]string{
		"a supervisor": w.supervisor, "the caller": w.teacher, "a closed account": closed, "a former student": formerStudent, "nobody": missing,
	} {
		if rec := w.assign(w.teacher, w.home, student, assignNuh); rec.Code != http.StatusForbidden {
			t.Errorf("assigning to %s: status %d, want 403", name, rec.Code)
		}
	}
	if rec := w.get(w.teacher, "/circles/"+missing+"/assignments"); rec.Code != http.StatusForbidden {
		t.Errorf("missing circle: status %d, want 403", rec.Code)
	}
	if got := w.circleParts(t, w.teacher, w.home, w.student); len(got) != 1 {
		t.Errorf("a refused change was stored: %v", got)
	}
	for _, listed := range readProgress[progress.StudentAssignmentList](t, w.progressAPI, w.teacher, "/circles/"+w.home+"/assignments").Data {
		if listed.StudentID == closed || listed.StudentID == w.supervisor {
			t.Errorf("%s is listed as a student", listed.StudentID)
		}
	}
}

func TestAssignment_IsHiddenThenReturns(t *testing.T) {
	cases := []struct {
		name, hide, restore string
		staffRefused        bool
	}{
		{"circle archived", `UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, `UPDATE circles SET is_archived = FALSE WHERE id = $1::uuid`, true},
		{"student becomes supervisor", `UPDATE circle_members SET role = 'supervisor' WHERE circle_id = $1::uuid AND role = 'student'`,
			`UPDATE circle_members SET role = 'student' WHERE circle_id = $1::uuid AND role = 'supervisor'`, false},
		{"account deactivated", `UPDATE users SET deleted_at = NOW() WHERE id IN (SELECT user_id FROM circle_members WHERE circle_id = $1::uuid AND role = 'student')`,
			`UPDATE users SET deleted_at = NULL WHERE id IN (SELECT user_id FROM circle_members WHERE circle_id = $1::uuid AND role = 'student')`, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			a := newProgressAPI(t)
			teacher, student := a.User("Teacher"), a.User("Student")
			circle := a.Circle("Circle", teacher)
			a.Join(circle, student, "student")
			a.mustAssign(t, teacher, circle, student, assignMulk1to15)

			a.Exec(tc.hide, circle)
			if got := a.myAssignments(t, student); len(got) != 0 {
				t.Errorf("the person still sees %+v", got)
			}
			if rec := a.get(teacher, "/circles/"+circle+"/assignments"); (rec.Code == http.StatusForbidden) != tc.staffRefused {
				t.Errorf("staff read: status %d, refused should be %v", rec.Code, tc.staffRefused)
			}
			if rec := a.assign(teacher, circle, student, assignNuh); rec.Code != http.StatusForbidden {
				t.Errorf("change: status %d, want 403", rec.Code)
			}
			a.Exec(tc.restore, circle)
			if got := a.myAssignments(t, student); len(got) != 1 {
				t.Errorf("the assignment did not return: %+v", got)
			}
		})
	}
}

// FR-014: joining again starts empty.
func TestAssignment_EndsWithTheMembership(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	a.mustAssign(t, teacher, circle, student, assignMulk1to15)
	a.Leave(circle, student)
	a.Join(circle, student, "student")
	if got := a.circleParts(t, teacher, circle, student); len(got) != 0 {
		t.Fatalf("parts after joining again = %v, want none", got)
	}
}

func TestAssignment_RefusalStoresNothingOfTheRequest(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	for name, bad := range map[string]string{
		"Ayah outside the Surah": `{"surah_id":67,"from_ayah":1,"to_ayah":31}`,
		"unknown Surah":          `{"surah_id":115,"from_ayah":1,"to_ayah":1}`,
		"end before the start":   `{"surah_id":68,"from_ayah":1,"to_surah_id":67,"to_ayah":1}`,
		"no end":                 `{"surah_id":67,"from_ayah":1}`,
	} {
		rec := a.assign(teacher, circle, student, `{"new_memorization":{"surah_id":67,"from_ayah":1,"to_ayah":15},"old_revision":`+bad+`}`)
		if rec.Code != http.StatusUnprocessableEntity {
			t.Errorf("%s: status %d, want 422", name, rec.Code)
		}
	}
	if got := a.circleParts(t, teacher, circle, student); len(got) != 0 {
		t.Fatalf("parts = %v, want none", got)
	}
}

func TestAssignment_TwoStaffChangeDifferentPartsAtOnce(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	var wait sync.WaitGroup
	codes := make([]int, 2)
	for i, change := range []struct{ caller, body string }{{teacher, assignMulk1to15}, {supervisor, assignNuh}} {
		wait.Add(1)
		go func() {
			defer wait.Done()
			codes[i] = a.assign(change.caller, circle, student, change.body).Code
		}()
	}
	wait.Wait()
	if got := a.circleParts(t, teacher, circle, student); len(got) != 2 || codes[0] != http.StatusOK || codes[1] != http.StatusOK {
		t.Fatalf("statuses %v, parts %v; want both changes", codes, got)
	}
}

// A removal in progress decides first, so no assignment outlives it.
func TestAssignment_WaitsForARemovalInProgress(t *testing.T) {
	a := newProgressAPI(t)
	teacher, supervisor, student := a.User("Teacher"), a.User("Supervisor"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, supervisor, "supervisor")
	a.Join(circle, student, "student")
	tx, blocker := a.beginBlocking(t, `DELETE FROM circle_members WHERE user_id = $1::uuid`, supervisor)
	done := make(chan *httptest.ResponseRecorder, 1)
	go func() { done <- a.assign(supervisor, circle, student, assignMulk1to15) }()
	a.waitUntilBlockedBy(t, blocker, done)
	if err := tx.Commit(context.Background()); err != nil {
		t.Fatal(err)
	}
	if rec := <-done; rec.Code != http.StatusForbidden {
		t.Fatalf("status %d, want 403", rec.Code)
	}
	if got := a.circleParts(t, teacher, circle, student); len(got) != 0 {
		t.Fatalf("parts = %v, want none", got)
	}
}

// SC-004.
func TestAssignment_NeverCountsAsProgress(t *testing.T) {
	a := newProgressAPI(t)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(3)), StudentID: student, Surah: 67, From: 1, To: 5, Grade: "good", CompletedAt: a.daysBefore(3)})
	student1 := "/circles/" + circle + "/progress/" + student
	paths := []string{student1, student1 + "/surahs/67", student1 + "/stats", student1 + "/sessions", student1 + "/divisions", "/circles/" + circle + "/progress"}
	read := func() (bodies []string) {
		for _, path := range paths {
			bodies = append(bodies, a.get(teacher, path).Body.String())
		}
		return bodies
	}
	before := read()
	a.mustAssign(t, teacher, circle, student, assignMulk1to15)
	if after := read(); !reflect.DeepEqual(after, before) {
		t.Fatalf("progress changed:\n%v\n%v", before, after)
	}
}
