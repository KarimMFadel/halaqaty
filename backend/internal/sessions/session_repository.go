package sessions

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/idempotency"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
	"github.com/jackc/pgx/v5/pgxpool"
)

// querier is satisfied by both *pgxpool.Pool and pgx.Tx.
type querier interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
	Query(ctx context.Context, sql string, args ...any) (pgx.Rows, error)
	QueryRow(ctx context.Context, sql string, args ...any) pgx.Row
}

// Repository is the PostgreSQL persistence boundary for live-session state.
// PostgreSQL is the sole source of truth; no session state is cached in
// memory (constitution §III).
type Repository struct {
	pool          *pgxpool.Pool
	attendance    AttendanceLifecycle
	notifications *notifications.Repository
	now           func() time.Time
}

// AttendanceLifecycle runs F-006 persistence inside existing F-005 transactions.
type AttendanceLifecycle interface {
	SnapshotStartRoster(context.Context, pgx.Tx, string) error
	CheckStudentJoin(context.Context, pgx.Tx, string, string) (bool, error)
	RecordStudentJoin(context.Context, pgx.Tx, string, string) error
	FinalizeSession(context.Context, pgx.Tx, string) error
}

// NewSessionRepository constructs a live-session repository on a pgx pool.
func NewSessionRepository(pool *pgxpool.Pool) *Repository {
	return &Repository{pool: pool, now: time.Now}
}

// SetClock replaces the clock that decides whether a planned start time has
// arrived; tests use it.
func (r *Repository) SetClock(now func() time.Time) {
	r.now = now
}

// SetAttendanceLifecycle configures transactional F-006 attendance hooks.
func (r *Repository) SetAttendanceLifecycle(lifecycle AttendanceLifecycle) {
	r.attendance = lifecycle
}

// SetNotificationRepository enables transactional lifecycle notification projections.
func (r *Repository) SetNotificationRepository(repository *notifications.Repository) {
	r.notifications = repository
}

// withTx runs fn against a transaction and commits on success. Errors
// returned by fn pass through unwrapped so domain errors stay errors.Is-able.
func (r *Repository) withTx(ctx context.Context, fn func(q querier) error) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("begin session transaction: %w", err)
	}
	tx = r.notifications.WrapCreationTx(tx)
	defer func() { _ = tx.Rollback(ctx) }()
	if err := fn(tx); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("commit session transaction: %w", err)
	}
	return nil
}

func lockSessionAdvisory(ctx context.Context, q querier, sessionID string) error {
	if _, err := q.Exec(ctx, lockSessionAdvisoryQuery, sessionID); err != nil {
		return fmt.Errorf("lock session advisory key: %w", err)
	}
	return nil
}

func attendanceTransaction(q querier) (pgx.Tx, error) {
	tx, ok := q.(pgx.Tx)
	if !ok {
		return nil, errors.New("attendance hook requires a PostgreSQL transaction")
	}
	return tx, nil
}

func lockActiveParticipantAccount(ctx context.Context, q querier, userID string) error {
	var id string
	err := q.QueryRow(ctx, lockActiveParticipantAccountQuery, userID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrAccountDeleted
	}
	if err != nil {
		return fmt.Errorf("lock active participant account: %w", err)
	}
	return nil
}

// scanSession scans the canonical session projection; pgx.ErrNoRows is
// returned unwrapped so callers can map it to the domain error that matches
// their operation.
func scanSession(row pgx.Row) (Session, error) {
	var s Session
	err := row.Scan(
		&s.ID, &s.CircleID, &s.CreatedBy, &s.Status, &s.ScheduledAt, &s.ActualStart, &s.ActualEnd,
		&s.EndReason, &s.MediaMode, &s.MediaRoomRef, &s.IsLocked, &s.ParticipantCount, &s.CreatedAt, &s.UpdatedAt,
	)
	if err != nil {
		return Session{}, err
	}
	return s, nil
}

// sessionStateError explains why a compare-and-set lifecycle transition did
// not apply by loading the current session state.
func sessionStateError(ctx context.Context, q querier, sessionID, op string) error {
	current, err := scanSession(q.QueryRow(ctx, findSessionByIDQuery, sessionID))
	if errors.Is(err, pgx.ErrNoRows) {
		return ErrSessionNotFound
	}
	if err != nil {
		return fmt.Errorf("%s: load session state: %w", op, err)
	}
	switch current.Status {
	case SessionStatusActive:
		return ErrSessionAlreadyActive
	case SessionStatusEnded:
		return ErrSessionAlreadyEnded
	default:
		return ErrSessionNotStartable
	}
}

// validateAdmission enforces the gates for a genuinely-new admission on a
// locked session row: the room must be unlocked first, then have remaining
// capacity (FR-009, FR-026). Active status and the already-present duplicate
// short-circuit are checked by the caller before these gates apply.
func validateAdmission(sess Session) error {
	if sess.IsLocked {
		return ErrSessionLocked
	}
	if sess.ParticipantCount >= maxParticipants {
		return ErrSessionFull
	}
	return nil
}

// validateActive enforces that the session is still joinable by status.
func validateActive(sess Session) error {
	switch sess.Status {
	case SessionStatusActive:
		return nil
	case SessionStatusEnded:
		return ErrSessionAlreadyEnded
	default:
		return ErrSessionNotStartable
	}
}

// presenceFacts are the eligibility facts of one participant for a session:
// whether a presence row exists, whether they are currently present, and
// whether they were durably removed.
type presenceFacts struct {
	found   bool
	present bool
	removed bool
}

// loadPresenceEligibility reports whether the participant has a presence row
// for the session and, if so, whether they are currently present or durably
// removed.
func loadPresenceEligibility(ctx context.Context, q querier, sessionID, userID string) (presenceFacts, error) {
	var removedAt *time.Time
	var facts presenceFacts
	err := q.QueryRow(ctx, findPresenceQuery, sessionID, userID).Scan(&facts.present, &removedAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return presenceFacts{}, nil
	}
	if err != nil {
		return presenceFacts{}, fmt.Errorf("load presence: %w", err)
	}
	facts.found = true
	facts.removed = removedAt != nil
	return facts, nil
}

// currentlyPresent reports an existing, non-removed, currently present row —
// the idempotent duplicate-delivery state (FR-016).
func (f presenceFacts) currentlyPresent() bool {
	return f.found && f.present && !f.removed
}

// admitPresence transitions one participant to currently present under the
// session row lock, using eligibility facts already loaded by the caller. It
// reports whether the participant newly became present; duplicate deliveries
// for an already-present participant report false without mutating durable
// state (FR-016). A removed participant is never readmitted.
func admitPresence(ctx context.Context, q querier, sessionID, userID string, facts presenceFacts) (bool, error) {
	if facts.removed {
		return false, ErrParticipantRemoved
	}
	if facts.present {
		return false, nil
	}
	if !facts.found {
		if _, err := q.Exec(ctx, insertPresenceQuery, sessionID, userID); err != nil {
			return false, fmt.Errorf("admit presence: insert presence: %w", err)
		}
		return true, nil
	}
	if _, err := q.Exec(ctx, markPresencePresentQuery, sessionID, userID); err != nil {
		return false, fmt.Errorf("admit presence: mark present: %w", err)
	}
	return true, nil
}

// admitIfCapacity admits the participant and increments the durable count
// only when they newly transitioned to present.
func admitIfCapacity(ctx context.Context, q querier, sess Session, userID string, facts presenceFacts) (Session, error) {
	admitted, err := admitPresence(ctx, q, sess.ID, userID, facts)
	if err != nil {
		return Session{}, err
	}
	if !admitted {
		return sess, nil
	}
	updated, err := scanSession(q.QueryRow(ctx, incrementParticipantCountQuery, sess.ID))
	if err != nil {
		return Session{}, fmt.Errorf("admit participant: increment count: %w", err)
	}
	return updated, nil
}

func refreshAdmission(ctx context.Context, q querier, sessionID, userID string) error {
	if _, err := q.Exec(ctx, refreshAdmissionQuery, sessionID, userID); err != nil {
		return fmt.Errorf("refresh admission: %w", err)
	}
	return nil
}

// CreateAdHocSession persists a new F-005 ad-hoc session in scheduled status
// with scheduled_at NULL (FR-002). Circle membership authorization is a
// service-layer concern.
func (r *Repository) CreateAdHocSession(ctx context.Context, circleID, createdBy string) (Session, error) {
	created, err := scanSession(r.pool.QueryRow(ctx, insertAdHocSessionQuery, circleID, createdBy))
	if err != nil {
		return Session{}, fmt.Errorf("create ad-hoc session: %w", err)
	}
	return created, nil
}

// CreateAdHocSessionOnce creates one session for each key of createdBy. A key
// whose session has ended since is refused: the caller wants one to open.
func (r *Repository) CreateAdHocSessionOnce(ctx context.Context, circleID, createdBy, key string) (Session, error) {
	var sess Session
	err := r.withTx(ctx, func(q querier) error {
		id, replayed, err := idempotency.CreateOnce(ctx, q, createdBy, key, "create-ad-hoc-session", circleID, func() (string, error) {
			var insertErr error
			sess, insertErr = scanSession(q.QueryRow(ctx, insertAdHocSessionQuery, circleID, createdBy))
			return sess.ID, insertErr
		})
		if err != nil {
			return fmt.Errorf("create ad-hoc session once: %w", err)
		}
		if !replayed {
			return nil
		}
		if sess, err = scanSession(q.QueryRow(ctx, findSessionByIDQuery, id)); err != nil {
			return fmt.Errorf("load session of repeated request: %w", err)
		}
		if sess.Status == SessionStatusEnded {
			return idempotency.ErrReplayConflict
		}
		return nil
	})
	if err != nil {
		return Session{}, err
	}
	return sess, nil
}

// ListCircleSessions returns scheduled, active and ended sessions for current circle history.
func (r *Repository) ListCircleSessions(ctx context.Context, circleID string) ([]Session, error) {
	rows, err := r.pool.Query(ctx, listCircleSessionsQuery, circleID)
	if err != nil {
		return nil, fmt.Errorf("list circle sessions: %w", err)
	}
	defer rows.Close()
	items := make([]Session, 0)
	for rows.Next() {
		item, err := scanSession(rows)
		if err != nil {
			return nil, fmt.Errorf("scan circle session: %w", err)
		}
		items = append(items, item)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate circle sessions: %w", err)
	}
	return items, nil
}

// StartSession applies the scheduled→active compare-and-set and persists the
// opaque media room reference (data-model invariant 2). A zero-row update is
// mapped to the domain error matching the current state.
func (r *Repository) StartSession(ctx context.Context, sessionID string, roomRef MediaRoomRef) (Session, error) {
	var started Session
	err := r.withTx(ctx, func(q querier) error {
		if err := lockStartCircle(ctx, q, sessionID); err != nil {
			return err
		}
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		var err error
		started, err = scanSession(q.QueryRow(ctx, startSessionQuery, sessionID, string(roomRef)))
		if errors.Is(err, pgx.ErrNoRows) {
			return sessionStateError(ctx, q, sessionID, "start session")
		}
		if err != nil {
			return fmt.Errorf("start session: %w", err)
		}
		return r.projectSessionStarted(ctx, q, started)
	})
	if err != nil {
		return Session{}, err
	}
	return started, nil
}

// StartSessionWithConnection serializes room ensure, activation, credential
// issuance, and starter admission under the session advisory lock. Provider
// failures roll back every durable mutation; reconciliation handles any
// deterministic provider orphan left by a rolled-back transaction.
func (r *Repository) StartSessionWithConnection(ctx context.Context, sessionID, userID string, roomRef MediaRoomRef, grants MediaGrants, ensure func(context.Context, MediaRoomRef, MediaMode) error, issue func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error)) (Session, MediaConnection, error) {
	var started Session
	var connection MediaConnection
	err := r.withTx(ctx, func(q querier) error {
		var startErr error
		started, connection, startErr = r.startSessionWithConnectionInTx(ctx, q, sessionID, userID, roomRef, grants, ensure, issue)
		return startErr
	})
	if err != nil {
		return Session{}, MediaConnection{}, err
	}
	return started, connection, nil
}

// StartSessionWithConnectionInTx runs the F-005 media, activation, credential,
// and starter-admission flow on a caller-owned transaction. Scheduling uses
// this seam while it retains its occurrence lock and materializes a planned
// session in the same transaction.
func (r *Repository) StartSessionWithConnectionInTx(ctx context.Context, tx pgx.Tx, sessionID, userID string, roomRef MediaRoomRef, grants MediaGrants, ensure func(context.Context, MediaRoomRef, MediaMode) error, issue func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error)) (Session, MediaConnection, error) {
	return r.startSessionWithConnectionInTx(ctx, tx, sessionID, userID, roomRef, grants, ensure, issue)
}

func (r *Repository) startSessionWithConnectionInTx(ctx context.Context, q querier, sessionID, userID string, roomRef MediaRoomRef, grants MediaGrants, ensure func(context.Context, MediaRoomRef, MediaMode) error, issue func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error)) (Session, MediaConnection, error) {
	if err := lockStartCircle(ctx, q, sessionID); err != nil {
		return Session{}, MediaConnection{}, err
	}
	if err := lockPlannedStart(ctx, q, sessionID); err != nil {
		return Session{}, MediaConnection{}, err
	}
	if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
		return Session{}, MediaConnection{}, err
	}
	sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, MediaConnection{}, ErrSessionNotFound
	}
	if err != nil {
		return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: lock session: %w", err)
	}
	// A planned session starts from its planned minute, never before.
	if sess.Status == SessionStatusScheduled && sess.ScheduledAt != nil && r.now().Before(*sess.ScheduledAt) {
		return Session{}, MediaConnection{}, ErrSessionTooEarly
	}
	if sess.Status == SessionStatusScheduled && r.attendance != nil {
		tx, err := attendanceTransaction(q)
		if err != nil {
			return Session{}, MediaConnection{}, err
		}
		if err := r.attendance.SnapshotStartRoster(ctx, tx, sessionID); err != nil {
			return Session{}, MediaConnection{}, err
		}
	}
	if err := lockActiveParticipantAccount(ctx, q, userID); err != nil {
		return Session{}, MediaConnection{}, err
	}
	var started Session
	activated := false
	switch sess.Status {
	case SessionStatusScheduled:
		var cancelled bool
		if err := q.QueryRow(ctx, plannedStartCancelledQuery, sessionID).Scan(&cancelled); err != nil {
			return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: check planned cancellation: %w", err)
		}
		if cancelled {
			return Session{}, MediaConnection{}, ErrSessionNotStartable
		}
		if err := ensure(ctx, roomRef, sess.MediaMode); err != nil {
			return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: %w", err)
		}
		started, err = scanSession(q.QueryRow(ctx, startSessionQuery, sessionID, string(roomRef)))
		if err != nil {
			return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: activate session: %w", err)
		}
		activated = true
	case SessionStatusActive:
		if sess.MediaRoomRef == "" {
			return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: active session has no media room reference")
		}
		started = sess
	default:
		return Session{}, MediaConnection{}, ErrSessionAlreadyEnded
	}
	if activated {
		if err := r.projectSessionStarted(ctx, q, started); err != nil {
			return Session{}, MediaConnection{}, err
		}
	}
	facts, err := loadPresenceEligibility(ctx, q, sessionID, userID)
	if err != nil {
		return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: load presence: %w", err)
	}
	if !facts.currentlyPresent() {
		if facts.found && !facts.removed {
			if started.ParticipantCount >= maxParticipants {
				return Session{}, MediaConnection{}, ErrSessionFull
			}
		} else if err := validateAdmission(started); err != nil {
			return Session{}, MediaConnection{}, err
		}
		if r.attendance != nil {
			tx, err := attendanceTransaction(q)
			if err != nil {
				return Session{}, MediaConnection{}, err
			}
			if _, err := r.attendance.CheckStudentJoin(ctx, tx, sessionID, userID); err != nil {
				return Session{}, MediaConnection{}, err
			}
		}
	}
	connection, err := issue(ctx, started.MediaRoomRef, grants)
	if err != nil {
		return Session{}, MediaConnection{}, fmt.Errorf("start session with connection: %w", err)
	}
	if facts.currentlyPresent() {
		return started, connection, refreshAdmission(ctx, q, sessionID, userID)
	}
	started, err = admitIfCapacity(ctx, q, started, userID, facts)
	if err != nil {
		return Session{}, MediaConnection{}, err
	}
	if r.attendance != nil {
		tx, err := attendanceTransaction(q)
		if err != nil {
			return Session{}, MediaConnection{}, err
		}
		if err := r.attendance.RecordStudentJoin(ctx, tx, sessionID, userID); err != nil {
			return Session{}, MediaConnection{}, err
		}
	}
	return started, connection, nil
}

// lockStartCircle keeps a circle from being archived while one of its sessions
// starts, and refuses the start when the archive committed first (ADR-011).
// It runs before every schedule and session lock: scheduling and archiving also
// take the circle first.
func lockStartCircle(ctx context.Context, q querier, sessionID string) error {
	var archived bool
	err := q.QueryRow(ctx, lockStartCircleQuery, sessionID).Scan(&archived)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("lock session start circle: %w", err)
	}
	if archived {
		return ErrCircleArchived
	}
	return nil
}

func lockPlannedStart(ctx context.Context, q querier, sessionID string) error {
	var scheduleID *string
	err := q.QueryRow(ctx, plannedStartIdentityQuery, sessionID).Scan(&scheduleID)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil
	}
	if err != nil {
		return fmt.Errorf("start session with connection: load planned identity: %w", err)
	}
	if scheduleID != nil {
		if err := q.QueryRow(ctx, lockPlannedStartScheduleQuery, *scheduleID).Scan(new(string)); err != nil {
			return fmt.Errorf("start session with connection: lock planned schedule: %w", err)
		}
	}
	return nil
}

// EndSession applies the active→ended compare-and-set with its durable end
// reason, then clears only the transient current-presence and hand state
// while retaining durable history (FR-015). Provider room close is a service
// concern that happens after this persists.
func (r *Repository) EndSession(ctx context.Context, sessionID string, reason EndReason) (Session, error) {
	var ended Session
	err := r.withTx(ctx, func(q querier) error {
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		var err error
		ended, err = r.endSessionInTx(ctx, q, sessionID, reason)
		return err
	})
	if err != nil {
		return Session{}, err
	}
	return ended, nil
}

// endSessionInTx is the single durable ending shared by manual and automatic
// endings. The caller holds the session advisory lock.
func (r *Repository) endSessionInTx(ctx context.Context, q querier, sessionID string, reason EndReason) (Session, error) {
	ended, err := scanSession(q.QueryRow(ctx, endSessionQuery, sessionID, string(reason)))
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, sessionStateError(ctx, q, sessionID, "end session")
	}
	if err != nil {
		return Session{}, fmt.Errorf("end session: %w", err)
	}
	if err := r.projectSessionEnded(ctx, q, ended); err != nil {
		return Session{}, err
	}
	if _, err := q.Exec(ctx, clearSessionPresenceQuery, sessionID); err != nil {
		return Session{}, fmt.Errorf("end session: clear presence: %w", err)
	}
	if r.attendance != nil {
		tx, err := attendanceTransaction(q)
		if err != nil {
			return Session{}, err
		}
		if err := r.attendance.FinalizeSession(ctx, tx, sessionID); err != nil {
			return Session{}, fmt.Errorf("end session: finalize attendance: %w", err)
		}
	}
	return ended, nil
}

// SetLock sets the room lock of an active session; replaying the current
// value converges to the same state (FR-016). The participant_count and
// lifecycle columns are untouched.
func (r *Repository) SetLock(ctx context.Context, sessionID string, locked bool) (Session, error) {
	updated, err := scanSession(r.pool.QueryRow(ctx, setSessionLockQuery, sessionID, locked))
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, sessionStateError(ctx, r.pool, sessionID, "set session lock")
	}
	if err != nil {
		return Session{}, fmt.Errorf("set session lock: %w", err)
	}
	return updated, nil
}

// JoinSession admits a participant to an active, unlocked session under the
// capacity limit (FR-009). The session row is locked FOR UPDATE so join
// decisions serialize; the 0..50 CHECK constraint is the concurrency
// backstop. Duplicate joins for an already-present participant are idempotent
// no-ops even at capacity or under a lock (FR-016), and removed participants
// are rejected. For genuinely-new joins the lock gate takes precedence over
// capacity.
func (r *Repository) JoinSession(ctx context.Context, sessionID, userID string) (Session, error) {
	var joined Session
	err := r.withTx(ctx, func(q querier) error {
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("join session: lock session: %w", err)
		}
		if err := lockActiveParticipantAccount(ctx, q, userID); err != nil {
			return err
		}
		if err := validateActive(sess); err != nil {
			return err
		}
		facts, err := loadPresenceEligibility(ctx, q, sessionID, userID)
		if err != nil {
			return fmt.Errorf("join session: load presence: %w", err)
		}
		if facts.currentlyPresent() {
			// Already-present duplicate delivery: idempotent no-op that
			// bypasses the lock and capacity gates (FR-016).
			joined = sess
			return nil
		}
		if err := validateAdmission(sess); err != nil {
			return err
		}
		joined, err = admitIfCapacity(ctx, q, sess, userID, facts)
		return err
	})
	if err != nil {
		return Session{}, err
	}
	return joined, nil
}

// JoinSessionWithConnection performs admission and provider credential
// issuance under one transaction-scoped session lock. The callback runs before
// any presence/count mutation; a provider failure therefore rolls back the
// transaction and cannot leave durable presence behind.
func (r *Repository) JoinSessionWithConnection(ctx context.Context, sessionID, userID string, grants MediaGrants, issue func(context.Context, MediaRoomRef, MediaGrants) (MediaConnection, error)) (Session, MediaConnection, error) {
	var joined Session
	var connection MediaConnection
	err := r.withTx(ctx, func(q querier) error {
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("join session with connection: lock session: %w", err)
		}
		if err := lockActiveParticipantAccount(ctx, q, userID); err != nil {
			return err
		}
		if err := validateActive(sess); err != nil {
			return err
		}
		facts, err := loadPresenceEligibility(ctx, q, sessionID, userID)
		if err != nil {
			return fmt.Errorf("join session with connection: load presence: %w", err)
		}
		if !facts.currentlyPresent() {
			if facts.found && !facts.removed {
				if sess.ParticipantCount >= maxParticipants {
					return ErrSessionFull
				}
			} else if err := validateAdmission(sess); err != nil {
				return err
			}
			if r.attendance != nil {
				tx, err := attendanceTransaction(q)
				if err != nil {
					return err
				}
				if _, err := r.attendance.CheckStudentJoin(ctx, tx, sessionID, userID); err != nil {
					return err
				}
			}
		}
		connection, err = issue(ctx, sess.MediaRoomRef, grants)
		if err != nil {
			return fmt.Errorf("join session with connection: issue connection: %w", err)
		}
		if facts.currentlyPresent() {
			joined = sess
			return refreshAdmission(ctx, q, sessionID, userID)
		}
		joined, err = admitIfCapacity(ctx, q, sess, userID, facts)
		if err != nil {
			return err
		}
		if r.attendance != nil {
			tx, err := attendanceTransaction(q)
			if err != nil {
				return err
			}
			if err := r.attendance.RecordStudentJoin(ctx, tx, sessionID, userID); err != nil {
				return err
			}
		}
		return nil
	})
	if err != nil {
		return Session{}, MediaConnection{}, err
	}
	return joined, connection, nil
}

// ReconnectPresence restores a previously joined participant to currently
// present. A reconnect for a currently-present participant is an idempotent
// no-op even at capacity (FR-016). Unlike a join, a room lock still permits
// an eligible pre-lock presence record to reconnect; a lock always rejects a
// first-time participant (FR-026). Removed or ended participants never
// reconnect.
func (r *Repository) ReconnectPresence(ctx context.Context, sessionID, userID string) (Session, error) {
	var reconnected Session
	err := r.withTx(ctx, func(q querier) error {
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("reconnect presence: lock session: %w", err)
		}
		if err := lockActiveParticipantAccount(ctx, q, userID); err != nil {
			return err
		}
		if err := validateActive(sess); err != nil {
			return err
		}
		facts, err := loadPresenceEligibility(ctx, q, sessionID, userID)
		if err != nil {
			return fmt.Errorf("reconnect presence: load presence: %w", err)
		}
		if facts.currentlyPresent() {
			reconnected = sess
			return nil
		}
		if sess.ParticipantCount >= maxParticipants {
			return ErrSessionFull
		}
		if sess.IsLocked && !facts.found {
			// Any existing eligible row necessarily predates the lock,
			// because locked rooms admit no new joins.
			return ErrSessionLocked
		}
		reconnected, err = admitIfCapacity(ctx, q, sess, userID, facts)
		return err
	})
	if err != nil {
		return Session{}, err
	}
	return reconnected, nil
}

// LeaveSession transitions a present participant out of the room and
// decrements the durable count. Leaving while absent is an idempotent no-op
// (FR-016).
func (r *Repository) LeaveSession(ctx context.Context, sessionID, userID string) (Session, error) {
	var left Session
	err := r.withTx(ctx, func(q querier) error {
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("leave session: lock session: %w", err)
		}
		left, err = leaveSessionInTx(ctx, q, sess, userID)
		return err
	})
	if err != nil {
		return Session{}, err
	}
	return left, nil
}

// leaveSessionInTx records one departure under the caller's session row lock.
func leaveSessionInTx(ctx context.Context, q querier, sess Session, userID string) (Session, error) {
	tag, err := q.Exec(ctx, markPresenceLeftQuery, sess.ID, userID)
	if err != nil {
		return Session{}, fmt.Errorf("leave session: mark presence left: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return sess, nil
	}
	left, err := scanSession(q.QueryRow(ctx, decrementParticipantCountQuery, sess.ID))
	if err != nil {
		return Session{}, fmt.Errorf("leave session: decrement count: %w", err)
	}
	return left, nil
}

// RemoveParticipant durably removes a participant: it sets removed_at, clears
// current presence and hand state, and decrements the count for a present
// participant. Duplicate removals converge without error; removing a
// participant who never joined reports ErrParticipantRemoved (FR-016).
func (r *Repository) RemoveParticipant(ctx context.Context, sessionID, userID string) (Session, error) {
	var removed Session
	err := r.withTx(ctx, func(q querier) error {
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("remove participant: lock session: %w", err)
		}
		facts, err := loadPresenceEligibility(ctx, q, sessionID, userID)
		if err != nil {
			return fmt.Errorf("remove participant: %w", err)
		}
		if !facts.found {
			return ErrParticipantRemoved
		}
		if facts.removed {
			removed = sess
			return nil
		}
		if _, err := q.Exec(ctx, removePresenceQuery, sessionID, userID); err != nil {
			return fmt.Errorf("remove participant: apply removal: %w", err)
		}
		if !facts.present {
			removed = sess
			return nil
		}
		removed, err = scanSession(q.QueryRow(ctx, decrementParticipantCountQuery, sessionID))
		if err != nil {
			return fmt.Errorf("remove participant: decrement count: %w", err)
		}
		return nil
	})
	if err != nil {
		return Session{}, err
	}
	return removed, nil
}

// SetHandRaised records a raised hand for a currently present participant.
// Duplicate deliveries converge on the single raised state (FR-016). A
// participant who never joined, is not currently present, or was removed
// reports ErrParticipantRemoved.
func (r *Repository) SetHandRaised(ctx context.Context, sessionID, userID string) error {
	tag, err := r.pool.Exec(ctx, raiseHandQuery, sessionID, userID)
	if err != nil {
		return fmt.Errorf("raise hand: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrParticipantRemoved
	}
	return nil
}

// SetHandLowered clears the hand state of a currently present participant;
// duplicate deliveries converge on the lowered state (FR-016).
func (r *Repository) SetHandLowered(ctx context.Context, sessionID, userID string) error {
	tag, err := r.pool.Exec(ctx, lowerHandQuery, sessionID, userID)
	if err != nil {
		return fmt.Errorf("lower hand: %w", err)
	}
	if tag.RowsAffected() == 0 {
		return ErrParticipantRemoved
	}
	return nil
}

// GetSession loads one session by its identifier.
func (r *Repository) GetSession(ctx context.Context, sessionID string) (Session, error) {
	found, err := scanSession(r.pool.QueryRow(ctx, findSessionByIDQuery, sessionID))
	if errors.Is(err, pgx.ErrNoRows) {
		return Session{}, ErrSessionNotFound
	}
	if err != nil {
		return Session{}, fmt.Errorf("get session: %w", err)
	}
	return found, nil
}

// ListSessionParticipants returns the authoritative presence snapshot for a
// session ordered by first join (FR-013). It reports the durable rows;
// filtering by current presence is a projection concern.
func (r *Repository) ListSessionParticipants(ctx context.Context, sessionID string) ([]ParticipantPresence, error) {
	rows, err := r.pool.Query(ctx, listSessionParticipantsQuery, sessionID)
	if err != nil {
		return nil, fmt.Errorf("list session participants: %w", err)
	}
	defer rows.Close()
	participants := []ParticipantPresence{}
	for rows.Next() {
		var p ParticipantPresence
		if err := rows.Scan(
			&p.SessionID, &p.UserID, &p.DisplayName, &p.Role, &p.FirstJoinedAt, &p.LastJoinedAt, &p.LastLeftAt,
			&p.ReconnectCount, &p.IsCurrentlyPresent, &p.RemovedAt, &p.HandRaisedAt,
		); err != nil {
			return nil, fmt.Errorf("scan session participant: %w", err)
		}
		participants = append(participants, p)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate session participants: %w", err)
	}
	return participants, nil
}

// ListRecoveryCandidates returns a bounded, deterministic page of sessions in
// one lifecycle state. It intentionally returns only durable session data;
// recovery attempt state is not persisted in MVP.
func (r *Repository) ListRecoveryCandidates(ctx context.Context, status SessionStatus, limit int) ([]Session, error) {
	if limit <= 0 {
		return []Session{}, nil
	}
	rows, err := r.pool.Query(ctx, listRecoveryCandidatesQuery, string(status), limit)
	if err != nil {
		return nil, fmt.Errorf("list recovery candidates: %w", err)
	}
	return collectRecoveryCandidates(rows, limit)
}

// ListRecoveryCandidatesAfterID returns the next keyset page of sessions in one
// lifecycle state ordered by immutable id. It lets the recovery sweep advance
// past candidates that never reach their completion condition.
func (r *Repository) ListRecoveryCandidatesAfterID(ctx context.Context, status SessionStatus, afterID string, limit int) ([]Session, error) {
	if limit <= 0 {
		return []Session{}, nil
	}
	rows, err := r.pool.Query(ctx, listRecoveryCandidatesAfterIDQuery, string(status), afterID, limit)
	if err != nil {
		return nil, fmt.Errorf("list recovery candidates after %q: %w", afterID, err)
	}
	return collectRecoveryCandidates(rows, limit)
}

// ListEndedSessions returns the sessions that ended since the given time, or
// all ended sessions without one, and any whose attendance is not final.
func (r *Repository) ListEndedSessions(ctx context.Context, since *time.Time) ([]EndedSession, error) {
	rows, err := r.pool.Query(ctx, listEndedSessionsQuery, since)
	if err != nil {
		return nil, fmt.Errorf("list ended sessions: %w", err)
	}
	ended, err := pgx.CollectRows(rows, pgx.RowToStructByPos[EndedSession])
	if err != nil {
		return nil, fmt.Errorf("read ended sessions: %w", err)
	}
	return ended, nil
}

func collectRecoveryCandidates(rows pgx.Rows, limit int) ([]Session, error) {
	defer rows.Close()
	candidates := make([]Session, 0, limit)
	for rows.Next() {
		candidate, err := scanSession(rows)
		if err != nil {
			return nil, fmt.Errorf("scan recovery candidate: %w", err)
		}
		candidates = append(candidates, candidate)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate recovery candidates: %w", err)
	}
	return candidates, nil
}

// TrySessionLock executes fn while holding the session's transaction-scoped
// advisory lock. Busy sessions are skipped without blocking the reconciler.
func (r *Repository) TrySessionLock(ctx context.Context, sessionID string, fn func(context.Context) error) (bool, error) {
	locked := false
	err := r.withTx(ctx, func(q querier) error {
		if err := q.QueryRow(ctx, tryLockSessionAdvisoryQuery, sessionID).Scan(&locked); err != nil {
			return fmt.Errorf("try lock session advisory key: %w", err)
		}
		if !locked {
			return nil
		}
		return fn(ctx)
	})
	return locked, err
}

// ActiveSession is a session that is going on now.
type ActiveSession struct {
	ID        string
	CircleID  string
	StartedAt time.Time
}

// ListActive returns what is going on in the given circles, earliest first. The
// caller decides whose circles they are.
func (r *Repository) ListActive(ctx context.Context, circleIDs []string) ([]ActiveSession, error) {
	rows, err := r.pool.Query(ctx, listActiveSessionsQuery, circleIDs)
	if err != nil {
		return nil, fmt.Errorf("list active sessions: %w", err)
	}
	active, err := pgx.CollectRows(rows, pgx.RowToStructByPos[ActiveSession])
	if err != nil {
		return nil, fmt.Errorf("read active sessions: %w", err)
	}
	return active, nil
}
