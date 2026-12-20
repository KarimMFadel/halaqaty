//go:build integration

package integration

import (
	"encoding/json"
	"fmt"
	"reflect"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// longRangeWorld has one student with one session a day.
type longRangeWorld struct {
	*progressAPI
	teacher, student, circle string
}

func newLongRangeWorld(t *testing.T) *longRangeWorld {
	t.Helper()
	a := newProgressAPI(t)
	w := &longRangeWorld{progressAPI: a, teacher: a.User("Teacher"), student: a.User("Student")}
	w.circle = a.Circle("Circle", w.teacher)
	a.Join(w.circle, w.student, "student")
	return w
}

// recite stores one turn and returns its record ID.
func (w *longRangeWorld) recite(days int, r testsupport.Recitation) string {
	r.SessionID, r.StudentID, r.CompletedAt = w.Session(w.circle, w.daysBefore(days)), w.student, w.daysBefore(days)
	return w.Recite(r)
}

func juzAmma(grade string) testsupport.Recitation {
	return testsupport.Recitation{Surah: 78, From: 1, ToSurah: 114, To: 6, Type: "revision", Grade: grade}
}

// path is the student's progress as staff of the circle see it.
func (w *longRangeWorld) path(suffix string) string {
	return "/circles/" + w.circle + "/progress/" + w.student + suffix
}

// describeSurahs lists every started Surah as "id status covered/total xcount".
func describeSurahs(quranMap progress.QuranMap) []string {
	got := []string{}
	for _, s := range quranMap.Surahs {
		if s.RecitationCount > 0 {
			got = append(got, fmt.Sprintf("%d %s %d/%d x%d", s.SurahID, s.Status, s.CoveredAyahs, s.AyahCount, s.RecitationCount))
		}
	}
	return got
}

func describeRecitation(r progress.Recitation) string {
	end := ""
	if r.ToSurahID != nil {
		end = fmt.Sprintf("%d %s %s ", *r.ToSurahID, *r.ToSurahNameArabic, *r.ToSurahNameTransliterated)
	}
	return fmt.Sprintf("%d %s %s %d to %s%d", r.SurahID, r.SurahNameArabic, r.SurahNameTransliterated, r.FromAyah, end, r.ToAyah)
}

// QS 71: one turn, one grade, and full coverage of every Surah in it.
func TestLongRange_JuzIsOneRecitationThatCoversEverySurah(t *testing.T) {
	w := newLongRangeWorld(t)
	w.recite(3, juzAmma("good"))

	covered, ayahs := 0, 0
	for _, s := range readProgress[progress.QuranMap](t, w.progressAPI, w.student, "/students/me/progress").Surahs {
		inside := s.SurahID >= 78
		if (s.CoveragePercent == 100) != inside || (s.RecitationCount == 1) != inside || (s.Status == progress.StatusInRevision) != inside {
			t.Errorf("Surah %d: %+v", s.SurahID, s)
		}
		if inside {
			covered, ayahs = covered+1, ayahs+s.AyahCount
		}
	}
	if covered != 37 {
		t.Fatalf("%d Surahs covered, want 37", covered)
	}

	history := readProgress[progress.SessionHistoryPage](t, w.progressAPI, w.student, "/students/me/sessions/history")
	if len(history.Data) != 1 || len(history.Data[0].Recitations) != 1 {
		t.Fatalf("history = %+v, want one session with one recitation", history.Data)
	}
	const want = "78 النبأ An-Naba 1 to 114 الناس An-Nas 6"
	if got := describeRecitation(history.Data[0].Recitations[0]); got != want {
		t.Fatalf("recitation = %q, want %q", got, want)
	}
	stats := readProgress[progress.Stats](t, w.progressAPI, w.student, "/students/me/progress/stats").Totals
	if stats.RecitationCount != 1 || stats.RecitedAyahs != ayahs {
		t.Fatalf("statistics count %d recitations and %d Ayahs, want 1 and %d", stats.RecitationCount, stats.RecitedAyahs, ayahs)
	}
}

// QS 72, and the edges of each part.
func TestLongRange_CoversOnlyWhatWasRecited(t *testing.T) {
	w := newLongRangeWorld(t)
	w.recite(5, testsupport.Recitation{Surah: 78, From: 30, ToSurah: 80, To: 20, Grade: "good"})
	w.recite(4, testsupport.Recitation{Surah: 78, From: 1, To: 10, Grade: "good"})

	got := describeSurahs(readProgress[progress.QuranMap](t, w.progressAPI, w.student, "/students/me/progress"))
	if want := []string{"78 in_progress 21/40 x2", "79 in_progress 46/46 x1", "80 in_progress 20/42 x1"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("map = %v, want %v", got, want)
	}
	for surah, want := range map[int][]progress.AyahRange{
		78: {{FromAyah: 1, ToAyah: 10}, {FromAyah: 30, ToAyah: 40}}, 79: {{FromAyah: 1, ToAyah: 46}}, 80: {{FromAyah: 1, ToAyah: 20}}, 81: {},
	} {
		detail := readProgress[progress.SurahDetail](t, w.progressAPI, w.student, fmt.Sprintf("/students/me/progress/surahs/%d", surah))
		if !reflect.DeepEqual(detail.CoveredRanges, want) {
			t.Errorf("Surah %d covered ranges = %v, want %v", surah, detail.CoveredRanges, want)
		}
	}
	stats := readProgress[progress.Stats](t, w.progressAPI, w.student, "/students/me/progress/stats").Totals
	if stats.RecitationCount != 2 || stats.RecitedAyahs != 11+46+20+10 {
		t.Fatalf("statistics = %d recitations and %d Ayahs, want 2 and 87", stats.RecitationCount, stats.RecitedAyahs)
	}
}

func TestLongRange_MiddleSurahListsTheWholeTurn(t *testing.T) {
	w := newLongRangeWorld(t)
	long := w.recite(5, juzAmma("good"))
	short := w.recite(4, testsupport.Recitation{Surah: 90, From: 1, To: 5, Grade: "good"})
	for surah, want := range map[int][]string{77: {}, 78: {long}, 90: {short, long}, 114: {long}} {
		detail := readProgress[progress.SurahDetail](t, w.progressAPI, w.teacher, w.path(fmt.Sprintf("/surahs/%d", surah)))
		got := []string{}
		for _, r := range detail.Recitations {
			got = append(got, r.ID)
			if r.ID == long && (r.SurahID != 78 || r.ToSurahID == nil || *r.ToSurahID != 114) {
				t.Errorf("Surah %d shows %s, want the full range", surah, describeRecitation(r))
			}
		}
		if !reflect.DeepEqual(got, want) {
			t.Errorf("Surah %d lists %v, want %v", surah, got, want)
		}
		if detail.AssessmentSuggested != (surah >= 78) {
			t.Errorf("Surah %d suggests an assessment = %t", surah, detail.AssessmentSuggested)
		}
	}
}

// A long turn is the latest recitation of a Surah only until a later turn
// covers that Surah.
func TestLongRange_LaterTurnDecidesOnlyItsOwnSurahs(t *testing.T) {
	w := newLongRangeWorld(t)
	w.recite(5, testsupport.Recitation{Surah: 78, From: 1, ToSurah: 80, To: 42, Type: "revision", Grade: "repeat"})
	w.recite(4, testsupport.Recitation{Surah: 79, From: 1, To: 5, Type: "new_memorization", Grade: "good"})
	got := describeSurahs(readProgress[progress.QuranMap](t, w.progressAPI, w.student, "/students/me/progress"))
	if want := []string{"78 needs_recap 40/40 x1", "79 in_progress 46/46 x2", "80 needs_recap 42/42 x1"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("map = %v, want %v", got, want)
	}
}

func TestLongRange_CountsTowardEveryDivision(t *testing.T) {
	w := newLongRangeWorld(t)
	w.Exec(syntheticDivisions)
	w.recite(3, testsupport.Recitation{Surah: 1, From: 1, ToSurah: 2, To: 45, Grade: "good"})
	covered := 0
	for _, division := range readProgress[progress.DivisionCoverageList](t, w.progressAPI, w.student, "/students/me/progress/divisions?level=rub").Data {
		covered += division.CoveredAyahs
	}
	if covered != 7+45 {
		t.Fatalf("divisions cover %d Ayahs, want 52", covered)
	}
}

func TestLongRange_FormerStaffCutoffAppliesBeforeTheSplit(t *testing.T) {
	w := newLongRangeWorld(t)
	former := w.User("Former")
	w.FormerStaff(w.circle, former, w.daysBefore(10))
	early := w.recite(20, testsupport.Recitation{Surah: 78, From: 1, ToSurah: 80, To: 42, Type: "revision", Grade: "good"})
	w.recite(5, testsupport.Recitation{Surah: 79, From: 1, ToSurah: 82, To: 19, Type: "revision", Grade: "good"})
	w.Regrade(early, "repeat", w.daysBefore(2))

	// The later turn is hidden in every Surah, and the later grade moves none.
	got := describeSurahs(readProgress[progress.QuranMap](t, w.progressAPI, former, w.path("")))
	if want := []string{"78 in_revision 40/40 x1", "79 in_revision 46/46 x1", "80 in_revision 42/42 x1"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("former staff map = %v, want %v", got, want)
	}
	detail := readProgress[progress.SurahDetail](t, w.progressAPI, former, w.path("/surahs/79"))
	if len(detail.Recitations) != 1 || detail.Recitations[0].Grade != nil || !detail.Recitations[0].UpdatedAfterAccess {
		t.Fatalf("former staff recitations of a middle Surah = %+v, want the early turn without its grade", detail.Recitations)
	}
	if rows := readProgress[progress.SurahInsights](t, w.progressAPI, former, "/circles/"+w.circle+"/surah-insights").Data; len(rows) != 0 {
		t.Fatalf("former staff insights = %+v, want none", rows)
	}
	got = describeSurahs(readProgress[progress.QuranMap](t, w.progressAPI, w.teacher, w.path("")))
	if want := []string{"78 needs_recap 40/40 x1", "79 in_revision 46/46 x2", "80 in_revision 42/42 x2", "81 in_revision 29/29 x1", "82 in_revision 19/19 x1"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("teacher map = %v, want %v", got, want)
	}
}

// Karim has not decided how one weak grade on a long range affects each Surah
// (ADR-033, open point 1). Until then every covered Surah carries the turn's
// grade; recitation_parts in scope_queries.go says where to change it.
func TestLongRange_WeakGradeCountsForEveryCoveredSurah(t *testing.T) {
	w := newLongRangeWorld(t)
	w.recite(5, testsupport.Recitation{Surah: 78, From: 1, ToSurah: 80, To: 20, Grade: "needs_review"})
	w.recite(4, testsupport.Recitation{Surah: 79, From: 1, To: 5, Grade: "repeat"})
	got := [][2]int{}
	for _, row := range readProgress[progress.SurahInsights](t, w.progressAPI, w.teacher, "/circles/"+w.circle+"/surah-insights").Data {
		got = append(got, [2]int{row.SurahID, row.WeakGradeCount})
	}
	if want := [][2]int{{79, 2}, {78, 1}, {80, 1}}; !reflect.DeepEqual(got, want) {
		t.Fatalf("surah, weak grades = %v, want %v", got, want)
	}
}

func TestLongRange_OneSurahRecitationKeepsItsFields(t *testing.T) {
	w := newLongRangeWorld(t)
	for _, tc := range []struct {
		name string
		in   testsupport.Recitation
		want bool
	}{
		{"one Surah", testsupport.Recitation{Surah: 78, From: 1, To: 40}, false},
		{"across Surahs", juzAmma("good"), true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			rec := w.get(w.student, "/students/me/recitations/"+w.recite(3, tc.in))
			var fields map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &fields); err != nil {
				t.Fatalf("decode %d %s: %v", rec.Code, rec.Body, err)
			}
			for _, key := range []string{"to_surah_id", "to_surah_name_arabic", "to_surah_name_transliterated"} {
				if _, present := fields[key]; present != tc.want {
					t.Errorf("%s present = %t, want %t in %s", key, present, tc.want, strings.TrimSpace(rec.Body.String()))
				}
			}
		})
	}
}
