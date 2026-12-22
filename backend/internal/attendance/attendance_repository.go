package attendance

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

var ErrStudentMembershipRequired = errors.New("active student membership required")

// Repository persists the eligible roster and its derived attendance.
type Repository struct {
	pool *pgxpool.Pool
}

// NewRepository constructs an attendance repository on a pgx pool.
func NewRepository(pool *pgxpool.Pool) *Repository { return &Repository{pool: pool} }

// SnapshotStartRoster freezes current student eligibility before activation.
func (r *Repository) SnapshotStartRoster(ctx context.Context, tx pgx.Tx, sessionID string) error {
	// The circle lock blocks new members through their foreign key; row locks
	// hold existing roles and removals steady until the activation commits.
	if err := tx.QueryRow(ctx, lockStartRosterCircleQuery, sessionID).Scan(new(string)); err != nil {
		return fmt.Errorf("lock attendance roster circle: %w", err)
	}
	if _, err := tx.Exec(ctx, lockStartRosterStudentsQuery, sessionID); err != nil {
		return fmt.Errorf("lock attendance roster students: %w", err)
	}
	rows, err := tx.Query(ctx, lockStartRosterMembersQuery, sessionID)
	if err != nil {
		return fmt.Errorf("lock attendance roster members: %w", err)
	}
	for rows.Next() {
		if err := rows.Scan(new(string)); err != nil {
			rows.Close()
			return fmt.Errorf("scan attendance roster member: %w", err)
		}
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return fmt.Errorf("iterate attendance roster members: %w", err)
	}
	rows.Close()
	if _, err := tx.Exec(ctx, snapshotStartRosterQuery, sessionID); err != nil {
		return fmt.Errorf("snapshot attendance roster: %w", err)
	}
	return nil
}

// CheckStudentJoin locks and rechecks the current circle role in the join transaction.
func (r *Repository) CheckStudentJoin(ctx context.Context, tx pgx.Tx, sessionID, userID string) (bool, error) {
	var role string
	err := tx.QueryRow(ctx, lockStudentMembershipQuery, sessionID, userID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, ErrStudentMembershipRequired
	}
	if err != nil {
		return false, fmt.Errorf("check attendance join membership: %w", err)
	}
	return role == "student", nil
}

// RecordStudentJoin inserts a later participant into the durable attendance roster.
func (r *Repository) RecordStudentJoin(ctx context.Context, tx pgx.Tx, sessionID, userID string) error {
	if _, err := tx.Exec(ctx, addLaterParticipantQuery, sessionID, userID); err != nil {
		return fmt.Errorf("record later attendance participant: %w", err)
	}
	return nil
}

// FinalizeSession classifies every eligible roster row from its first presence
// and applies excuses that were approved before the session ended.
func (r *Repository) FinalizeSession(ctx context.Context, tx pgx.Tx, sessionID string) error {
	var actualStart, actualEnd *time.Time
	var sessionStatus string
	if err := tx.QueryRow(ctx, attendanceSessionFactsQuery, sessionID).Scan(&actualStart, &actualEnd, &sessionStatus); err != nil {
		return fmt.Errorf("load attendance session facts: %w", err)
	}
	if sessionStatus != "ended" {
		return nil
	}
	if actualStart == nil || actualEnd == nil {
		if _, err := tx.Exec(ctx, refreshEndedSessionRecoveryOrderQuery, sessionID); err != nil {
			return fmt.Errorf("refresh ended attendance recovery order: %w", err)
		}
		return nil
	}
	rows, err := tx.Query(ctx, attendanceRosterQuery, sessionID)
	if err != nil {
		return fmt.Errorf("load attendance roster: %w", err)
	}
	entries := make([]RosterEntry, 0)
	finalizedBefore := make(map[string]bool)
	for rows.Next() {
		var entry RosterEntry
		var finalized bool
		if err := rows.Scan(&entry.UserID, &entry.FirstPresenceAt, &finalized); err != nil {
			rows.Close()
			return fmt.Errorf("scan attendance roster: %w", err)
		}
		entries = append(entries, entry)
		finalizedBefore[entry.UserID] = finalized
	}
	if err := rows.Err(); err != nil {
		rows.Close()
		return fmt.Errorf("iterate attendance roster: %w", err)
	}
	rows.Close()
	newlyAbsent := make([]string, 0)
	for _, entry := range entries {
		status := ClassifyEndedSession(FinalizationInput{ActualStart: actualStart, Ended: true, Roster: []RosterEntry{entry}})[entry.UserID]
		if _, err := tx.Exec(ctx, finalizeAttendanceRowQuery, sessionID, entry.UserID, entry.FirstPresenceAt, status, *actualEnd); err != nil {
			return fmt.Errorf("finalize attendance row: %w", err)
		}
		if status == StatusAbsent && !finalizedBefore[entry.UserID] {
			newlyAbsent = append(newlyAbsent, entry.UserID)
		}
	}
	// Recovery finalizes ended sessions again and again. Only the first time
	// may apply an earlier approval, or it would undo a later correction.
	if _, err := tx.Exec(ctx, applyEarlierApprovalsQuery, sessionID, newlyAbsent); err != nil {
		return fmt.Errorf("apply earlier excuse approvals: %w", err)
	}
	if _, err := tx.Exec(ctx, refreshEndedSessionRecoveryOrderQuery, sessionID); err != nil {
		return fmt.Errorf("refresh ended attendance recovery order: %w", err)
	}
	return nil
}

// Finalize retries attendance finalization in its own transaction.
func (r *Repository) Finalize(ctx context.Context, sessionID string) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin attendance finalization: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if err := r.FinalizeSession(ctx, tx, sessionID); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit attendance finalization: %w", err)
	}
	return nil
}

// List returns completed attendance visible to a current circle member.
func (r *Repository) List(ctx context.Context, sessionID, actorID string) ([]Record, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return nil, fmt.Errorf("begin attendance read: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var sessionStatus, role string
	var archived bool
	err = tx.QueryRow(ctx, attendanceReadScopeQuery, sessionID, actorID).Scan(&sessionStatus, &archived, &role)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrAttendanceNotFound
	}
	if err != nil {
		return nil, fmt.Errorf("authorize attendance read: %w", err)
	}
	if sessionStatus != "ended" || role == "" {
		return nil, ErrAttendanceNotFound
	}
	rows, err := tx.Query(ctx, listAttendanceQuery, sessionID, role, actorID)
	if err != nil {
		return nil, fmt.Errorf("list attendance: %w", err)
	}
	defer rows.Close()
	records := make([]Record, 0)
	for rows.Next() {
		record, err := scanAttendanceRecord(rows)
		if err != nil {
			return nil, fmt.Errorf("scan attendance: %w", err)
		}
		records = append(records, record)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate attendance: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return nil, fmt.Errorf("commit attendance read: %w", err)
	}
	_ = archived
	return records, nil
}

// canReviewAttendance reports whether a circle role may correct attendance and
// decide excuses.
func canReviewAttendance(role string) bool { return role == "teacher" || role == "supervisor" }

// CorrectAttendance serializes a staff correction and its idempotency record in
// one transaction, and retries once after a deadlock. Nobody corrects their own
// attendance, whatever their current role.
func (r *Repository) CorrectAttendance(ctx context.Context, command CorrectionCommand, fingerprint string) (Record, error) {
	if command.ActorID == command.UserID {
		return Record{}, ErrAttendanceForbidden
	}
	return pgtx.RetryDeadlock(func() (Record, error) { return r.correctAttendanceOnce(ctx, command, fingerprint) })
}

func (r *Repository) correctAttendanceOnce(ctx context.Context, command CorrectionCommand, fingerprint string) (Record, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return Record{}, fmt.Errorf("begin attendance correction: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var circleID, sessionStatus string
	var archived bool
	err = tx.QueryRow(ctx, lockAttendanceCorrectionScopeQuery, command.SessionID).Scan(&circleID, &sessionStatus, &archived)
	if errors.Is(err, pgx.ErrNoRows) {
		return Record{}, ErrAttendanceNotFound
	}
	if err != nil {
		return Record{}, fmt.Errorf("lock attendance correction scope: %w", err)
	}
	if archived {
		return Record{}, ErrAttendanceArchived
	}
	if sessionStatus != "ended" {
		return Record{}, ErrAttendanceNotComplete
	}
	var role string
	err = tx.QueryRow(ctx, lockAttendanceCorrectionMemberQuery, circleID, command.ActorID).Scan(&role)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && !canReviewAttendance(role)) {
		return Record{}, ErrAttendanceForbidden
	}
	if err != nil {
		return Record{}, fmt.Errorf("authorize attendance correction: %w", err)
	}
	if _, err := tx.Exec(ctx, lockAttendanceCorrectionReplayQuery, command.ActorID, command.IdempotencyKey); err != nil {
		return Record{}, fmt.Errorf("lock attendance correction retry: %w", err)
	}
	var priorFingerprint, priorID string
	err = tx.QueryRow(ctx, loadAttendanceCorrectionReplayQuery, command.ActorID, command.IdempotencyKey).Scan(&priorFingerprint, &priorID)
	if err == nil {
		if priorFingerprint != fingerprint {
			return Record{}, ErrCorrectionReplay
		}
		record, err := scanAttendanceRecord(tx.QueryRow(ctx, getAttendanceCorrectionByIDQuery, priorID))
		if err != nil {
			return Record{}, fmt.Errorf("load replayed attendance correction: %w", err)
		}
		if err := tx.Commit(ctx); err != nil {
			return Record{}, fmt.Errorf("commit attendance correction retry: %w", err)
		}
		return record, nil
	}
	if !errors.Is(err, pgx.ErrNoRows) {
		return Record{}, fmt.Errorf("load attendance correction retry: %w", err)
	}
	if err := requireStudentNotErased(ctx, tx, command.UserID); err != nil {
		return Record{}, err
	}
	var previous string
	err = tx.QueryRow(ctx, lockEffectiveAttendanceQuery, command.SessionID, command.UserID).Scan(&previous)
	if errors.Is(err, pgx.ErrNoRows) {
		return Record{}, ErrAttendanceNotFound
	}
	if err != nil {
		return Record{}, fmt.Errorf("load current attendance status: %w", err)
	}
	var correctionID string
	if err := tx.QueryRow(ctx, insertAttendanceCorrectionQuery, command.SessionID, command.UserID, command.ActorID, command.Reason, previous, string(command.Status)).Scan(&correctionID, new(time.Time)); err != nil {
		return Record{}, fmt.Errorf("append attendance correction: %w", err)
	}
	if _, err := tx.Exec(ctx, updateEffectiveAttendanceQuery, command.SessionID, command.UserID, string(command.Status)); err != nil {
		return Record{}, fmt.Errorf("update effective attendance: %w", err)
	}
	if _, err := tx.Exec(ctx, insertAttendanceCorrectionReplayQuery, command.ActorID, command.IdempotencyKey, fingerprint, correctionID); err != nil {
		return Record{}, fmt.Errorf("store attendance correction retry: %w", err)
	}
	record, err := scanAttendanceRecord(tx.QueryRow(ctx, getAttendanceCorrectionByIDQuery, correctionID))
	if err != nil {
		return Record{}, fmt.Errorf("load corrected attendance: %w", err)
	}
	if err := tx.Commit(ctx); err != nil {
		return Record{}, fmt.Errorf("commit attendance correction: %w", err)
	}
	return record, nil
}

// requireStudentNotErased refuses a correction about a person erased without a
// kept name, because every correction stores a reason about them (FR-045). With
// a kept name it stays possible (Karim, 2026-12-21). It locks the account before
// the attendance row, in the same order as the erasure.
func requireStudentNotErased(ctx context.Context, tx pgx.Tx, studentID string) error {
	var erased bool
	err := tx.QueryRow(ctx, lockCorrectedStudentQuery, studentID).Scan(&erased)
	if errors.Is(err, pgx.ErrNoRows) || (err == nil && erased) {
		return ErrAttendanceNotFound
	}
	if err != nil {
		return fmt.Errorf("lock corrected student: %w", err)
	}
	return nil
}

type attendanceRowScanner interface{ Scan(...any) error }

func scanAttendanceRecord(row attendanceRowScanner) (Record, error) {
	var record Record
	var status, source string
	var firstPresence, correctionAt sql.NullTime
	var correctionID, reason, previous, next sql.NullString
	var correctionActor *string
	if err := row.Scan(&record.SessionID, &record.UserID, &record.DisplayName, &status, &source, &firstPresence, &correctionID, &correctionActor, &correctionAt, &reason, &previous, &next); err != nil {
		return Record{}, err
	}
	record.Status = Status(status)
	record.Source = source
	if firstPresence.Valid {
		record.FirstPresence = &firstPresence.Time
	}
	if correctionID.Valid {
		record.CorrectionID = &correctionID.String
		record.Correction = &CorrectionAudit{ActorID: correctionActor, At: correctionAt.Time, Reason: reason.String, PreviousStatus: Status(previous.String), NewStatus: Status(next.String)}
	}
	return record, nil
}
