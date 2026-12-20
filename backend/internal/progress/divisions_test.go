package progress

import (
	"reflect"
	"testing"
)

// The first division ends inside Surah 2 and the second spans three Surahs.
func TestSummarizeDivisions_SplitsRangesAtBoundaries(t *testing.T) {
	segments := []DivisionSegment{
		{SurahID: 1, FromAyah: 1, ToAyah: 7, Juz: 1, Hizb: 1, Rub: 1},
		{SurahID: 2, FromAyah: 1, ToAyah: 5, Juz: 1, Hizb: 1, Rub: 2},
		{SurahID: 2, FromAyah: 6, ToAyah: 10, Juz: 1, Hizb: 2, Rub: 5},
		{SurahID: 3, FromAyah: 1, ToAyah: 3, Juz: 1, Hizb: 2, Rub: 5},
		{SurahID: 4, FromAyah: 1, ToAyah: 2, Juz: 2, Hizb: 3, Rub: 9},
	}
	recited := func(ranges ...AyahRange) []pass {
		passes := []pass{}
		for _, r := range ranges {
			passes = append(passes, pass{Range: r})
		}
		return passes
	}
	passes := map[int][]pass{2: recited(AyahRange{4, 7}, AyahRange{5, 6}, AyahRange{10, 10}), 4: recited(AyahRange{1, 2})}
	cases := []struct {
		level DivisionLevel
		want  []DivisionCoverage
	}{
		{DivisionJuz, []DivisionCoverage{{1, &juzNames[0], 20, 5, 25}, {2, &juzNames[1], 2, 2, 100}}},
		{DivisionHizb, []DivisionCoverage{{1, nil, 12, 2, 100.0 / 6}, {2, nil, 8, 3, 37.5}, {3, nil, 2, 2, 100}}},
		{DivisionRub, []DivisionCoverage{{1, nil, 7, 0, 0}, {2, nil, 5, 2, 40}, {5, nil, 8, 3, 37.5}, {9, nil, 2, 2, 100}}},
	}
	for _, tc := range cases {
		t.Run(string(tc.level), func(t *testing.T) {
			if got := summarizeDivisions(tc.level, segments, passes); !reflect.DeepEqual(got, tc.want) {
				t.Fatalf("divisions = %+v, want %+v", got, tc.want)
			}
		})
	}
}

func TestJuzNames_AreThirtyDistinctNames(t *testing.T) {
	seen := map[string]bool{"": true}
	for i, name := range juzNames {
		if seen[name] {
			t.Errorf("Juz %d name %q is empty or repeated", i+1, name)
		}
		seen[name] = true
	}
}
