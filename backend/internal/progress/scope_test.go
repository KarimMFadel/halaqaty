//go:build integration

package progress_test

import (
	"context"
	"errors"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// accessWorld is the access-matrix setting. The student recites Surahs 1 and 2
// in the home circle (before and after the former teacher left) and Surah 3 in
// another circle.
type accessWorld struct {
	*testsupport.ProgressFixture
	reader   *progress.Reader
	resolver *progress.Resolver

	teacher, supervisor, former     string
	student, stranger, otherTeacher string
	home, other                     string
	earlySessionID, earlyID         string
	cutoff, afterCutoff             time.Time
}

func newAccessWorld(t *testing.T) *accessWorld {
	t.Helper()
	f := testsupport.NewProgressFixture(t)
	w := &accessWorld{
		ProgressFixture: f, reader: progress.NewReader(f.Pool), resolver: progress.NewResolver(f.Pool),
		cutoff:      time.Date(2026, 1, 20, 0, 0, 0, 0, time.UTC),
		afterCutoff: time.Date(2026, 1, 30, 18, 0, 0, 0, time.UTC),
	}
	beforeCutoff := time.Date(2026, 1, 10, 18, 0, 0, 0, time.UTC)
	w.teacher, w.otherTeacher = f.User("Teacher"), f.User("Other teacher")
	w.supervisor, w.former = f.User("Supervisor"), f.User("Former")
	w.student, w.stranger = f.User("Student"), f.User("Stranger")
	w.home, w.other = f.Circle("Home", w.teacher), f.Circle("Other", w.otherTeacher)
	f.Join(w.home, w.supervisor, "supervisor")
	f.Join(w.home, w.student, "student")
	f.Join(w.other, w.student, "student")
	f.FormerStaff(w.home, w.former, w.cutoff)

	w.earlySessionID = f.Session(w.home, beforeCutoff)
	late, elsewhere := f.Session(w.home, w.afterCutoff), f.Session(w.other, beforeCutoff)
	w.earlyID = f.Recite(testsupport.Recitation{SessionID: w.earlySessionID, StudentID: w.student, Surah: 1, From: 1, To: 7, Grade: "good", Notes: "early note", CompletedAt: beforeCutoff})
	f.Recite(testsupport.Recitation{SessionID: late, StudentID: w.student, Surah: 2, From: 1, To: 5, Grade: "good", CompletedAt: w.afterCutoff})
	f.Recite(testsupport.Recitation{SessionID: elsewhere, StudentID: w.student, Surah: 3, From: 1, To: 5, Grade: "good", CompletedAt: beforeCutoff})
	f.Attend(w.earlySessionID, w.student, "present")
	f.Attend(late, w.student, "present")
	f.Attend(elsewhere, w.student, "late")
	return w
}

func (w *accessWorld) resolve(callerID, circleID, studentID string, view progress.View) (progress.Scope, error) {
	return w.resolver.ResolveStudent(context.Background(), progress.StudentAccess{CallerID: callerID, CircleID: circleID, StudentID: studentID, View: view})
}

// home student's scope for an allowed caller.
func (w *accessWorld) scope(t *testing.T, callerID string, view progress.View) progress.Scope {
	t.Helper()
	scope, err := w.resolve(callerID, w.home, w.student, view)
	if err != nil {
		t.Fatalf("resolve scope: %v", err)
	}
	return scope
}

func (w *accessWorld) quranMap(t *testing.T, scope progress.Scope) progress.QuranMap {
	t.Helper()
	quranMap, err := w.reader.Map(context.Background(), scope)
	if err != nil {
		t.Fatalf("read map: %v", err)
	}
	return quranMap
}

func (w *accessWorld) sessions(t *testing.T, scope progress.Scope) []progress.SessionHistoryItem {
	t.Helper()
	page, err := w.reader.SessionHistory(context.Background(), scope, progress.SessionFilter{}, progress.Page{Limit: 20})
	if err != nil {
		t.Fatalf("read sessions: %v", err)
	}
	return page.Data
}

// recitedSurahs lists the Surahs whose recitations the map reveals.
func recitedSurahs(quranMap progress.QuranMap) []int {
	var recited []int
	for _, surah := range quranMap.Surahs {
		if surah.RecitationCount > 0 {
			recited = append(recited, surah.SurahID)
		}
	}
	return recited
}

func TestResolveStudent_AllowedCallersSeeTheirScope(t *testing.T) {
	w := newAccessWorld(t)
	cases := []struct {
		name      string
		caller    string
		view      progress.View
		surahs    []int
		canAssess bool
		cutoff    *time.Time
	}{
		{"student through the circle", w.student, progress.ViewCircle, []int{1, 2}, false, nil},
		{"student across circles", w.student, progress.ViewAll, []int{1, 2, 3}, false, nil},
		{"current teacher, own circle", w.teacher, progress.ViewCircle, []int{1, 2}, true, nil},
		{"current teacher, all circles", w.teacher, progress.ViewAll, []int{1, 2, 3}, true, nil},
		{"current supervisor", w.supervisor, progress.ViewCircle, []int{1, 2}, false, nil},
		{"former staff until they left", w.former, progress.ViewCircle, []int{1}, false, &w.cutoff},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := w.quranMap(t, w.scope(t, tc.caller, tc.view))
			if surahs := recitedSurahs(got); !slices.Equal(surahs, tc.surahs) || got.CanAssess != tc.canAssess {
				t.Fatalf("surahs %v, can assess %v; want %v, %v", surahs, got.CanAssess, tc.surahs, tc.canAssess)
			}
			if (got.AccessUntil == nil) != (tc.cutoff == nil) || (tc.cutoff != nil && !got.AccessUntil.Equal(*tc.cutoff)) {
				t.Fatalf("access until = %v, want %v", got.AccessUntil, tc.cutoff)
			}
		})
	}
}

func TestResolveStudent_DeniesEveryoneElse(t *testing.T) {
	w := newAccessWorld(t)
	archived := w.Circle("Archived", w.teacher)
	w.Join(archived, w.student, "student")
	w.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, archived)
	closedAccount := w.User("Closed account")
	w.Join(w.home, closedAccount, "supervisor")
	w.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closedAccount)
	// QS 56: this student joined after the former teacher left.
	newcomer := w.User("Newcomer")
	w.Join(w.home, newcomer, "student")
	session := w.Session(w.home, w.afterCutoff)
	w.Recite(testsupport.Recitation{SessionID: session, StudentID: newcomer, Surah: 1, From: 1, To: 7, CompletedAt: w.afterCutoff})
	w.Attend(session, newcomer, "present")

	cases := []struct {
		name                    string
		caller, circle, student string
		view                    progress.View
		want                    error
	}{
		{"current supervisor, all circles", w.supervisor, w.home, w.student, progress.ViewAll, progress.ErrForbidden},
		{"former staff, all circles", w.former, w.home, w.student, progress.ViewAll, progress.ErrForbidden},
		{"person with no staff history", w.stranger, w.home, w.student, progress.ViewCircle, progress.ErrForbidden},
		{"teacher of another circle", w.otherTeacher, w.home, w.student, progress.ViewCircle, progress.ErrForbidden},
		{"another student of the circle", newcomer, w.home, w.student, progress.ViewCircle, progress.ErrForbidden},
		{"teacher, all circles from an archived one", w.teacher, archived, w.student, progress.ViewAll, progress.ErrForbidden},
		{"circle that does not exist", w.teacher, "00000000-0000-0000-0000-0000000000ff", w.student, progress.ViewCircle, progress.ErrForbidden},
		{"closed account", closedAccount, w.home, w.student, progress.ViewCircle, progress.ErrForbidden},
		{"person opening their own record in an unrelated circle", w.stranger, w.home, w.stranger, progress.ViewCircle, progress.ErrForbidden},
		{"person opening all their records through an unrelated circle", w.stranger, w.home, w.stranger, progress.ViewAll, progress.ErrForbidden},
		{"unknown view", w.teacher, w.home, w.student, progress.View("everything"), progress.ErrForbidden},
		{"former staff, later student", w.former, w.home, newcomer, progress.ViewCircle, progress.ErrForbidden},
		{"former staff, person without a record", w.former, w.home, w.stranger, progress.ViewCircle, progress.ErrForbidden},
		{"current teacher, person without a record", w.teacher, w.home, w.stranger, progress.ViewCircle, progress.ErrNotFound},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if _, err := w.resolve(tc.caller, tc.circle, tc.student, tc.view); !errors.Is(err, tc.want) {
				t.Fatalf("resolve error = %v, want %v", err, tc.want)
			}
		})
	}

	t.Run("archived circle stays readable without assessment", func(t *testing.T) {
		scope, err := w.resolve(w.teacher, archived, w.student, progress.ViewCircle)
		if err != nil {
			t.Fatalf("resolve archived circle: %v", err)
		}
		if w.quranMap(t, scope).CanAssess {
			t.Fatal("teacher may assess in an archived circle")
		}
	})
}

func TestScope_ZeroValueIsDenied(t *testing.T) {
	// No query runs, so no database is needed.
	reader := progress.NewReader(nil)
	if _, err := reader.Map(context.Background(), progress.Scope{}); !errors.Is(err, progress.ErrForbidden) {
		t.Fatalf("map error = %v, want ErrForbidden", err)
	}
	if _, err := reader.SessionHistory(context.Background(), progress.Scope{}, progress.SessionFilter{}, progress.Page{Limit: 1}); !errors.Is(err, progress.ErrForbidden) {
		t.Fatalf("session history error = %v, want ErrForbidden", err)
	}
	if _, err := reader.CircleSummary(context.Background(), progress.CircleScope{}); !errors.Is(err, progress.ErrForbidden) {
		t.Fatalf("circle summary error = %v, want ErrForbidden", err)
	}
}

func TestResolveStudent_FollowsMembershipChanges(t *testing.T) {
	w := newAccessWorld(t)

	t.Run("student leaves", func(t *testing.T) {
		w.Leave(w.home, w.student)
		if _, err := w.resolve(w.teacher, w.home, w.student, progress.ViewAll); !errors.Is(err, progress.ErrForbidden) {
			t.Fatalf("all-circles error = %v, want ErrForbidden", err)
		}
		got := w.quranMap(t, w.scope(t, w.teacher, progress.ViewCircle))
		if surahs := recitedSurahs(got); !slices.Equal(surahs, []int{1, 2}) || got.CanAssess {
			t.Fatalf("surahs %v, can assess %v; want the circle's history, read-only", surahs, got.CanAssess)
		}
	})

	t.Run("former student still reads their own circle record", func(t *testing.T) {
		if surahs := recitedSurahs(w.quranMap(t, w.scope(t, w.student, progress.ViewCircle))); !slices.Equal(surahs, []int{1, 2}) {
			t.Fatalf("surahs %v, want the circle's history", surahs)
		}
	})

	t.Run("former staff rejoin, then leave again", func(t *testing.T) {
		w.Join(w.home, w.former, "supervisor")
		if got := w.quranMap(t, w.scope(t, w.former, progress.ViewCircle)); got.AccessUntil != nil {
			t.Fatalf("rejoined staff still limited to %v", got.AccessUntil)
		}
		w.Leave(w.home, w.former)
		got := w.quranMap(t, w.scope(t, w.former, progress.ViewCircle))
		if surahs := recitedSurahs(got); got.AccessUntil == nil || !got.AccessUntil.After(w.cutoff) || !slices.Equal(surahs, []int{1, 2}) {
			t.Fatalf("access until %v, surahs %v; want the latest departure", got.AccessUntil, surahs)
		}
	})

	t.Run("supervisor becomes student", func(t *testing.T) {
		w.Exec(`UPDATE circle_members SET role = 'student' WHERE circle_id = $1::uuid AND user_id = $2::uuid`, w.home, w.supervisor)
		if got := w.quranMap(t, w.scope(t, w.supervisor, progress.ViewCircle)); got.AccessUntil == nil {
			t.Fatal("demoted supervisor still reads as current staff")
		}
	})
}

// A closed account may keep its membership row; it is still not a current student.
func TestResolveStudent_ClosedStudentAccountIsHistoryOnly(t *testing.T) {
	w := newAccessWorld(t)
	w.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, w.student)
	if _, err := w.resolve(w.teacher, w.home, w.student, progress.ViewAll); !errors.Is(err, progress.ErrForbidden) {
		t.Fatalf("all-circles error = %v, want ErrForbidden", err)
	}
	got := w.quranMap(t, w.scope(t, w.teacher, progress.ViewCircle))
	if surahs := recitedSurahs(got); !slices.Equal(surahs, []int{1, 2}) || got.CanAssess {
		t.Fatalf("surahs %v, can assess %v; want the circle's history, read-only", surahs, got.CanAssess)
	}
}

func TestCircleHistory_ServesOnlyTheStudentsOwnScope(t *testing.T) {
	w := newAccessWorld(t)
	for name, scope := range map[string]progress.Scope{
		"teacher, all circles": w.scope(t, w.teacher, progress.ViewAll),
		"teacher, own circle":  w.scope(t, w.teacher, progress.ViewCircle),
		"former staff":         w.scope(t, w.former, progress.ViewCircle),
	} {
		if _, err := w.reader.CircleHistory(context.Background(), scope, false, progress.Page{Limit: 20}); !errors.Is(err, progress.ErrForbidden) {
			t.Errorf("%s: error = %v, want ErrForbidden", name, err)
		}
	}
	page, err := w.reader.CircleHistory(context.Background(), progress.Self(w.student, &w.home), false, progress.Page{Limit: 20})
	if err != nil || len(page.Data) != 1 || page.Data[0].CircleID != w.home {
		t.Fatalf("filtered circles = %+v, %v; want only the home circle", page.Data, err)
	}
}

func TestScope_AttendanceNeverCrossesCirclesForStaff(t *testing.T) {
	w := newAccessWorld(t)
	cases := []struct {
		name, caller string
		other        bool
	}{
		{"teacher sees only the home circle's", w.teacher, false},
		{"student sees their own everywhere", w.student, true},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			recorded := map[string]bool{}
			for _, item := range w.sessions(t, w.scope(t, tc.caller, progress.ViewAll)) {
				recorded[item.CircleID] = item.AttendanceStatus != nil
			}
			if len(recorded) != 2 || !recorded[w.home] || recorded[w.other] != tc.other {
				t.Fatalf("attendance by circle = %v, want home and other=%v", recorded, tc.other)
			}
		})
	}
}

func TestScope_FormerStaffSeeGradesAsOfTheirDeparture(t *testing.T) {
	cases := []struct {
		name          string
		change        func(w *accessWorld)
		grade, notes  string
		updatedAfter  bool
		formerStatus  progress.SurahStatus
		currentStatus progress.SurahStatus
	}{
		{"corrected before leaving", func(w *accessWorld) { w.Regrade(w.earlyID, "repeat", w.cutoff.Add(-time.Hour)) },
			"repeat", "early note", false, progress.StatusNeedsRecap, progress.StatusNeedsRecap},
		{"grade corrected after leaving", func(w *accessWorld) { w.Regrade(w.earlyID, "repeat", w.cutoff.Add(time.Hour)) },
			"", "", true, progress.StatusInProgress, progress.StatusNeedsRecap},
		{"changed later without a history row", func(w *accessWorld) {
			w.Exec(`UPDATE memorization_progress SET grade = 'repeat', updated_at = $2 WHERE id = $1::uuid`, w.earlyID, w.cutoff.Add(time.Hour))
		}, "", "", true, progress.StatusInProgress, progress.StatusNeedsRecap},
		{"untracked grade change, then a tracked note correction", func(w *accessWorld) {
			w.Exec(`UPDATE memorization_progress SET grade = 'repeat' WHERE id = $1::uuid`, w.earlyID)
			w.Exec(`INSERT INTO recitation_grade_changes (queue_entry_id, previous_grade, new_grade, previous_notes, new_notes, changed_by, changed_at)
				SELECT queue_entry_id, grade, grade, notes, 'later note', student_id, $2 FROM memorization_progress WHERE id = $1::uuid`, w.earlyID, w.cutoff.Add(time.Hour))
			w.Exec(`UPDATE memorization_progress SET notes = 'later note', updated_at = $2 WHERE id = $1::uuid`, w.earlyID, w.cutoff.Add(time.Hour))
		}, "", "", true, progress.StatusInProgress, progress.StatusNeedsRecap},
	}
	text := func(value *string) string {
		if value == nil {
			return ""
		}
		return *value
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			w := newAccessWorld(t)
			tc.change(w)
			detail, err := w.reader.SurahDetail(context.Background(), w.scope(t, w.former, progress.ViewCircle), 1, progress.Page{Limit: 20})
			if err != nil || len(detail.Recitations) != 1 {
				t.Fatalf("read Surah detail: %d recitations, %v", len(detail.Recitations), err)
			}
			got := detail.Recitations[0]
			grade := ""
			if got.Grade != nil {
				grade = string(*got.Grade)
			}
			if grade != tc.grade || text(got.Notes) != tc.notes || got.UpdatedAfterAccess != tc.updatedAfter {
				t.Fatalf("grade %q, notes %q, updated after access %v; want %q, %q, %v", grade, text(got.Notes), got.UpdatedAfterAccess, tc.grade, tc.notes, tc.updatedAfter)
			}
			// The status must not reveal a withheld grade.
			if detail.Surah.Status != tc.formerStatus {
				t.Fatalf("former staff status = %s, want %s", detail.Surah.Status, tc.formerStatus)
			}
			if current := w.quranMap(t, w.scope(t, w.teacher, progress.ViewCircle)).Surahs[0].Status; current != tc.currentStatus {
				t.Fatalf("current teacher status = %s, want %s", current, tc.currentStatus)
			}
		})
	}
}

func TestScope_FormerStaffSeeAttendanceAndAssessmentsAsOfTheirDeparture(t *testing.T) {
	w := newAccessWorld(t)
	w.CorrectAttendance(w.earlySessionID, w.student, "late", w.cutoff.Add(-time.Hour))
	w.CorrectAttendance(w.earlySessionID, w.student, "absent", w.cutoff.Add(time.Hour))
	w.Assess(w.home, w.student, w.teacher, 1, "memorized", w.cutoff.Add(time.Hour))

	former := w.sessions(t, w.scope(t, w.former, progress.ViewCircle))
	if len(former) != 1 || former[0].AttendanceStatus == nil || *former[0].AttendanceStatus != "late" {
		t.Fatalf("former staff sessions = %+v, want one late session", former)
	}
	current := w.sessions(t, w.scope(t, w.teacher, progress.ViewCircle))
	if len(current) != 2 || current[1].AttendanceStatus == nil || *current[1].AttendanceStatus != "absent" {
		t.Fatalf("current teacher sessions = %+v, want the early one absent", current)
	}
	if status := w.quranMap(t, w.scope(t, w.former, progress.ViewCircle)).Surahs[0].Status; status != progress.StatusInProgress {
		t.Fatalf("former staff status = %s, reveals a later assessment", status)
	}
	if status := w.quranMap(t, w.scope(t, w.teacher, progress.ViewCircle)).Surahs[0].Status; status != progress.StatusMemorized {
		t.Fatalf("current teacher status = %s, want memorized", status)
	}
}
