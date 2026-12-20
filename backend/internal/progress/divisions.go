package progress

import (
	"context"
	"fmt"
	"net/http"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/jackc/pgx/v5"
)

// DivisionLevel is a size of Medina Mushaf division.
type DivisionLevel string

// Division levels, largest first.
const (
	DivisionJuz  DivisionLevel = "juz"
	DivisionHizb DivisionLevel = "hizb"
	DivisionRub  DivisionLevel = "rub"
)

// juzNames holds the opening words of each Juz, in order. No official list of
// names exists: naming a Juz by its first words follows
// https://consquran.com/q/7125, and the openings are those in
// https://shamela.ws/book/2915/6. Karim approved these forms on 2026-12-20.
var juzNames = [30]string{
	"الفاتحة",
	"سيقول السفهاء",
	"تلك الرسل",
	"كل الطعام",
	"والمحصنات",
	"لا يحب الله",
	"لتجدن أشد الناس",
	"ولو أننا نزلنا",
	"قال الملأ",
	"واعلموا",
	"إنما السبيل",
	"وما من دابة",
	"وما أبرئ نفسي",
	"الر",
	"سبحان",
	"قال ألم أقل لك",
	"اقترب للناس",
	"قد أفلح",
	"وقال الذين لا يرجون",
	"فما كان جواب قومه",
	"ولا تجادلوا",
	"ومن يقنت",
	"وما أنزلنا",
	"فمن أظلم",
	"إليه يرد",
	"حم",
	"قال فما خطبكم",
	"قد سمع",
	"تبارك",
	"عم",
}

// DivisionSegment is the part of one Rub' that lies in one Surah.
type DivisionSegment struct {
	SurahID                 int    `json:"surah_id"`
	SurahNameArabic         string `json:"surah_name_arabic"`
	SurahNameTransliterated string `json:"surah_name_transliterated"`
	FromAyah                int    `json:"from_ayah"`
	ToAyah                  int    `json:"to_ayah"`
	Juz                     int    `json:"juz"`
	Hizb                    int    `json:"hizb"`
	Rub                     int    `json:"rub"`
}

// QuranDivisions is the static reference behind the range picker.
type QuranDivisions struct {
	JuzNames []string          `json:"juz_names"`
	Segments []DivisionSegment `json:"segments"`
}

// DivisionCoverage is how much of one division a student has recited. Only a
// Juz has a name.
type DivisionCoverage struct {
	Number          int     `json:"number"`
	NameArabic      *string `json:"name_arabic"`
	AyahCount       int     `json:"ayah_count"`
	CoveredAyahs    int     `json:"covered_ayahs"`
	CoveragePercent float64 `json:"coverage_percent"`
}

// DivisionCoverageList is a student's coverage of every division of one level.
type DivisionCoverageList struct {
	Level DivisionLevel      `json:"level"`
	Data  []DivisionCoverage `json:"data"`
}

// GetMyDivisionProgress serves GET /api/v1/students/me/progress/divisions.
func (h *Handler) GetMyDivisionProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, studentID string) (DivisionCoverageList, error) {
		scope, level := Self(studentID, params.circleID()), params.divisionLevel()
		if params.invalid() {
			return DivisionCoverageList{}, errInvalidParams
		}
		return h.reader.DivisionCoverage(r.Context(), scope, level)
	})
}

// GetCircleUserDivisionProgress serves GET /api/v1/circles/{circleId}/progress/{userId}/divisions.
func (h *Handler) GetCircleUserDivisionProgress(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(params *params, callerID string) (DivisionCoverageList, error) {
		level := params.divisionLevel()
		scope, err := h.studentScope(r, params, callerID, params.view())
		if err != nil {
			return DivisionCoverageList{}, err
		}
		return h.reader.DivisionCoverage(r.Context(), scope, level)
	})
}

// ListQuranDivisions serves GET /api/v1/quran/divisions.
func (h *Handler) ListQuranDivisions(w http.ResponseWriter, r *http.Request) {
	serve(w, r, http.StatusOK, func(*params, string) (QuranDivisions, error) {
		return h.reader.QuranDivisions(r.Context())
	})
}

func (p *params) divisionLevel() DivisionLevel {
	switch level := DivisionLevel(p.query.Get(httpconst.FieldLevel)); level {
	case "":
		return DivisionJuz
	case DivisionJuz, DivisionHizb, DivisionRub:
		return level
	default:
		p.errors[httpconst.FieldLevel] = httpconst.ErrorMessageProgressLevelInvalid
		return ""
	}
}

// DivisionCoverage returns the coverage of every division of one level.
func (r *Reader) DivisionCoverage(ctx context.Context, scope Scope, level DivisionLevel) (DivisionCoverageList, error) {
	var (
		passes   map[int][]pass
		segments []DivisionSegment
	)
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		if passes, err = listPasses(ctx, tx, scope, nil); err != nil {
			return err
		}
		segments, err = listDivisionSegments(ctx, tx)
		return err
	})
	if err != nil {
		return DivisionCoverageList{}, err
	}
	return DivisionCoverageList{Level: level, Data: summarizeDivisions(level, segments, passes)}, nil
}

// QuranDivisions returns the segments in Mushaf order and the Juz names. It
// takes no scope because it holds no student data.
func (r *Reader) QuranDivisions(ctx context.Context) (QuranDivisions, error) {
	segments, err := listDivisionSegments(ctx, r.pool)
	if err != nil {
		return QuranDivisions{}, err
	}
	return QuranDivisions{JuzNames: juzNames[:], Segments: segments}, nil
}

// segmentQuerier is a pool, or the transaction of a wider read.
type segmentQuerier interface {
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
}

func listDivisionSegments(ctx context.Context, db segmentQuerier) ([]DivisionSegment, error) {
	rows, err := db.Query(ctx, listDivisionSegmentsQuery)
	if err != nil {
		return nil, fmt.Errorf("list quran division segments: %w", err)
	}
	segments, err := pgx.CollectRows(rows, pgx.RowToStructByPos[DivisionSegment])
	if err != nil {
		return nil, fmt.Errorf("read quran division segments: %w", err)
	}
	return segments, nil
}

// summarizeDivisions needs the segments in Mushaf order, so that each
// division's segments are consecutive.
func summarizeDivisions(level DivisionLevel, segments []DivisionSegment, passes map[int][]pass) []DivisionCoverage {
	covered := make(map[int][]AyahRange, len(passes))
	for surahID, surahPasses := range passes {
		covered[surahID] = coveredRanges(surahPasses)
	}
	divisions := []DivisionCoverage{}
	for _, segment := range segments {
		number := segment.number(level)
		if last := len(divisions) - 1; last < 0 || divisions[last].Number != number {
			divisions = append(divisions, newDivisionCoverage(level, number))
		}
		division := &divisions[len(divisions)-1]
		division.AyahCount += segment.ToAyah - segment.FromAyah + 1
		division.CoveredAyahs += segment.countCovered(covered[segment.SurahID])
	}
	for i := range divisions {
		divisions[i].CoveragePercent = float64(divisions[i].CoveredAyahs) * 100 / float64(divisions[i].AyahCount)
	}
	return divisions
}

func newDivisionCoverage(level DivisionLevel, number int) DivisionCoverage {
	division := DivisionCoverage{Number: number}
	if level == DivisionJuz {
		name := juzNames[number-1]
		division.NameArabic = &name
	}
	return division
}

func (s DivisionSegment) number(level DivisionLevel) int {
	switch level {
	case DivisionHizb:
		return s.Hizb
	case DivisionRub:
		return s.Rub
	default:
		return s.Juz
	}
}

// countCovered needs disjoint ranges of the segment's Surah.
func (s DivisionSegment) countCovered(ranges []AyahRange) int {
	count := 0
	for _, r := range ranges {
		count += max(0, min(r.ToAyah, s.ToAyah)-max(r.FromAyah, s.FromAyah)+1)
	}
	return count
}
