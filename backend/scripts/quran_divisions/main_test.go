package main

import (
	"fmt"
	"reflect"
	"strings"
	"testing"
)

func TestSplit_CutsEachRubWhereASurahEnds(t *testing.T) {
	// Invented Surahs of 7, 10, 3, and 5 Ayahs.
	starts := []ayah{{1, 1}, {2, 6}, {4, 1}, {4, 3}}
	want := []segment{
		{1, 1, 7, 1}, {2, 1, 5, 1},
		{2, 6, 10, 2}, {3, 1, 3, 2},
		{4, 1, 2, 3},
		{4, 3, 5, 4},
	}
	if got := split([]int{7, 10, 3, 5}, starts); !reflect.DeepEqual(got, want) {
		t.Fatalf("segments = %v, want %v", got, want)
	}
}

func TestParse_CorrectsOnlyTheKnownStart(t *testing.T) {
	source := func(start106 ayah) []byte {
		var b strings.Builder
		b.WriteString("<quran><suras>" + strings.Repeat(`<sura ayas="300"/>`, surahCount) + "</suras><hizbs>")
		for rub := 1; rub <= rubCount; rub++ {
			start := ayah{Surah: 2, Number: rub}
			if rub == correctedRub {
				start = start106
			}
			fmt.Fprintf(&b, `<quarter index="%d" sura="%d" aya="%d"/>`, rub, start.Surah, start.Number)
		}
		return []byte(b.String() + "</hizbs></quran>")
	}

	_, starts, err := parse(source(fileStart))
	if err != nil || starts[correctedRub-1] != mushafStart || starts[correctedRub-2] != (ayah{2, correctedRub - 1}) {
		t.Fatalf("starts around Rub' 106 = %v, %v", starts, err)
	}
	if _, _, err := parse(source(mushafStart)); err == nil {
		t.Fatal("a file that needs no correction was accepted")
	}
}

func TestSQLRows_NumbersJuzAndHizb(t *testing.T) {
	want := "    (2, 1, 5, 1, 1, 4),\n    (2, 6, 9, 1, 2, 5),\n    (3, 1, 2, 2, 3, 9);\n"
	if got := sqlRows([]segment{{2, 1, 5, 4}, {2, 6, 9, 5}, {3, 1, 2, 9}}); got != want {
		t.Fatalf("rows = %q, want %q", got, want)
	}
}
