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
	var (
		passes      map[int][]pass
		assessments []Assessment
		surahs      []Surah
	)
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		if passes, err = listPasses(ctx, tx, scope, nil); err != nil {
			return err
		}
		if assessments, err = listAssessments(ctx, tx, scope, nil); err != nil {
			return err
		}
		surahs, err = listSurahs(ctx, tx)
		return err
	})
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
	var (
		passes      map[int][]pass
		assessments []Assessment
		surah       Surah
		rows        []Recitation
	)
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		if passes, err = listPasses(ctx, tx, scope, &surahID); err != nil {
			return err
		}
		if assessments, err = listAssessments(ctx, tx, scope, &surahID); err != nil {
			return err
		}
		if surah, err = getSurah(ctx, tx, surahID); err != nil {
			return err
		}
		afterAt, afterID := page.args()
		rows, err = listRecitations(ctx, tx, scope, listSurahRecitationsQuery, surahID, afterAt, afterID, page.Limit+1)
		return err
	})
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
	var rows []Recitation
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		rows, err = listRecitations(ctx, tx, scope, getRecitationQuery, id)
		return err
	})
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
	var history SessionHistoryPage
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) error {
		afterAt, afterID := page.args()
		rows, err := queryRows(ctx, tx, scope, listSessionsQuery, scanSession,
			filter.PracticedOnly, filter.FromDate, filter.ToDate, afterAt, afterID, page.Limit+1)
		if err != nil {
			return fmt.Errorf("list progress sessions: %w", err)
		}
		history.Data, history.NextCursor = paginate(rows, page.Limit, func(row SessionHistoryItem) Cursor {
			return Cursor{At: row.StartedAt, ID: row.SessionID}
		})
		return attachRecitations(ctx, tx, scope, history.Data)
	})
	if err != nil {
		return SessionHistoryPage{}, err
	}
	return history, nil
}

// CircleHistory returns one page of the student's current and former circles.
// It accepts only the student's own scope: memberships are not shared with staff.
func (r *Reader) CircleHistory(ctx context.Context, scope Scope, activeOnly bool, page Page) (CircleHistoryPage, error) {
	if !scope.own {
		return CircleHistoryPage{}, ErrForbidden
	}
	var rows []CircleHistoryItem
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		afterAt, afterID := page.args()
		rows, err = queryRows(ctx, tx, scope, listCirclesQuery, pgx.RowToStructByPos[CircleHistoryItem], activeOnly, afterAt, afterID, page.Limit+1)
		return err
	})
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

// Stats returns one student's rates and recited Ayahs by week or month.
func (r *Reader) Stats(ctx context.Context, scope Scope, filter StatsFilter) (Stats, error) {
	var (
		zones    []string
		sessions []sessionFacts
	)
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		if zones, err = queryRows(ctx, tx, scope, studentTimezoneQuery, pgx.RowTo[string]); err != nil {
			return fmt.Errorf("load student timezone: %w", err)
		}
		sessions, err = listSessionFacts(ctx, tx, scope)
		return err
	})
	if err != nil {
		return Stats{}, err
	}
	zone, err := time.LoadLocation(zones[0])
	if err != nil {
		return Stats{}, fmt.Errorf("load student timezone: %w", err)
	}
	days, err := resolveDateRange(filter, localDate(scope.latest(time.Now()), zone))
	if err != nil {
		return Stats{}, err
	}
	return summarizePeriod(filter.Period, days, zone, sessions), nil
}

// CircleSummary returns each visible student's rates over the last 30 days and,
// for current staff, the support flag.
func (r *Reader) CircleSummary(ctx context.Context, circle CircleScope) (CircleSummary, error) {
	scope := circle.scope
	since := scope.recentSince(time.Now())
	var rows []studentSession
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		rows, err = queryRows(ctx, tx, scope, listStudentSessionsQuery, scanStudentSession, since)
		return err
	})
	if err != nil {
		return CircleSummary{}, fmt.Errorf("list progress students: %w", err)
	}
	return CircleSummary{
		CircleID: *scope.circleID, AccessUntil: scope.accessUntil,
		Data: summarizeStudents(rows),
	}, nil
}

// SurahInsights ranks the circle's Surahs by visible weak grades over the last
// 30 days.
func (r *Reader) SurahInsights(ctx context.Context, circle CircleScope) (SurahInsights, error) {
	scope := circle.scope
	var insights []SurahInsight
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		insights, err = queryRows(ctx, tx, scope, listSurahInsightsQuery, pgx.RowToStructByPos[SurahInsight], scope.recentSince(time.Now()))
		return err
	})
	if err != nil {
		return SurahInsights{}, fmt.Errorf("list surah insights: %w", err)
	}
	return SurahInsights{CircleID: *scope.circleID, Data: insights}, nil
}

// SessionRecitations returns the completed turns of one ended session of the
// circle, oldest first. Any other session has none.
func (r *Reader) SessionRecitations(ctx context.Context, circle CircleScope, sessionID string) (SessionRecitationList, error) {
	var turns []SessionRecitation
	err := r.snapshot(ctx, circle.scope, func(tx pgx.Tx) (err error) {
		turns, err = queryRows(ctx, tx, circle.scope, listEndedSessionTurnsQuery, pgx.RowToStructByPos[SessionRecitation], sessionID)
		return err
	})
	if err != nil {
		return SessionRecitationList{}, fmt.Errorf("list session recitations: %w", err)
	}
	return SessionRecitationList{Data: turns}, nil
}

// snapshot runs one read's queries against a single state of the data, so a
// concurrent grade or assessment cannot make parts of a response disagree.
func (r *Reader) snapshot(ctx context.Context, scope Scope, read func(tx pgx.Tx) error) error {
	if _, err := scope.args(); err != nil {
		return err
	}
	return r.readSnapshot(ctx, read)
}

func (r *Reader) readSnapshot(ctx context.Context, read func(tx pgx.Tx) error) error {
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{IsoLevel: pgx.RepeatableRead, AccessMode: pgx.ReadOnly})
	if err != nil {
		return fmt.Errorf("begin progress read: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := read(tx); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("finish progress read: %w", err)
	}
	return nil
}

func attachRecitations(ctx context.Context, tx pgx.Tx, scope Scope, sessions []SessionHistoryItem) error {
	ids := make([]string, len(sessions))
	position := make(map[string]int, len(sessions))
	for i := range sessions {
		ids[i] = sessions[i].SessionID
		position[sessions[i].SessionID] = i
	}
	rows, err := listRecitations(ctx, tx, scope, listSessionRecitationsQuery, ids)
	if err != nil {
		return err
	}
	for _, row := range rows {
		session := &sessions[position[row.SessionID]]
		session.Recitations = append(session.Recitations, row)
	}
	return nil
}

func listSurahs(ctx context.Context, tx pgx.Tx) ([]Surah, error) {
	rows, err := tx.Query(ctx, listSurahsQuery)
	if err != nil {
		return nil, fmt.Errorf("list surahs: %w", err)
	}
	surahs, err := pgx.CollectRows(rows, pgx.RowToStructByPos[Surah])
	if err != nil {
		return nil, fmt.Errorf("read surahs: %w", err)
	}
	return surahs, nil
}

func getSurah(ctx context.Context, tx pgx.Tx, id int) (Surah, error) {
	var surah Surah
	err := tx.QueryRow(ctx, getSurahQuery, id).Scan(&surah.ID, &surah.NameArabic, &surah.NameTransliterated, &surah.AyahCount)
	if errors.Is(err, pgx.ErrNoRows) {
		return Surah{}, ErrNotFound
	}
	if err != nil {
		return Surah{}, fmt.Errorf("load surah: %w", err)
	}
	return surah, nil
}

// listPasses groups the scope's recitations by Surah, newest first.
func listPasses(ctx context.Context, tx pgx.Tx, scope Scope, surahID *int) (map[int][]pass, error) {
	type surahPass struct {
		surahID int
		pass
	}
	rows, err := queryRows(ctx, tx, scope, listPassesQuery, func(row pgx.CollectableRow) (surahPass, error) {
		var p surahPass
		err := row.Scan(&p.surahID, &p.Range.FromAyah, &p.Range.ToAyah, &p.Type, &p.CompletedAt)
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

func listAssessments(ctx context.Context, tx pgx.Tx, scope Scope, surahID *int) ([]Assessment, error) {
	rows, err := queryRows(ctx, tx, scope, listAssessmentsQuery, pgx.RowToStructByPos[Assessment], surahID)
	if err != nil {
		return nil, fmt.Errorf("list surah assessments: %w", err)
	}
	return rows, nil
}

// listSessionFacts returns one student's sessions, oldest first.
func listSessionFacts(ctx context.Context, tx pgx.Tx, scope Scope) ([]sessionFacts, error) {
	rows, err := queryRows(ctx, tx, scope, listSessionFactsQuery, pgx.RowToStructByPos[sessionFacts])
	if err != nil {
		return nil, fmt.Errorf("list progress session facts: %w", err)
	}
	return rows, nil
}

func listRecitations(ctx context.Context, tx pgx.Tx, scope Scope, query string, args ...any) ([]Recitation, error) {
	rows, err := queryRows(ctx, tx, scope, query, pgx.RowToStructByPos[Recitation], args...)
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
func queryRows[T any](ctx context.Context, tx pgx.Tx, scope Scope, query string, scan pgx.RowToFunc[T], extra ...any) ([]T, error) {
	args, err := scope.args(extra...)
	if err != nil {
		return nil, err
	}
	rows, err := tx.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scan)
}

func scanStudentSession(row pgx.CollectableRow) (studentSession, error) {
	var (
		scanned   studentSession
		startedAt *time.Time
	)
	student, facts := &scanned.student, &scanned.facts
	err := row.Scan(&student.StudentID, &student.DisplayName, &student.IsActiveMember, &student.LastPracticedAt,
		&student.SessionsWithoutRecitation, &startedAt, &facts.Status, &facts.Attended, &facts.RecitationCount, &facts.RecitedAyahs)
	if startedAt != nil {
		facts.StartedAt = *startedAt
	}
	return scanned, err
}

func scanSession(row pgx.CollectableRow) (SessionHistoryItem, error) {
	item := SessionHistoryItem{Recitations: []Recitation{}}
	err := row.Scan(&item.SessionID, &item.CircleID, &item.CircleName, &item.StartedAt, &item.AttendanceStatus, &item.Attended, &item.Practiced)
	return item, err
}
