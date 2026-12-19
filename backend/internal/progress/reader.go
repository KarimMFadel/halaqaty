package progress

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// Reader answers progress reads within a Scope.
type Reader struct {
	pool *pgxpool.Pool
}

// NewReader constructs the progress reader.
func NewReader(pool *pgxpool.Pool) *Reader { return &Reader{pool: pool} }

// Map returns all 114 Surahs with their derived status and coverage.
func (r *Reader) Map(ctx context.Context, scope Scope) (QuranMap, error) {
	passes, err := r.passes(ctx, scope, nil)
	if err != nil {
		return QuranMap{}, err
	}
	assessments, err := r.assessments(ctx, scope, nil)
	if err != nil {
		return QuranMap{}, err
	}
	surahs, err := r.surahs(ctx)
	if err != nil {
		return QuranMap{}, err
	}
	decisions := decisionsBySurah(assessments)
	now := time.Now()
	quranMap := QuranMap{
		StudentID: scope.studentID, CircleID: scope.circleID, AccessUntil: scope.accessUntil, CanAssess: scope.canAssess,
		Surahs: make([]SurahProgress, 0, len(surahs)),
	}
	for _, surah := range surahs {
		quranMap.Surahs = append(quranMap.Surahs, summarizeSurah(surah, passes[surah.ID], decisions[surah.ID], now))
	}
	return quranMap, nil
}

// SurahDetail returns one Surah's summary, every assessment, and one page of
// recitations, newest first.
func (r *Reader) SurahDetail(ctx context.Context, scope Scope, surahID int, page Page) (SurahDetail, error) {
	passes, err := r.passes(ctx, scope, &surahID)
	if err != nil {
		return SurahDetail{}, err
	}
	assessments, err := r.assessments(ctx, scope, &surahID)
	if err != nil {
		return SurahDetail{}, err
	}
	surah, err := r.surah(ctx, surahID)
	if err != nil {
		return SurahDetail{}, err
	}
	afterAt, afterID := page.args()
	rows, err := r.recitations(ctx, scope, listSurahRecitationsQuery, surahID, afterAt, afterID, page.Limit+1)
	if err != nil {
		return SurahDetail{}, err
	}
	decisions := decisionsBySurah(assessments)[surahID]
	detail := SurahDetail{
		Surah:         summarizeSurah(surah, passes[surahID], decisions, time.Now()),
		CanAssess:     scope.canAssess,
		CoveredRanges: coveredRanges(passes[surahID]),
		Assessments:   assessments,
	}
	detail.AssessmentSuggested = scope.canAssess && shouldSuggestAssessment(detail.Surah, passes[surahID], decisions)
	detail.Recitations, detail.NextCursor = paginate(rows, page.Limit, func(row Recitation) Cursor {
		return Cursor{At: row.CompletedAt, ID: row.ID}
	})
	return detail, nil
}

// Recitation returns one recitation inside the scope, or ErrNotFound.
func (r *Reader) Recitation(ctx context.Context, scope Scope, id string) (Recitation, error) {
	rows, err := r.recitations(ctx, scope, getRecitationQuery, id)
	if err != nil {
		return Recitation{}, err
	}
	if len(rows) == 0 {
		return Recitation{}, ErrNotFound
	}
	return rows[0], nil
}

// SessionHistory returns one page of sessions with their recitations.
func (r *Reader) SessionHistory(ctx context.Context, scope Scope, filter SessionFilter, page Page) (SessionHistoryPage, error) {
	afterAt, afterID := page.args()
	rows, err := queryRows(ctx, r, scope, listSessionsQuery, scanSession,
		filter.PracticedOnly, filter.FromDate, filter.ToDate, afterAt, afterID, page.Limit+1)
	if err != nil {
		return SessionHistoryPage{}, fmt.Errorf("list progress sessions: %w", err)
	}
	var history SessionHistoryPage
	history.Data, history.NextCursor = paginate(rows, page.Limit, func(row SessionHistoryItem) Cursor {
		return Cursor{At: row.StartedAt, ID: row.SessionID}
	})
	if err := r.attachRecitations(ctx, scope, history.Data); err != nil {
		return SessionHistoryPage{}, err
	}
	return history, nil
}

// CircleHistory returns one page of the student's current and former circles.
func (r *Reader) CircleHistory(ctx context.Context, scope Scope, activeOnly bool, page Page) (CircleHistoryPage, error) {
	afterAt, afterID := page.args()
	rows, err := queryRows(ctx, r, scope, listCirclesQuery, pgx.RowToStructByPos[CircleHistoryItem], activeOnly, afterAt, afterID, page.Limit+1)
	if err != nil {
		return CircleHistoryPage{}, fmt.Errorf("list progress circles: %w", err)
	}
	var history CircleHistoryPage
	history.Data, history.NextCursor = paginate(rows, page.Limit, func(row CircleHistoryItem) Cursor {
		// Matches sort_at in listCirclesQuery.
		at := time.Unix(0, 0)
		if row.LastSessionAt != nil {
			at = *row.LastSessionAt
		}
		return Cursor{At: at, ID: row.CircleID}
	})
	return history, nil
}

func (r *Reader) attachRecitations(ctx context.Context, scope Scope, sessions []SessionHistoryItem) error {
	ids := make([]string, len(sessions))
	position := make(map[string]int, len(sessions))
	for i := range sessions {
		ids[i] = sessions[i].SessionID
		position[sessions[i].SessionID] = i
	}
	rows, err := r.recitations(ctx, scope, listSessionRecitationsQuery, ids)
	if err != nil {
		return err
	}
	for _, row := range rows {
		session := &sessions[position[row.SessionID]]
		session.Recitations = append(session.Recitations, row)
	}
	return nil
}

func (r *Reader) surahs(ctx context.Context) ([]Surah, error) {
	rows, err := r.pool.Query(ctx, listSurahsQuery)
	if err != nil {
		return nil, fmt.Errorf("list surahs: %w", err)
	}
	surahs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[Surah])
	if err != nil {
		return nil, fmt.Errorf("read surahs: %w", err)
	}
	return surahs, nil
}

func (r *Reader) surah(ctx context.Context, id int) (Surah, error) {
	var surah Surah
	err := r.pool.QueryRow(ctx, getSurahQuery, id).Scan(&surah.ID, &surah.NameArabic, &surah.NameTransliterated, &surah.AyahCount)
	if errors.Is(err, pgx.ErrNoRows) {
		return Surah{}, ErrNotFound
	}
	if err != nil {
		return Surah{}, fmt.Errorf("load surah: %w", err)
	}
	return surah, nil
}

// passes groups the scope's recitations by Surah, newest first.
func (r *Reader) passes(ctx context.Context, scope Scope, surahID *int) (map[int][]pass, error) {
	type surahPass struct {
		surahID int
		pass
	}
	rows, err := queryRows(ctx, r, scope, listPassesQuery, func(row pgx.CollectableRow) (surahPass, error) {
		var p surahPass
		err := row.Scan(&p.surahID, &p.Range.FromAyah, &p.Range.ToAyah, &p.Type, &p.Grade, &p.CompletedAt)
		return p, err
	}, surahID)
	if err != nil {
		return nil, fmt.Errorf("list progress passes: %w", err)
	}
	grouped := make(map[int][]pass)
	for _, row := range rows {
		grouped[row.surahID] = append(grouped[row.surahID], row.pass)
	}
	return grouped, nil
}

func (r *Reader) assessments(ctx context.Context, scope Scope, surahID *int) ([]Assessment, error) {
	rows, err := queryRows(ctx, r, scope, listAssessmentsQuery, pgx.RowToStructByPos[Assessment], surahID)
	if err != nil {
		return nil, fmt.Errorf("list surah assessments: %w", err)
	}
	return rows, nil
}

func (r *Reader) recitations(ctx context.Context, scope Scope, query string, args ...any) ([]Recitation, error) {
	rows, err := queryRows(ctx, r, scope, query, pgx.RowToStructByPos[Recitation], args...)
	if err != nil {
		return nil, fmt.Errorf("list recitations: %w", err)
	}
	return rows, nil
}

// decisionsBySurah keeps the newest-first order of the assessments.
func decisionsBySurah(assessments []Assessment) map[int][]decision {
	grouped := make(map[int][]decision)
	for _, a := range assessments {
		grouped[a.SurahID] = append(grouped[a.SurahID], decision{Outcome: a.Outcome, AssessedAt: a.AssessedAt})
	}
	return grouped
}

// queryRows is the only path from the reader to student data, so no query can
// run without a scope.
func queryRows[T any](ctx context.Context, r *Reader, scope Scope, query string, scan pgx.RowToFunc[T], extra ...any) ([]T, error) {
	args, err := scope.args(extra...)
	if err != nil {
		return nil, err
	}
	rows, err := r.pool.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scan)
}

func scanSession(row pgx.CollectableRow) (SessionHistoryItem, error) {
	item := SessionHistoryItem{Recitations: []Recitation{}}
	err := row.Scan(&item.SessionID, &item.CircleID, &item.CircleName, &item.StartedAt, &item.AttendanceStatus, &item.Attended, &item.Practiced)
	return item, err
}
