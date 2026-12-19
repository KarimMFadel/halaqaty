package progress

import (
	"reflect"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

var testNow = time.Date(2026, 4, 1, 12, 0, 0, 0, time.UTC)

func daysAgo(days int) time.Time { return testNow.AddDate(0, 0, -days) }

func gradePtr(grade queue.Grade) *queue.Grade { return &grade }

func TestMergeRanges(t *testing.T) {
	cases := []struct {
		name string
		in   []AyahRange
		want []AyahRange
	}{
		{"none", nil, []AyahRange{}},
		{"repeat counts once", []AyahRange{{1, 10}, {1, 10}}, []AyahRange{{1, 10}}},
		{"overlap", []AyahRange{{5, 12}, {1, 7}}, []AyahRange{{1, 12}}},
		{"adjacent", []AyahRange{{1, 5}, {6, 9}}, []AyahRange{{1, 9}}},
		{"gap of one stays", []AyahRange{{1, 5}, {7, 9}}, []AyahRange{{1, 5}, {7, 9}}},
		{"contained", []AyahRange{{1, 20}, {3, 4}, {21, 22}}, []AyahRange{{1, 22}}},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := mergeRanges(tc.in); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("mergeRanges(%v) = %v, want %v", tc.in, got, tc.want)
			}
		})
	}
}

// Passes and decisions are newest first, as the queries return them.
func TestSummarizeSurah_Status(t *testing.T) {
	recited := func(days int, kind queue.RoundType, grade *queue.Grade) pass {
		return pass{Range: AyahRange{1, 3}, Type: kind, Grade: grade, CompletedAt: daysAgo(days)}
	}
	decided := func(days int, outcome AssessmentOutcome) decision {
		return decision{Outcome: outcome, AssessedAt: daysAgo(days)}
	}
	cases := []struct {
		name      string
		passes    []pass
		decisions []decision
		want      SurahStatus
	}{
		{"no records", nil, nil, StatusNotStarted},
		{"only a test recitation", []pass{recited(1, queue.RoundTypeTest, gradePtr(queue.GradeExcellent))}, nil, StatusNotStarted},
		{"new memorization", []pass{recited(1, queue.RoundTypeNewMemorization, gradePtr(queue.GradeGood))}, nil, StatusInProgress},
		{"ungraded revision", []pass{recited(1, queue.RoundTypeRevision, nil)}, nil, StatusInRevision},
		{"old revision", []pass{recited(1, queue.RoundTypeOldRevision, nil)}, nil, StatusInRevision},
		{"needs review", []pass{recited(1, queue.RoundTypeRevision, gradePtr(queue.GradeNeedsReview))}, nil, StatusNeedsRecap},
		{"repeat", []pass{recited(1, queue.RoundTypeNewMemorization, gradePtr(queue.GradeRepeat))}, nil, StatusNeedsRecap},
		{"newest recitation decides", []pass{recited(1, queue.RoundTypeRevision, gradePtr(queue.GradeGood)), recited(9, queue.RoundTypeRevision, gradePtr(queue.GradeRepeat))}, nil, StatusInRevision},
		{"newest test is ignored", []pass{recited(1, queue.RoundTypeTest, gradePtr(queue.GradeRepeat)), recited(9, queue.RoundTypeRevision, nil)}, nil, StatusInRevision},
		{"memorized survives a repeat grade", []pass{recited(1, queue.RoundTypeRevision, gradePtr(queue.GradeRepeat))}, []decision{decided(5, OutcomeMemorized)}, StatusMemorized},
		{"needs revision survives a good recitation", []pass{recited(1, queue.RoundTypeRevision, gradePtr(queue.GradeExcellent))}, []decision{decided(5, OutcomeNeedsRevision)}, StatusNeedsRecap},
		{"newest decision wins", nil, []decision{decided(2, OutcomeNeedsRevision), decided(5, OutcomeMemorized)}, StatusNeedsRecap},
		{"deferred keeps the earlier decision", nil, []decision{decided(1, OutcomeDeferred), decided(5, OutcomeMemorized)}, StatusMemorized},
		{"deferred alone changes nothing", []pass{recited(1, queue.RoundTypeRevision, nil)}, []decision{decided(0, OutcomeDeferred)}, StatusInRevision},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			if got := summarizeSurah(Surah{ID: 2, AyahCount: 286}, tc.passes, tc.decisions, testNow).Status; got != tc.want {
				t.Fatalf("status = %s, want %s", got, tc.want)
			}
		})
	}
}

func TestSummarizeSurah_CoverageCountsDistinctAyahsOfEveryType(t *testing.T) {
	passes := []pass{
		{Range: AyahRange{1, 10}, Type: queue.RoundTypeTest, CompletedAt: daysAgo(1)},
		{Range: AyahRange{1, 10}, Type: queue.RoundTypeRevision, CompletedAt: daysAgo(2)},
		{Range: AyahRange{101, 190}, Type: queue.RoundTypeNewMemorization, CompletedAt: daysAgo(3)},
	}
	got := summarizeSurah(Surah{ID: 4, AyahCount: 200}, passes, nil, testNow)
	if got.CoveredAyahs != 100 || got.CoveragePercent != 50 || got.RecitationCount != 3 {
		t.Fatalf("coverage = %d Ayahs, %v%%, %d recitations; want 100, 50%%, 3", got.CoveredAyahs, got.CoveragePercent, got.RecitationCount)
	}
	if got.LastPracticedAt == nil || !got.LastPracticedAt.Equal(daysAgo(1)) {
		t.Fatalf("last practiced = %v, want the newest recitation of any type", got.LastPracticedAt)
	}
}

func TestSummarizeSurah_LastRevisionAndStaleness(t *testing.T) {
	memorized := func(at time.Time) []decision { return []decision{{Outcome: OutcomeMemorized, AssessedAt: at}} }
	revision := func(at time.Time) pass {
		return pass{Range: AyahRange{1, 3}, Type: queue.RoundTypeRevision, CompletedAt: at}
	}
	test := pass{Range: AyahRange{1, 3}, Type: queue.RoundTypeTest, CompletedAt: daysAgo(1)}
	cases := []struct {
		name      string
		passes    []pass
		decisions []decision
		want      *LastRevision
		stale     bool
	}{
		{"revised 29 days ago", []pass{revision(daysAgo(29))}, memorized(daysAgo(60)), &LastRevision{daysAgo(29), RevisionSourceRecitation}, false},
		{"one second short of 30 days", []pass{revision(daysAgo(30).Add(time.Second))}, memorized(daysAgo(60)), &LastRevision{daysAgo(30).Add(time.Second), RevisionSourceRecitation}, false},
		{"revised 30 days ago", []pass{revision(daysAgo(30))}, memorized(daysAgo(60)), &LastRevision{daysAgo(30), RevisionSourceRecitation}, true},
		{"approved 30 days ago, never recited", nil, memorized(daysAgo(30)), &LastRevision{daysAgo(30), RevisionSourceAssessment}, true},
		{"approval newer than the recitation", []pass{revision(daysAgo(50))}, memorized(daysAgo(3)), &LastRevision{daysAgo(3), RevisionSourceAssessment}, false},
		{"a test is not a revision", []pass{test}, memorized(daysAgo(31)), &LastRevision{daysAgo(31), RevisionSourceAssessment}, true},
		{"not memorized", []pass{revision(daysAgo(90))}, nil, nil, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			got := summarizeSurah(Surah{ID: 112, AyahCount: 4}, tc.passes, tc.decisions, testNow)
			if !reflect.DeepEqual(got.LastRevision, tc.want) || got.IsStale != tc.stale {
				t.Fatalf("last revision = %+v, stale %v; want %+v, %v", got.LastRevision, got.IsStale, tc.want, tc.stale)
			}
		})
	}
}

func TestShouldSuggestAssessment(t *testing.T) {
	full := []pass{{Range: AyahRange{1, 4}, Type: queue.RoundTypeRevision, CompletedAt: daysAgo(5)}}
	partial := []pass{{Range: AyahRange{1, 3}, Type: queue.RoundTypeRevision, CompletedAt: daysAgo(5)}}
	cases := []struct {
		name      string
		passes    []pass
		decisions []decision
		want      bool
	}{
		{"full coverage, never assessed", full, nil, true},
		{"partial coverage", partial, nil, false},
		{"already memorized", full, []decision{{OutcomeMemorized, daysAgo(9)}}, false},
		{"recited since needs revision", full, []decision{{OutcomeNeedsRevision, daysAgo(9)}}, true},
		{"deferred after the latest recitation", full, []decision{{OutcomeDeferred, daysAgo(2)}}, false},
		{"no recitations", nil, nil, false},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			summary := summarizeSurah(Surah{ID: 112, AyahCount: 4}, tc.passes, tc.decisions, testNow)
			if got := shouldSuggestAssessment(summary, tc.passes, tc.decisions); got != tc.want {
				t.Fatalf("suggested = %v, want %v", got, tc.want)
			}
		})
	}
}
