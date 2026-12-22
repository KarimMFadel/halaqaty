package sessions

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// DatabaseTime returns the database clock, so a provider snapshot can be
// ordered against recorded joins and departures.
func (r *Repository) DatabaseTime(ctx context.Context) (time.Time, error) {
	var now time.Time
	if err := r.pool.QueryRow(ctx, databaseTimeQuery).Scan(&now); err != nil {
		return time.Time{}, fmt.Errorf("read database time: %w", err)
	}
	return now, nil
}

// FindRoomPresence returns the active session using roomRef and whether userID
// is recorded as present in it. ErrSessionNotFound covers unknown rooms and
// sessions that are no longer active.
func (r *Repository) FindRoomPresence(ctx context.Context, roomRef MediaRoomRef, userID string) (string, bool, error) {
	var sessionID string
	var present bool
	err := r.pool.QueryRow(ctx, findRoomPresenceQuery, string(roomRef), userID).Scan(&sessionID, &present)
	if errors.Is(err, pgx.ErrNoRows) {
		return "", false, ErrSessionNotFound
	}
	if err != nil {
		return "", false, fmt.Errorf("find room presence: %w", err)
	}
	return sessionID, present, nil
}

// ReconcilePresence aligns recorded presence with the people the provider had
// connected at observedAt. It is idempotent, and anything recorded after
// observedAt wins over the snapshot. It returns who it restored as present and
// who it recorded as gone.
func (r *Repository) ReconcilePresence(ctx context.Context, sessionID string, connected []string, observedAt time.Time) (PresenceChanges, error) {
	if connected == nil {
		connected = []string{}
	}
	var changes PresenceChanges
	err := r.withTx(ctx, func(q querier) error {
		if err := lockSessionAdvisory(ctx, q, sessionID); err != nil {
			return err
		}
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("reconcile presence: lock session: %w", err)
		}
		if sess.Status != SessionStatusActive {
			return nil
		}
		rows, err := q.Query(ctx, markDisconnectedAbsentQuery, sessionID, connected, observedAt, connectionGrace.Seconds())
		if err == nil {
			changes.Departed, err = pgx.CollectRows(rows, pgx.RowTo[string])
		}
		if err != nil {
			return fmt.Errorf("reconcile presence: mark absent: %w", err)
		}
		rows, err = q.Query(ctx, markConnectedPresentQuery, sessionID, connected, observedAt, maxParticipants)
		if err == nil {
			changes.Restored, err = pgx.CollectRows(rows, pgx.RowTo[string])
		}
		if err != nil {
			return fmt.Errorf("reconcile presence: mark present: %w", err)
		}
		if len(changes.Departed) == 0 && len(changes.Restored) == 0 {
			return nil
		}
		if _, err := q.Exec(ctx, recountParticipantsQuery, sessionID); err != nil {
			return fmt.Errorf("reconcile presence: recount: %w", err)
		}
		return nil
	})
	if err != nil {
		return PresenceChanges{}, err
	}
	return changes, nil
}

// BarredParticipants returns the connected people who may no longer be in the
// session: their account was closed, or they were removed from the session or
// its circle. Identities that are not user IDs are ignored.
func (r *Repository) BarredParticipants(ctx context.Context, sessionID string, connected []string) ([]string, error) {
	userIDs := make([]uuid.UUID, 0, len(connected))
	for _, identity := range connected {
		if id, err := uuid.Parse(identity); err == nil {
			userIDs = append(userIDs, id)
		}
	}
	if len(userIDs) == 0 {
		return nil, nil
	}
	rows, err := r.pool.Query(ctx, barredParticipantsQuery, sessionID, userIDs)
	if err != nil {
		return nil, fmt.Errorf("find barred participants: %w", err)
	}
	barred, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, fmt.Errorf("read barred participants: %w", err)
	}
	return barred, nil
}

// EndExpiredSession ends an active session that reached the duration limit or,
// when checkIdle allows it, has been empty for IdleTimeout. The limits are
// evaluated under the session advisory lock, so an ending cannot race a join. A
// busy session is left for the next sweep.
func (r *Repository) EndExpiredSession(ctx context.Context, sessionID string, checkIdle bool) (Session, bool, error) {
	var ended Session
	expired := false
	err := r.withTx(ctx, func(q querier) error {
		locked := false
		if err := q.QueryRow(ctx, tryLockSessionAdvisoryQuery, sessionID).Scan(&locked); err != nil {
			return fmt.Errorf("end expired session: try lock: %w", err)
		}
		if !locked {
			return nil
		}
		var reason EndReason
		err := q.QueryRow(ctx, expiredReasonQuery, sessionID, MaxDuration.Seconds(), IdleTimeout.Seconds(), checkIdle).Scan(&reason)
		if errors.Is(err, pgx.ErrNoRows) {
			return nil
		}
		if err != nil {
			return fmt.Errorf("end expired session: evaluate limits: %w", err)
		}
		if reason == "" {
			return nil
		}
		ended, err = r.endSessionInTx(ctx, q, sessionID, reason)
		expired = err == nil
		return err
	})
	if err != nil {
		return Session{}, false, err
	}
	return ended, expired, nil
}

// DepartSession records userID leaving. With askIfLastManager, the last present
// teacher or supervisor of an active session is not recorded as left; the
// result asks for their choice instead. The session row lock orders two managers
// leaving together, so the second one is asked.
func (r *Repository) DepartSession(ctx context.Context, sessionID, userID string, askIfLastManager bool) (Departure, error) {
	var departure Departure
	err := r.withTx(ctx, func(q querier) error {
		sess, err := scanSession(q.QueryRow(ctx, lockSessionByIDQuery, sessionID))
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("depart session: lock session: %w", err)
		}
		var isManager, otherManager bool
		var othersPresent int
		err = q.QueryRow(ctx, departureFactsQuery, sessionID, userID).Scan(&isManager, &otherManager, &othersPresent)
		if errors.Is(err, pgx.ErrNoRows) {
			return ErrSessionNotFound
		}
		if err != nil {
			return fmt.Errorf("depart session: load facts: %w", err)
		}
		if askIfLastManager && sess.Status == SessionStatusActive && isManager && !otherManager {
			departure.OthersPresent = othersPresent
			return nil
		}
		if _, err := leaveSessionInTx(ctx, q, sess, userID); err != nil {
			return err
		}
		departure.Left = true
		return nil
	})
	if err != nil {
		return Departure{}, err
	}
	return departure, nil
}
