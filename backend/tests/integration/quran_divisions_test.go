//go:build integration

package integration

import (
	"context"
	"os"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const (
	migration027Up   = "000027_quran_divisions.up.sql"
	migration027Down = "000027_quran_divisions.down.sql"
	quranAyahs       = 6236
)

// syntheticDivisions replaces every segment with INVENTED boundaries: a Rub'
// starts every 26 Ayahs, whatever the Surah. They are not Mushaf divisions and
// must never be used as seed data.
const syntheticDivisions = `
DELETE FROM quran_divisions;
INSERT INTO quran_divisions (surah_id, from_ayah, to_ayah, juz_number, hizb_number, rub_number)
SELECT surah_id, MIN(ayah), MAX(ayah), (rub + 7) / 8, (rub + 3) / 4, rub
FROM (
    SELECT s.id AS surah_id, ayah, (ROW_NUMBER() OVER (ORDER BY s.id, ayah) - 1) / 26 + 1 AS rub
    FROM quran_surahs s CROSS JOIN generate_series(1, s.ayah_count) AS ayah
) ayahs
GROUP BY surah_id, rub
ORDER BY surah_id, MIN(ayah)`

// segmentFacts describes the stored segments, with one row per Ayah.
const segmentFacts = `
WITH expanded AS (
    SELECT d.*, ayah FROM quran_divisions d CROSS JOIN generate_series(d.from_ayah, d.to_ayah) AS ayah
),
ordered AS (
    SELECT rub_number, LAG(rub_number, 1, 0) OVER (ORDER BY surah_id, from_ayah) AS previous_rub FROM quran_divisions
)
SELECT (SELECT COUNT(*) FROM expanded),
       (SELECT COUNT(*) FROM quran_surahs s CROSS JOIN generate_series(1, s.ayah_count) AS ayah
        WHERE EXISTS (SELECT 1 FROM expanded e WHERE e.surah_id = s.id AND e.ayah = ayah.ayah)),
       (SELECT COUNT(DISTINCT juz_number) FROM quran_divisions),
       (SELECT COUNT(DISTINCT hizb_number) FROM quran_divisions),
       (SELECT COUNT(DISTINCT rub_number) FROM quran_divisions),
       (SELECT COUNT(*) FROM quran_divisions WHERE hizb_number <> (rub_number + 3) / 4 OR juz_number <> (rub_number + 7) / 8),
       (SELECT COUNT(*) FROM ordered WHERE rub_number NOT IN (previous_rub, previous_rub + 1))`

type divisionFacts struct {
	Ayahs, CoveredSurahAyahs, Juz, Hizb, Rub, Misnested, OutOfOrder int
}

func (f *staffPeriodFixture) divisionFacts(t *testing.T) divisionFacts {
	t.Helper()
	var got divisionFacts
	if err := f.pool.QueryRow(context.Background(), segmentFacts).
		Scan(&got.Ayahs, &got.CoveredSurahAyahs, &got.Juz, &got.Hizb, &got.Rub, &got.Misnested, &got.OutOfOrder); err != nil {
		t.Fatal(err)
	}
	return got
}

// Equal totals mean that no Ayah is missing, repeated, or outside its Surah.
var completeDivisions = divisionFacts{Ayahs: quranAyahs, CoveredSurahAyahs: quranAyahs, Juz: 30, Hizb: 60, Rub: 240}

func newDivisionsMigrationFixture(t *testing.T) *staffPeriodFixture {
	t.Helper()
	f := newStaffPeriodFixture(t)
	for _, file := range []string{migration025Up, migration026Up, migration027Up} {
		f.migrate(t, file)
	}
	return f
}

// releaseCheckEnv turns a skip for missing release data into a failure. Run it
// with "make release-check".
const releaseCheckEnv = "RELEASE_CHECK"

// Every migration runs, because the boundaries arrive in one after 000027.
func TestQuranDivisionsRelease_BoundariesCoverEveryAyahOnce(t *testing.T) {
	releasing := os.Getenv(releaseCheckEnv) == "1"
	if releasing && os.Getenv("DATABASE_URL") == "" {
		t.Fatal("the release check requires DATABASE_URL")
	}
	f := &staffPeriodFixture{pool: testsupport.NewProgressFixture(t).Pool}
	got := f.divisionFacts(t)
	if got == (divisionFacts{}) {
		const missing = "quran_divisions is empty: the verified boundaries have no migration yet (T058)"
		if releasing {
			t.Fatal("do not release: " + missing)
		}
		t.Skip(missing)
	}
	if got != completeDivisions {
		t.Fatalf("segments = %+v, want %+v", got, completeDivisions)
	}
	// The Medina Mushaf starts Rub' 106 one Ayah before the Tanzil file does.
	var endOf105, startOf106 string
	if err := f.pool.QueryRow(context.Background(), `
		SELECT (SELECT surah_id || ':' || to_ayah FROM quran_divisions WHERE rub_number = 105 ORDER BY surah_id DESC, to_ayah DESC LIMIT 1),
		       (SELECT surah_id || ':' || from_ayah FROM quran_divisions WHERE rub_number = 106 ORDER BY surah_id, from_ayah LIMIT 1)`).
		Scan(&endOf105, &startOf106); err != nil {
		t.Fatal(err)
	}
	if endOf105 != "15:48" || startOf106 != "15:49" {
		t.Fatalf("Rub' 105 ends at %s and Rub' 106 starts at %s, want 15:48 and 15:49", endOf105, startOf106)
	}
}

// The completeness check above must accept a full split and notice a broken one.
func TestQuranDivisions_CompletenessCheckNoticesBrokenSegments(t *testing.T) {
	f := newDivisionsMigrationFixture(t)
	for _, tc := range []struct {
		name, change string
		complete     bool
	}{
		{"complete", `SELECT 1`, true},
		{"missing segment", `DELETE FROM quran_divisions WHERE surah_id = 1`, false},
		{"repeated Ayah", `UPDATE quran_divisions SET to_ayah = to_ayah + 1 WHERE surah_id = 2 AND from_ayah = 1`, false},
		{"wrong Juz", `UPDATE quran_divisions SET juz_number = 2 WHERE surah_id = 1`, false},
		{"Rub' out of order", `UPDATE quran_divisions SET rub_number = 4 - rub_number WHERE rub_number IN (1, 3)`, false},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f.exec(t, syntheticDivisions)
			f.exec(t, tc.change)
			if got := f.divisionFacts(t); (got == completeDivisions) != tc.complete {
				t.Fatalf("segments = %+v, want complete = %t", got, tc.complete)
			}
		})
	}
}

func TestQuranDivisionsMigration_UpDownUp(t *testing.T) {
	f := newDivisionsMigrationFixture(t)
	f.migrate(t, migration027Down)
	var table *string
	if err := f.pool.QueryRow(context.Background(), `SELECT to_regclass('quran_divisions')::text`).Scan(&table); err != nil || table != nil {
		t.Fatalf("table after down = %v, error %v; want none", table, err)
	}
	f.migrate(t, migration027Up)
	f.exec(t, syntheticDivisions)
}

// The app treats an empty list as a failed load, so it must be a list, not null.
func TestQuranDivisions_MissingBoundariesAreEmptyLists(t *testing.T) {
	a := newProgressAPI(t)
	a.Exec(`DELETE FROM quran_divisions`)
	student := a.User("Student")
	for path, want := range map[string]string{
		"/quran/divisions": `"segments":[]`, "/students/me/progress/divisions": `"data":[]`,
	} {
		if rec := a.get(student, path); rec.Code != 200 || !strings.Contains(rec.Body.String(), want) {
			t.Errorf("GET %s = %d %s, want 200 with %s", path, rec.Code, rec.Body, want)
		}
	}
}

func TestQuranDivisions_ListsSegmentsInMushafOrder(t *testing.T) {
	a := newProgressAPI(t)
	a.Exec(syntheticDivisions)
	got := readProgress[progress.QuranDivisions](t, a, a.User("Anyone"), "/quran/divisions")
	if len(got.JuzNames) != 30 || len(got.Segments) == 0 {
		t.Fatalf("%d Juz names and %d segments, want 30 and some", len(got.JuzNames), len(got.Segments))
	}
	surah, ayah, total := 1, 0, 0
	for _, segment := range got.Segments {
		if segment.SurahID != surah {
			surah, ayah = surah+1, 0
		}
		if segment.SurahID != surah || segment.FromAyah != ayah+1 || segment.SurahNameArabic == "" || segment.SurahNameTransliterated == "" {
			t.Fatalf("segment %+v does not follow %d:%d", segment, surah, ayah)
		}
		ayah = segment.ToAyah
		total += segment.ToAyah - segment.FromAyah + 1
	}
	if first, last := got.Segments[0], got.Segments[len(got.Segments)-1]; total != quranAyahs || first.Juz != 1 || first.Hizb != 1 || first.Rub != 1 || last.Juz != 30 || last.Hizb != 60 || last.Rub != 240 {
		t.Fatalf("%d Ayahs from %+v to %+v", total, first, last)
	}
}

func divisionLevels() map[string]int { return map[string]int{"juz": 30, "hizb": 60, "rub": 240} }

func coveredAyahs(list progress.DivisionCoverageList) int {
	total := 0
	for _, division := range list.Data {
		total += division.CoveredAyahs
	}
	return total
}

// QS 54. The last Juz spans several Surahs, 112 and 113 among them.
func TestDivisionCoverage_CountsDistinctAyahsAcrossSurahs(t *testing.T) {
	a := newProgressAPI(t)
	a.Exec(syntheticDivisions)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	a.Join(circle, student, "student")
	session := a.Session(circle, a.daysBefore(1))
	for _, r := range []testsupport.Recitation{
		{Surah: 112, From: 1, To: 4},
		{Surah: 112, From: 1, To: 4, Type: "test"},
		{Surah: 113, From: 1, To: 3},
		{Surah: 113, From: 2, To: 5, Grade: "repeat"},
		{Surah: 1, From: 1, To: 7},
		{Surah: 2, From: 1, To: 286},
	} {
		r.SessionID, r.StudentID, r.CompletedAt = session, student, a.daysBefore(1)
		a.Recite(r)
	}

	recitedInJuz := map[int]int{30: 9}
	for _, segment := range readProgress[progress.QuranDivisions](t, a, student, "/quran/divisions").Segments {
		if segment.SurahID <= 2 {
			recitedInJuz[segment.Juz] += segment.ToAyah - segment.FromAyah + 1
		}
	}
	for level, count := range divisionLevels() {
		t.Run(level, func(t *testing.T) {
			own := readProgress[progress.DivisionCoverageList](t, a, student, "/students/me/progress/divisions?level="+level)
			staff := readProgress[progress.DivisionCoverageList](t, a, teacher, "/circles/"+circle+"/progress/"+student+"/divisions?level="+level)
			if !reflect.DeepEqual(own, staff) {
				t.Fatal("the student and the teacher see different coverage")
			}
			if string(own.Level) != level || len(own.Data) != count || coveredAyahs(own) != 7+286+4+5 {
				t.Fatalf("level %s: %d divisions with %d covered Ayahs, want %d with 302", own.Level, len(own.Data), coveredAyahs(own), count)
			}
			ayahs := 0
			for i, division := range own.Data {
				ayahs += division.AyahCount
				if division.Number != i+1 || (division.NameArabic != nil) != (level == "juz") {
					t.Fatalf("division %d = %+v", i+1, division)
				}
				if level == "juz" && division.CoveredAyahs != recitedInJuz[division.Number] {
					t.Errorf("Juz %d covers %d Ayahs, want %d", division.Number, division.CoveredAyahs, recitedInJuz[division.Number])
				}
			}
			if ayahs != quranAyahs {
				t.Fatalf("divisions hold %d Ayahs, want %d", ayahs, quranAyahs)
			}
			if first := own.Data[0]; first.CoveragePercent != 100 || first.CoveredAyahs != first.AyahCount {
				t.Fatalf("first division = %+v, want full coverage", first)
			}
		})
	}
}

// The scope and the cutoff decide coverage exactly as they do for the map.
func TestDivisionCoverage_FollowsTheScopeOfTheSurahMap(t *testing.T) {
	w := newMatrixWorld(t)
	w.Exec(syntheticDivisions)
	// Leaving a circle must not hide what the student recited there.
	w.Leave(w.other, w.student)
	student := "/circles/" + w.home + "/progress/" + w.student
	for _, tc := range []struct {
		name, caller, divisions, surahs string
		want                            int
	}{
		{"student, all circles", w.student, "/students/me/progress/divisions", "/students/me/progress", 17},
		{"student, one circle", w.student, "/students/me/progress/divisions?circle_id=" + w.other, "/students/me/progress?circle_id=" + w.other, 5},
		{"current teacher", w.teacher, student + "/divisions", student, 12},
		{"current teacher, all circles", w.teacher, student + "/divisions?scope=all", student + "?scope=all", 17},
		{"current supervisor", w.supervisor, student + "/divisions", student, 12},
		{"former staff, until they left", w.former, student + "/divisions", student, 7},
	} {
		t.Run(tc.name, func(t *testing.T) {
			list := readProgress[progress.DivisionCoverageList](t, w.progressAPI, tc.caller, tc.divisions)
			inMap := 0
			for _, surah := range readProgress[progress.QuranMap](t, w.progressAPI, tc.caller, tc.surahs).Surahs {
				inMap += surah.CoveredAyahs
			}
			if list.Level != progress.DivisionJuz || coveredAyahs(list) != tc.want || inMap != tc.want {
				t.Fatalf("level %s covers %d Ayahs and the map %d, want %d", list.Level, coveredAyahs(list), inMap, tc.want)
			}
		})
	}
}

// A turn counts only once it is completed.
func TestDivisionCoverage_IgnoresUnfinishedTurns(t *testing.T) {
	a := newProgressAPI(t)
	a.Exec(syntheticDivisions)
	teacher, student := a.User("Teacher"), a.User("Student")
	circle := a.Circle("Circle", teacher)
	id := a.Recite(testsupport.Recitation{SessionID: a.Session(circle, a.daysBefore(1)), StudentID: student, Surah: 1, From: 1, To: 7, CompletedAt: a.now.Add(-time.Hour)})
	a.Exec(`UPDATE recitation_queue_entries SET status = 'skipped', completed_at = NULL
		WHERE id = (SELECT queue_entry_id FROM memorization_progress WHERE id = $1::uuid)`, id)
	if got := coveredAyahs(readProgress[progress.DivisionCoverageList](t, a, student, "/students/me/progress/divisions")); got != 0 {
		t.Fatalf("an unfinished turn covers %d Ayahs, want 0", got)
	}
}
