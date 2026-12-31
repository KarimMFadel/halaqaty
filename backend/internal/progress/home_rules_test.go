package progress

import (
	"reflect"
	"slices"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

var homeNow = time.Date(2027, 1, 7, 16, 0, 0, 0, time.UTC)

func homeDaysAgo(days int) time.Time { return homeNow.AddDate(0, 0, -days) }

// graded is a recitation of Ayahs first to last, counted from the start of the
// Quran, that many days ago.
func graded(id string, first, last int, grade queue.Grade, days int) gradedRecitation {
	return gradedRecitation{ID: id, First: first, Last: last, Grade: grade, CompletedAt: homeDaysAgo(days)}
}

func passageID(p *Passage) string {
	if p == nil {
		return ""
	}
	return p.RecitationID
}

func passageGrades(p *Passage) []queue.Grade {
	if p == nil {
		return nil
	}
	grades := []queue.Grade{}
	for _, step := range p.Steps {
		grades = append(grades, step.Grade)
	}
	return grades
}

func TestSamePassage_SharesHalfOfEach(t *testing.T) {
	// Al-Mulk is Ayahs 5242 to 5271, and Al-Qalam follows it.
	cases := []struct {
		name           string
		a, b, c, d     int
		want, contains bool
	}{
		{"equal", 1, 10, 1, 10, true, true},
		{"moved a little", 1, 10, 3, 12, true, false},
		{"exactly half", 1, 10, 6, 15, true, false},
		{"less than half", 1, 10, 7, 16, false, false},
		{"across two Surahs", 5260, 5280, 5262, 5284, true, false},
		{"a page inside a Juz'", 1, 148, 20, 30, false, true},
		{"apart", 1, 10, 20, 30, false, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			a, b := graded("a", tc.a, tc.b, queue.GradeGood, 0), graded("b", tc.c, tc.d, queue.GradeGood, 1)
			if a.samePassage(b) != tc.want || b.samePassage(a) != tc.want {
				t.Errorf("same passage = %v and %v, want %v", a.samePassage(b), b.samePassage(a), tc.want)
			}
			if a.contains(b) != tc.contains {
				t.Errorf("contains = %v, want %v", a.contains(b), tc.contains)
			}
		})
	}
}

func TestWeakGrade_StandsUntilTheSamePassageOrALongerOneIsNotWeak(t *testing.T) {
	weak, repeat, acceptable, good := queue.GradeNeedsReview, queue.GradeRepeat, queue.GradeAcceptable, queue.GradeGood
	cases := []struct {
		name string
		// newest first
		recitations []gradedRecitation
		want        string
		grades      []queue.Grade
	}{
		{"nothing recited", nil, "", nil},
		{"one weak grade", []gradedRecitation{graded("w", 1, 10, weak, 3)}, "w", []queue.Grade{weak}},
		{"with two grades before it, and no more", []gradedRecitation{
			graded("w", 1, 10, repeat, 3), graded("x", 30, 40, good, 4), graded("b", 2, 10, acceptable, 5), graded("c", 1, 9, good, 9), graded("d", 1, 10, good, 20),
		}, "w", []queue.Grade{good, acceptable, repeat}},
		{"the newest of two", []gradedRecitation{graded("w", 20, 30, repeat, 1), graded("x", 1, 10, weak, 3)}, "w", []queue.Grade{repeat}},
		{"cleared on the same passage", []gradedRecitation{graded("g", 1, 10, acceptable, 1), graded("w", 1, 10, weak, 3)}, "", nil},
		{"cleared by the whole Surah", []gradedRecitation{graded("g", 1, 60, good, 1), graded("w", 1, 10, weak, 3)}, "", nil},
		{"not cleared by a neighbour", []gradedRecitation{graded("g", 9, 18, good, 1), graded("w", 1, 10, weak, 3)}, "w", []queue.Grade{weak}},
		{"30 days old", []gradedRecitation{graded("w", 1, 10, weak, 30)}, "", nil},
		{"29 days old", []gradedRecitation{graded("w", 1, 10, weak, 29)}, "w", []queue.Grade{weak}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := findWeakGrade(tc.recitations, homeNow)
			if passageID(got) != tc.want || !reflect.DeepEqual(passageGrades(got), tc.grades) {
				t.Fatalf("weak grade = %q %v, want %q %v", passageID(got), passageGrades(got), tc.want, tc.grades)
			}
		})
	}
}

func TestImprovement_IsTheLatestGradeOfItsPassageAndBetterThanTheOneBefore(t *testing.T) {
	repeat, acceptable, good, excellent := queue.GradeRepeat, queue.GradeAcceptable, queue.GradeGood, queue.GradeExcellent
	cases := []struct {
		name        string
		recitations []gradedRecitation
		want        string
		grades      []queue.Grade
	}{
		{"improved", []gradedRecitation{graded("i", 1, 10, good, 1), graded("b", 1, 10, repeat, 8)}, "i", []queue.Grade{repeat, good}},
		{"a first grade", []gradedRecitation{graded("i", 1, 10, good, 1)}, "", nil},
		{"the same grade again", []gradedRecitation{graded("i", 1, 10, good, 1), graded("b", 1, 10, good, 8)}, "", nil},
		{"fell but is not weak", []gradedRecitation{graded("i", 1, 10, good, 1), graded("b", 1, 10, excellent, 8)}, "", nil},
		{"improved, then fell", []gradedRecitation{graded("f", 1, 10, good, 1), graded("i", 1, 10, excellent, 4), graded("b", 1, 10, acceptable, 8)}, "", nil},
		{"improved, then became weak", []gradedRecitation{graded("f", 1, 10, repeat, 1), graded("i", 1, 10, excellent, 4), graded("b", 1, 10, acceptable, 8)}, "", nil},
		{"better but still weak", []gradedRecitation{graded("i", 1, 10, queue.GradeNeedsReview, 1), graded("b", 1, 10, repeat, 8)}, "", nil},
		{"an older one, when the newest did not improve", []gradedRecitation{
			graded("n", 30, 40, good, 1), graded("i", 1, 10, good, 4), graded("b", 1, 10, repeat, 8),
		}, "i", []queue.Grade{repeat, good}},
		{"30 days old", []gradedRecitation{graded("i", 1, 10, good, 30), graded("b", 1, 10, repeat, 40)}, "", nil},
		{"compared with a grade older than 30 days", []gradedRecitation{graded("i", 1, 10, good, 1), graded("b", 1, 10, repeat, 90)}, "i", []queue.Grade{repeat, good}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := findImprovement(tc.recitations, homeNow)
			if passageID(got) != tc.want || !reflect.DeepEqual(passageGrades(got), tc.grades) {
				t.Fatalf("improvement = %q %v, want %q %v", passageID(got), passageGrades(got), tc.want, tc.grades)
			}
		})
	}
}

func TestSteps_AreNotChainedFromOneNeighbourToTheNext(t *testing.T) {
	recitations := []gradedRecitation{
		graded("i", 1, 10, queue.GradeExcellent, 1), graded("near", 6, 15, queue.GradeGood, 5), graded("far", 11, 20, queue.GradeRepeat, 9),
	}
	got := findImprovement(recitations, homeNow)
	if want := []queue.Grade{queue.GradeGood, queue.GradeExcellent}; !reflect.DeepEqual(passageGrades(got), want) {
		t.Fatalf("steps = %v, want %v without the far passage", passageGrades(got), want)
	}
}

func TestProof_ShowsAnotherPassageThatWasWeakAndIsGoodNow(t *testing.T) {
	weakNow := graded("weak", 200, 210, queue.GradeRepeat, 1)
	cases := []struct {
		name        string
		recitations []gradedRecitation
		want        string
		grades      []queue.Grade
	}{
		{"keeps its weak grade after three better ones", []gradedRecitation{weakNow,
			graded("p", 1, 10, queue.GradeExcellent, 40), graded("b", 1, 10, queue.GradeGood, 50), graded("c", 1, 10, queue.GradeAcceptable, 60), graded("d", 1, 10, queue.GradeRepeat, 70),
		}, "p", []queue.Grade{queue.GradeRepeat, queue.GradeExcellent}},
		{"never weak", []gradedRecitation{weakNow, graded("p", 1, 10, queue.GradeExcellent, 40), graded("b", 1, 10, queue.GradeAcceptable, 50)}, "", nil},
		{"only acceptable now", []gradedRecitation{weakNow, graded("p", 1, 10, queue.GradeAcceptable, 40), graded("b", 1, 10, queue.GradeRepeat, 50)}, "", nil},
		{"good once, acceptable now", []gradedRecitation{weakNow, graded("n", 1, 10, queue.GradeAcceptable, 30), graded("p", 1, 10, queue.GradeGood, 40), graded("b", 1, 10, queue.GradeRepeat, 50)}, "", nil},
		{"the weak passage itself", []gradedRecitation{weakNow, graded("p", 204, 214, queue.GradeGood, 40), graded("b", 204, 214, queue.GradeRepeat, 50)}, "", nil},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := findProof(tc.recitations, homeNow)
			if passageID(got) != tc.want || !reflect.DeepEqual(passageGrades(got), tc.grades) {
				t.Fatalf("proof = %q %v, want %q %v", passageID(got), passageGrades(got), tc.want, tc.grades)
			}
		})
	}
	if got := findProof(cases[0].recitations[1:], homeNow); got != nil {
		t.Fatalf("proof without a weak grade = %+v, want none", got)
	}
}

func TestMilestone_PrefersTheSurahNearestToItsEnd(t *testing.T) {
	surah := func(id, count, covered, days int, status SurahStatus) SurahProgress {
		at := homeDaysAgo(days)
		return SurahProgress{SurahID: id, AyahCount: count, CoveredAyahs: covered, LastPracticedAt: &at, Status: status}
	}
	cases := []struct {
		name      string
		surahs    []SurahProgress
		completes int
		want      int
	}{
		{"fewest Ayahs left", []SurahProgress{surah(70, 44, 38, 9, StatusInProgress), surah(71, 28, 14, 1, StatusInProgress)}, 0, 70},
		{"half recited beats a recent start", []SurahProgress{surah(2, 286, 5, 1, StatusInProgress), surah(71, 28, 14, 30, StatusInProgress)}, 0, 71},
		{"the latest, when none is half recited", []SurahProgress{surah(2, 286, 100, 9, StatusInProgress), surah(3, 200, 5, 1, StatusInProgress)}, 0, 3},
		{"not the one the assignment completes", []SurahProgress{surah(70, 44, 43, 1, StatusInProgress), surah(71, 28, 14, 1, StatusInProgress)}, 70, 71},
		{"not a memorized one", []SurahProgress{surah(70, 44, 43, 1, StatusMemorized)}, 0, 0},
		{"not a complete one or an untouched one", []SurahProgress{surah(70, 44, 44, 1, StatusInProgress), {SurahID: 71, AyahCount: 28}}, 0, 0},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := findMilestone(tc.surahs, tc.completes)
			if (got == nil) != (tc.want == 0) || (got != nil && got.SurahID != tc.want) {
				t.Fatalf("milestone = %+v, want Surah %d", got, tc.want)
			}
		})
	}
}

func TestCompletedSurah_IsTheFirstThatTheOpenPartsFinish(t *testing.T) {
	surahs := []Surah{{ID: 67, AyahCount: 30}, {ID: 68, AyahCount: 52}, {ID: 69, AyahCount: 52}}
	covered := func(ranges ...AyahRange) []pass {
		passes := []pass{}
		for _, r := range ranges {
			passes = append(passes, pass{Range: r})
		}
		return passes
	}
	end := 69
	whole := AssignmentPart{Range: AssignedRange{SurahID: 67, FromAyah: 1, ToAyah: 30}, Rest: &AssignedRange{SurahID: 67, FromAyah: 23, ToAyah: 30}}
	across := AssignmentPart{Range: AssignedRange{SurahID: 67, FromAyah: 23, ToSurahID: &end, ToAyah: 5}}
	cases := []struct {
		name   string
		passes map[int][]pass
		parts  []AssignmentPart
		want   int
	}{
		{"what is left finishes it", map[int][]pass{67: covered(AyahRange{1, 22})}, []AssignmentPart{whole}, 67},
		{"a gap stays", map[int][]pass{67: covered(AyahRange{1, 20})}, []AssignmentPart{whole}, 0},
		{"complete already", map[int][]pass{67: covered(AyahRange{1, 30})}, []AssignmentPart{whole}, 0},
		{"a whole Surah in the middle of a range", map[int][]pass{67: covered(AyahRange{1, 30})}, []AssignmentPart{across}, 68},
		{"two parts together", map[int][]pass{}, []AssignmentPart{
			{Range: AssignedRange{SurahID: 69, FromAyah: 1, ToAyah: 30}}, {Range: AssignedRange{SurahID: 69, FromAyah: 31, ToAyah: 52}},
		}, 69},
		{"no assignment", map[int][]pass{67: covered(AyahRange{1, 22})}, nil, 0},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := completedSurah(surahs, tc.passes, tc.parts); got != tc.want {
				t.Fatalf("completes Surah %d, want %d", got, tc.want)
			}
		})
	}
}

func TestRevisionAges_CountEachMemorizedSurahOnce(t *testing.T) {
	surahs := []SurahProgress{{Status: StatusInProgress}, {Status: StatusNotStarted}}
	if got := countRevisionAges(surahs, homeNow); got != nil {
		t.Fatalf("ages without a memorized Surah = %+v, want none", got)
	}
	for _, days := range []int{0, 7, 8, 14, 15, 21, 22, 29, 30, 90} {
		surahs = append(surahs, SurahProgress{
			Status: StatusMemorized, LastRevision: &LastRevision{At: homeDaysAgo(days)}, IsStale: days >= 30,
		})
	}
	partOfADay := homeNow.Add(5 * time.Hour)
	if got, want := countRevisionAges(surahs, partOfADay), (RevisionAges{UpTo7: 2, UpTo14: 2, UpTo21: 2, Under30: 2, Stale: 2}); got == nil || *got != want {
		t.Fatalf("ages = %+v, want %+v", got, want)
	}
}

func TestSteadySessions_CountAttendedOnesUntilOneWithoutARecitation(t *testing.T) {
	attended, silent, absent := sessionFacts{Attended: true, RecitationCount: 1}, sessionFacts{Attended: true}, sessionFacts{}
	run := func(oldestFirst ...sessionFacts) int {
		if count := countSteadySessions(oldestFirst); count != nil {
			return *count
		}
		return 0
	}
	if got := run(silent, attended, attended, absent, attended); got != 3 {
		t.Errorf("run with an absence = %d, want 3: absences are not counted against anyone", got)
	}
	if got := run(attended, attended, attended, silent, attended, attended); got != 0 {
		t.Errorf("run of two = %d, want none", got)
	}
	if got := run(slices.Repeat([]sessionFacts{attended}, 12)...); got != 10 {
		t.Errorf("run of twelve = %d, want 10", got)
	}
}
