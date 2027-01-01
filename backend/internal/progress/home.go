package progress

import (
	"cmp"
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/jackc/pgx/v5"
)

// StudentHome is what a student's Home says about their own recitations. A nil
// part has nothing to say.
type StudentHome struct {
	WeakGrade      *Passage      `json:"weak_grade,omitempty"`
	Improvement    *Passage      `json:"improvement,omitempty"`
	Proof          *Passage      `json:"proof,omitempty"`
	Milestone      *Milestone    `json:"milestone,omitempty"`
	Revision       *RevisionAges `json:"revision,omitempty"`
	Journey        Journey       `json:"journey"`
	SteadySessions *int          `json:"steady_sessions,omitempty"`
	// CompletesSurahID is the Surah that the given assignment finishes, or zero.
	CompletesSurahID int `json:"-"`
}

// Journey is the recited share of each Juz' in percent, in order.
type Journey struct {
	Juz []float64 `json:"juz"`
}

// HomeStudent names one current student.
type HomeStudent struct {
	ID          string `json:"student_id"`
	DisplayName string `json:"display_name"`
}

// QuietStudent has not recited in the circle for a while.
type QuietStudent struct {
	HomeStudent
	CircleID string
	// Since is their last recitation, or when they joined if HasRecited is false.
	Since      time.Time
	HasRecited bool
}

// CompleteSurah is a Surah that a current student has fully recited.
type CompleteSurah struct {
	HomeStudent
	CircleID      string
	SurahID       int
	LastRecitedAt time.Time
	// IsGoodNews is true when no Ayah's last grade is weak, and a week ago the
	// Surah was not complete or still had one.
	IsGoodNews bool
	// WaitsForDecision is true when the caller, as teacher, may decide on it.
	WaitsForDecision bool
}

// WeakSurah counts the recent weak grades of one circle in one Surah.
type WeakSurah struct {
	CircleID       string
	SurahID        int
	WeakGradeCount int
	StudentCount   int
}

// StaffHome is what Home shows staff about their circles.
type StaffHome struct {
	// Quiet is longest first, and Complete latest recitation first.
	Quiet    []QuietStudent
	Complete []CompleteSurah
	// SurahToWatch has the most weak grades of at least two students.
	SurahToWatch *WeakSurah
	// LastSessions are of one circle, oldest first.
	LastSessions CircleSessions
}

// CircleSessions are the last ended sessions of one circle, oldest first.
type CircleSessions struct {
	CircleID string
	Sessions []SessionTotals
}

// SessionTotals counts the students recorded in one ended session.
type SessionTotals struct {
	SessionID string `json:"session_id"`
	Attended  int    `json:"attended"`
	Recited   int    `json:"recited"`
	Students  int    `json:"students"`
}

// StudentHome reads a student's own records over all their circles. Parts are
// the open parts of the assignment that Home shows.
func (r *Reader) StudentHome(ctx context.Context, studentID string, parts []AssignmentPart) (StudentHome, error) {
	var (
		scope       = Self(studentID, nil)
		passes      map[int][]pass
		assessments []Assessment
		surahs      []Surah
		segments    []DivisionSegment
		graded      []gradedRecitation
		sessions    []sessionFacts
	)
	err := r.snapshot(ctx, scope, func(tx pgx.Tx) (err error) {
		if passes, err = listPasses(ctx, tx, scope, nil); err != nil {
			return err
		}
		if assessments, err = listAssessments(ctx, tx, scope, nil); err != nil {
			return err
		}
		if surahs, err = listSurahs(ctx, tx); err != nil {
			return err
		}
		if segments, err = listDivisionSegments(ctx, tx); err != nil {
			return err
		}
		if graded, err = queryRows(ctx, tx, scope, listGradedRecitationsQuery, scanGradedRecitation); err != nil {
			return fmt.Errorf("list graded recitations: %w", err)
		}
		sessions, err = listSessionFacts(ctx, tx, scope)
		return err
	})
	if err != nil {
		return StudentHome{}, fmt.Errorf("read student home: %w", err)
	}
	now, decisions := time.Now(), decisionsBySurah(assessments)
	summaries := make([]SurahProgress, len(surahs))
	for i, surah := range surahs {
		summaries[i] = summarizeSurah(surah, passes[surah.ID], decisions[surah.ID], now)
	}
	completes := completedSurah(surahs, passes, parts)
	home := StudentHome{
		WeakGrade: findWeakGrade(graded, now), Improvement: findImprovement(graded, now), Proof: findProof(graded, now),
		Milestone: findMilestone(summaries, completes), Revision: countRevisionAges(summaries, now),
		SteadySessions: countSteadySessions(sessions), CompletesSurahID: completes,
	}
	for _, juz := range summarizeDivisions(DivisionJuz, segments, passes) {
		home.Journey.Juz = append(home.Journey.Juz, juz.CoveragePercent)
	}
	return home, nil
}

// studentInCircle identifies one student's records in one circle.
type studentInCircle struct{ studentID, circleID string }

// Readiness says which current students of a circle have an assignment.
type Readiness struct {
	StudentCount      int           `json:"student_count"`
	WithoutAssignment []HomeStudent `json:"without_assignment"`
}

// Readiness returns ErrForbidden to anyone but current staff of the circle.
func (a *Assignments) Readiness(ctx context.Context, callerID, circleID string) (Readiness, error) {
	list, err := a.ListCircle(ctx, callerID, circleID)
	if err != nil {
		return Readiness{}, err
	}
	without := []string{}
	for _, student := range list.Data {
		if len(student.Parts) == 0 {
			without = append(without, student.StudentID)
		}
	}
	rows, err := a.pool.Query(ctx, listNamesQuery, without)
	if err != nil {
		return Readiness{}, fmt.Errorf("name students without assignment: %w", err)
	}
	students, err := pgx.CollectRows(rows, pgx.RowToStructByPos[HomeStudent])
	if err != nil {
		return Readiness{}, fmt.Errorf("read students without assignment: %w", err)
	}
	return Readiness{StudentCount: len(list.Data), WithoutAssignment: students}, nil
}

// staffStudent is a student of one circle in a StaffScope.
type staffStudent struct {
	studentInCircle
	// joinedAt is nil for someone who is not a current student.
	joinedAt    *time.Time
	displayName string
}

// recentTurns totals the last 30 days of one student's turns that start and end
// in the same Surahs.
type recentTurns struct {
	studentInCircle
	firstSurah, lastSurah int
	lastRecitedAt         time.Time
	weakGrades            int
}

// staffDecision is an assessment with whom and what it is about.
type staffDecision struct {
	studentInCircle
	surahID int
	decision
}

// StaffHome reads the circles of a scope together: circle by circle, ten of them
// take too long. Zone is the caller's, in which quiet days are counted. The last
// sessions are those of sessionCircleID, or of the circle that met last if empty.
func (r *Reader) StaffHome(ctx context.Context, scope StaffScope, zone *time.Location, sessionCircleID string) (StaffHome, error) {
	var home StaffHome
	if len(scope.circles) == 0 {
		return home, nil
	}
	if sessionCircleID != "" && !slices.Contains(scope.circleIDs(), sessionCircleID) {
		return home, ErrForbidden
	}
	now := time.Now()
	err := r.readSnapshot(ctx, func(tx pgx.Tx) error {
		// A plan kept for lists of any length suits short ones, and is slow here.
		if _, err := tx.Exec(ctx, planForEachListQuery); err != nil {
			return fmt.Errorf("prepare staff home: %w", err)
		}
		students, err := collect(ctx, tx, scanStaffStudent, listStaffStudentsQuery, scope.circleIDs(), now.Add(-recentWindow))
		if err != nil {
			return fmt.Errorf("list staff students: %w", err)
		}
		ids, circles := studentPairs(students)
		recent, err := collect(ctx, tx, scanRecentTurns, listRecentTurnsQuery, ids, circles, now.Add(-recentWindow))
		if err != nil {
			return fmt.Errorf("list recent turns: %w", err)
		}
		home.SurahToWatch = surahToWatch(recent)
		if home.Quiet, err = listQuietStudents(ctx, tx, students, recent, quietBefore(now, zone)); err != nil {
			return err
		}
		if home.Complete, err = listCompleteSurahs(ctx, tx, scope, students, recent, now); err != nil {
			return err
		}
		home.LastSessions, err = listLastSessions(ctx, tx, scope, sessionCircleID)
		return err
	})
	if err != nil {
		return StaffHome{}, fmt.Errorf("read staff home: %w", err)
	}
	return home, nil
}

func studentPairs(students []staffStudent) (ids, circles []string) {
	for _, student := range students {
		ids, circles = append(ids, student.studentID), append(circles, student.circleID)
	}
	return ids, circles
}

// surahToWatch is the first Surah of the circles' insights with enough students.
func surahToWatch(recent []recentTurns) *WeakSurah {
	type circleSurah struct {
		circleID string
		surahID  int
	}
	students, grades := map[circleSurah]map[string]bool{}, map[circleSurah]int{}
	for _, turns := range recent {
		if turns.weakGrades == 0 {
			continue
		}
		for surah := turns.firstSurah; surah <= turns.lastSurah; surah++ {
			at := circleSurah{turns.circleID, surah}
			if students[at] == nil {
				students[at] = map[string]bool{}
			}
			students[at][turns.studentID] = true
			grades[at] += turns.weakGrades
		}
	}
	var first *WeakSurah
	for at, weak := range students {
		total := WeakSurah{CircleID: at.circleID, SurahID: at.surahID, WeakGradeCount: grades[at], StudentCount: len(weak)}
		if total.StudentCount >= homeInsightMinimum && (first == nil || compareWeakSurahs(total, *first) < 0) {
			first = &total
		}
	}
	return first
}

func compareWeakSurahs(a, b WeakSurah) int {
	return cmp.Or(
		cmp.Compare(b.WeakGradeCount, a.WeakGradeCount), cmp.Compare(b.StudentCount, a.StudentCount),
		cmp.Compare(a.SurahID, b.SurahID), cmp.Compare(a.CircleID, b.CircleID),
	)
}

// listQuietStudents looks up only those without a turn since the day in question.
func listQuietStudents(ctx context.Context, tx pgx.Tx, students []staffStudent, recent []recentTurns, before time.Time) ([]QuietStudent, error) {
	recited := map[studentInCircle]bool{}
	for _, turns := range recent {
		if !turns.lastRecitedAt.Before(before) {
			recited[turns.studentInCircle] = true
		}
	}
	candidates := slices.DeleteFunc(slices.Clone(students), func(s staffStudent) bool {
		return s.joinedAt == nil || !s.joinedAt.Before(before) || recited[s.studentInCircle]
	})
	if len(candidates) == 0 {
		return nil, nil
	}
	ids, circles := studentPairs(candidates)
	quiet, err := collect(ctx, tx, scanQuietStudent, listQuietStudentsQuery, ids, circles, before, homeQuietSessions)
	if err != nil {
		return nil, fmt.Errorf("list quiet students: %w", err)
	}
	names := currentNames(students)
	for i := range quiet {
		quiet[i].DisplayName = names[studentInCircle{quiet[i].ID, quiet[i].CircleID}]
	}
	return quiet, nil
}

// currentNames holds the current students only.
func currentNames(students []staffStudent) map[studentInCircle]string {
	names := map[studentInCircle]string{}
	for _, student := range students {
		if student.joinedAt != nil {
			names[student.studentInCircle] = student.displayName
		}
	}
	return names
}

// listCompleteSurahs totals only the Surahs recited lately.
func listCompleteSurahs(ctx context.Context, tx pgx.Tx, scope StaffScope, students []staffStudent, recent []recentTurns, now time.Time) ([]CompleteSurah, error) {
	type studentSurah struct {
		studentInCircle
		surahID int
	}
	var (
		names                  = currentNames(students)
		seen                   = map[studentSurah]bool{}
		studentIDs, circleIDs  []string
		surahIDs               []int
		scopeIDs, scopeCircles = studentPairs(students)
	)
	for _, turns := range recent {
		if _, isCurrent := names[turns.studentInCircle]; !isCurrent {
			continue
		}
		for surah := turns.firstSurah; surah <= turns.lastSurah; surah++ {
			wanted := studentSurah{turns.studentInCircle, surah}
			if !seen[wanted] {
				seen[wanted] = true
				studentIDs, circleIDs, surahIDs = append(studentIDs, turns.studentID), append(circleIDs, turns.circleID), append(surahIDs, surah)
			}
		}
	}
	if len(surahIDs) == 0 {
		return nil, nil
	}
	complete, err := collect(ctx, tx, scanCompleteSurah, listCompleteSurahsQuery, scopeIDs, scopeCircles, studentIDs, circleIDs, surahIDs, now.Add(-homeNewWindow))
	if err != nil {
		return nil, fmt.Errorf("list complete surahs: %w", err)
	}
	assessments, err := collect(ctx, tx, scanStaffDecision, listStaffDecisionsQuery, scopeIDs, scopeCircles)
	if err != nil {
		return nil, fmt.Errorf("list staff decisions: %w", err)
	}
	decisions := map[studentSurah][]decision{}
	for _, d := range assessments {
		at := studentSurah{d.studentInCircle, d.surahID}
		decisions[at] = append(decisions[at], d.decision)
	}
	for i := range complete {
		surah := &complete[i]
		at := studentSurah{studentInCircle{surah.ID, surah.CircleID}, surah.SurahID}
		surah.DisplayName = names[at.studentInCircle]
		surah.WaitsForDecision = scope.teaches(surah.CircleID) && waitsForDecision(surah.LastRecitedAt, decisions[at])
	}
	return complete, nil
}

func listLastSessions(ctx context.Context, tx pgx.Tx, scope StaffScope, circleID string) (CircleSessions, error) {
	if circleID == "" {
		err := tx.QueryRow(ctx, latestSessionCircleQuery, scope.circleIDs()).Scan(&circleID)
		if errors.Is(err, pgx.ErrNoRows) {
			return CircleSessions{}, nil
		}
		if err != nil {
			return CircleSessions{}, fmt.Errorf("find latest session: %w", err)
		}
	}
	last := CircleSessions{CircleID: circleID}
	rows, err := tx.Query(ctx, listLastSessionStudentsQuery, circleID, homeLastSessions)
	if err != nil {
		return last, fmt.Errorf("list last session students: %w", err)
	}
	var (
		sessions, students []string
		sessionID, userID  string
	)
	if _, err := pgx.ForEachRow(rows, []any{&sessionID, &userID}, func() error {
		sessions, students = append(sessions, sessionID), append(students, userID)
		return nil
	}); err != nil {
		return last, fmt.Errorf("read last session students: %w", err)
	}
	// A student of two sessions would count twice in each.
	slices.Sort(sessions)
	slices.Sort(students)
	sessions, students = slices.Compact(sessions), slices.Compact(students)
	circles := slices.Repeat([]string{circleID}, len(students))
	last.Sessions, err = collect(ctx, tx, pgx.RowToStructByPos[SessionTotals], listLastSessionsQuery, students, circles, sessions)
	if err != nil {
		return last, fmt.Errorf("list last sessions: %w", err)
	}
	return last, nil
}

// collect runs a query over a StaffScope, whose arguments the caller gives.
func collect[T any](ctx context.Context, tx pgx.Tx, scan pgx.RowToFunc[T], query string, args ...any) ([]T, error) {
	rows, err := tx.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	return pgx.CollectRows(rows, scan)
}

// quietBefore is the end of the last day that is homeQuietDays ago in the zone.
func quietBefore(now time.Time, zone *time.Location) time.Time {
	year, month, day := now.In(zone).Date()
	return time.Date(year, month, day-homeQuietDays+1, 0, 0, 0, 0, zone)
}

// DaysSince counts calendar days between two instants in a zone.
func DaysSince(at, now time.Time, zone *time.Location) int {
	return int(localDate(now, zone).Sub(localDate(at, zone)).Hours() / 24)
}

// waitsForDecision applies the Surah page's rule to a fully recited Surah.
func waitsForDecision(lastRecitedAt time.Time, decisions []decision) bool {
	complete := SurahProgress{Status: surahStatus(standingDecision(decisions), nil)}
	return shouldSuggestAssessment(complete, []pass{{CompletedAt: lastRecitedAt}}, decisions)
}

func scanGradedRecitation(row pgx.CollectableRow) (gradedRecitation, error) {
	var r gradedRecitation
	err := row.Scan(&r.ID, &r.Range.SurahID, &r.Range.FromAyah, &r.Range.ToSurahID, &r.Range.ToAyah,
		&r.First, &r.Last, &r.Grade, &r.Note, &r.CompletedAt)
	return r, err
}

func scanStaffStudent(row pgx.CollectableRow) (staffStudent, error) {
	var s staffStudent
	err := row.Scan(&s.studentID, &s.circleID, &s.joinedAt, &s.displayName)
	return s, err
}

func scanRecentTurns(row pgx.CollectableRow) (recentTurns, error) {
	var t recentTurns
	err := row.Scan(&t.studentID, &t.circleID, &t.firstSurah, &t.lastSurah, &t.lastRecitedAt, &t.weakGrades)
	return t, err
}

func scanStaffDecision(row pgx.CollectableRow) (staffDecision, error) {
	var d staffDecision
	err := row.Scan(&d.studentID, &d.circleID, &d.surahID, &d.Outcome, &d.AssessedAt)
	return d, err
}

func scanQuietStudent(row pgx.CollectableRow) (QuietStudent, error) {
	var s QuietStudent
	err := row.Scan(&s.ID, &s.CircleID, &s.Since, &s.HasRecited)
	return s, err
}

func scanCompleteSurah(row pgx.CollectableRow) (CompleteSurah, error) {
	var s CompleteSurah
	err := row.Scan(&s.ID, &s.CircleID, &s.SurahID, &s.LastRecitedAt, &s.IsGoodNews)
	return s, err
}
