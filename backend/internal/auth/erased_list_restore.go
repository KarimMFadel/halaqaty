package auth

import (
	"bytes"
	"context"
	"encoding/csv"
	"errors"
	"fmt"
	"io"
	"slices"
	"strconv"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ArchivedCircle is a circle that restore step 4 archived, with the erased or
// leaving person who still owned it.
type ArchivedCircle struct {
	CircleID, OwnerID uuid.UUID
}

// ErasedListRestore says what re-applying the list changed.
type ErasedListRestore struct {
	// Reapplied counts the listed accounts found open or waiting in the
	// restored database. IDs missing from it were created after the dump.
	Reapplied       int
	ArchivedCircles []ArchivedCircle
}

// erasedListTimeLayouts are the date forms of the two lists: the worker writes
// RFC 3339, and psql prints the daily list as "2006-01-02 15:04:05.999999+00".
var erasedListTimeLayouts = []string{time.RFC3339Nano, "2006-01-02 15:04:05.999999-07", "2006-01-02 15:04:05.999999-07:00"}

// ParseErasedLists reads one or more lists, joined, in the columns the worker
// and the daily backup write: ID, erasure date, keep_name. When an ID appears
// more than once, the latest erasure date wins with its keep_name: that is the
// newest request.
func ParseErasedLists(r io.Reader) ([]ErasedListEntry, error) {
	reader := csv.NewReader(r)
	reader.FieldsPerRecord = 3
	latest := map[string]ErasedListEntry{}
	for line := 1; ; line++ {
		record, err := reader.Read()
		if errors.Is(err, io.EOF) {
			break
		}
		if err != nil {
			return nil, fmt.Errorf("read erased list line %d: %w", line, err)
		}
		id, err := uuid.Parse(record[0])
		if err != nil {
			return nil, fmt.Errorf("erased list line %d: the account ID is not a UUID", line)
		}
		eraseAfter, err := parseErasedListTime(record[1])
		if err != nil {
			return nil, fmt.Errorf("erased list line %d: %w", line, err)
		}
		keepName, err := strconv.ParseBool(record[2])
		if err != nil {
			return nil, fmt.Errorf("erased list line %d: keep_name is not t or f", line)
		}
		entry := ErasedListEntry{UserID: id.String(), EraseAfter: eraseAfter, KeepName: keepName}
		if earlier, ok := latest[entry.UserID]; !ok || entry.EraseAfter.After(earlier.EraseAfter) {
			latest[entry.UserID] = entry
		}
	}
	entries := make([]ErasedListEntry, 0, len(latest))
	for _, entry := range latest {
		entries = append(entries, entry)
	}
	slices.SortFunc(entries, func(a, b ErasedListEntry) int { return bytes.Compare([]byte(a.UserID), []byte(b.UserID)) })
	return entries, nil
}

func parseErasedListTime(value string) (time.Time, error) {
	for _, layout := range erasedListTimeLayouts {
		if parsed, err := time.Parse(layout, value); err == nil {
			return parsed.UTC(), nil
		}
	}
	return time.Time{}, fmt.Errorf("the erasure date %q is not a date with a time zone", value)
}

// EnableCircleTakeoverNotices sets the notice that restore step 4 writes to the
// current teachers and supervisors of each circle it archives (F-001 T149).
func (r *SessionRepository) EnableCircleTakeoverNotices(notice ArchiveNoticeProjector) {
	r.takeoverNotice = notice
}

// ReapplyErasedList is restore step 4 (DEPLOYMENT.md section 8). In one
// transaction it marks every listed account for erasure again with its original
// date, signs it out and cancels its waiting requests, makes the worker delete
// again files that a file-store snapshot brought back, and archives the circles
// a listed person still owns, with the archive notices to their members and the
// takeover notice to their teachers and supervisors (SP-003, SP-004, T149). It
// needs both notices (EnableStaffClosure, EnableCircleTakeoverNotices). Running
// it again changes nothing more.
func (r *SessionRepository) ReapplyErasedList(ctx context.Context, entries []ErasedListEntry) (ErasedListRestore, error) {
	if r.archiveNotice == nil || r.takeoverNotice == nil {
		return ErasedListRestore{}, errors.New("re-apply the erased list: archive and takeover notices are not configured")
	}
	tx, err := r.pool.BeginTx(ctx, pgx.TxOptions{})
	if err != nil {
		return ErasedListRestore{}, fmt.Errorf("begin re-applying the erased list: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if r.wrapNotificationTx != nil {
		tx = r.wrapNotificationTx(tx)
	}

	ids := make([]string, len(entries))
	for i, entry := range entries {
		ids[i] = entry.UserID
	}
	circles, err := lockListedOwnedCircles(ctx, tx, ids)
	if err != nil {
		return ErasedListRestore{}, err
	}
	var result ErasedListRestore
	for _, entry := range entries {
		tag, err := tx.Exec(ctx, reapplyErasureQuery, entry.UserID, entry.EraseAfter, entry.KeepName)
		if err != nil {
			return ErasedListRestore{}, fmt.Errorf("re-apply erasure: %w", err)
		}
		if tag.RowsAffected() == 0 {
			continue
		}
		result.Reapplied++
		for _, query := range []string{cancelOwnershipTransfersQuery, cancelJoinRequestsQuery, deleteUserSessionsQuery} {
			if _, err := tx.Exec(ctx, query, entry.UserID); err != nil {
				return ErasedListRestore{}, fmt.Errorf("close re-applied account: %w", err)
			}
		}
	}
	if _, err := tx.Exec(ctx, reopenErasedUploadsQuery); err != nil {
		return ErasedListRestore{}, fmt.Errorf("reopen erased uploads: %w", err)
	}
	if err := r.archiveListedCircles(ctx, tx, circles); err != nil {
		return ErasedListRestore{}, err
	}
	if err := tx.Commit(ctx); err != nil {
		return ErasedListRestore{}, fmt.Errorf("commit re-applying the erased list: %w", err)
	}
	result.ArchivedCircles = circles
	return result, nil
}

// lockListedOwnedCircles takes the archive locks, then the circle rows, the
// order account closure uses.
func lockListedOwnedCircles(ctx context.Context, tx pgx.Tx, ids []string) ([]ArchivedCircle, error) {
	rows, err := tx.Query(ctx, listedOwnedActiveCirclesQuery, ids)
	if err != nil {
		return nil, fmt.Errorf("list owned circles of listed accounts: %w", err)
	}
	found, err := pgx.CollectRows(rows, pgx.RowToStructByPos[ArchivedCircle])
	if err != nil {
		return nil, fmt.Errorf("read owned circles of listed accounts: %w", err)
	}
	circleIDs := make([]uuid.UUID, len(found))
	for i, circle := range found {
		if _, err := tx.Exec(ctx, lockCircleArchiveQuery, circle.CircleID); err != nil {
			return nil, fmt.Errorf("lock circle archive: %w", err)
		}
		circleIDs[i] = circle.CircleID
	}
	rows, err = tx.Query(ctx, lockListedOwnedCirclesQuery, circleIDs, ids)
	if err != nil {
		return nil, fmt.Errorf("lock owned circles of listed accounts: %w", err)
	}
	circles, err := pgx.CollectRows(rows, pgx.RowToStructByPos[ArchivedCircle])
	if err != nil {
		return nil, fmt.Errorf("read locked circles of listed accounts: %w", err)
	}
	return circles, nil
}

func (r *SessionRepository) archiveListedCircles(ctx context.Context, tx pgx.Tx, circles []ArchivedCircle) error {
	if len(circles) == 0 {
		return nil
	}
	ids := make([]uuid.UUID, len(circles))
	for i, circle := range circles {
		ids[i] = circle.CircleID
		if err := r.notifyCircleMembers(ctx, tx, circle.OwnerID.String(), []uuid.UUID{circle.CircleID}); err != nil {
			return err
		}
		if err := r.offerCircleTakeover(ctx, tx, circle); err != nil {
			return err
		}
	}
	for _, query := range []string{archiveCirclesQuery, cancelArchivedCirclesJoinRequestsQuery, cancelCirclesOwnershipTransfersQuery} {
		if _, err := tx.Exec(ctx, query, ids); err != nil {
			return fmt.Errorf("archive owned circles of listed accounts: %w", err)
		}
	}
	return nil
}

// offerCircleTakeover tells the circle's current teachers and supervisors, with
// open accounts, that they may take it over (OQ-071, Karim 2026-12-23).
func (r *SessionRepository) offerCircleTakeover(ctx context.Context, tx pgx.Tx, circle ArchivedCircle) error {
	rows, err := tx.Query(ctx, circleTakeoverNoticeRecipientsQuery, circle.CircleID, circle.OwnerID)
	if err != nil {
		return fmt.Errorf("list staff to offer the circle: %w", err)
	}
	staff, err := pgx.CollectRows(rows, pgx.RowTo[uuid.UUID])
	if err != nil {
		return fmt.Errorf("read staff to offer the circle: %w", err)
	}
	now := time.Now().UTC()
	for _, member := range staff {
		if err := r.takeoverNotice(ctx, tx, member, circle.CircleID, now); err != nil {
			return fmt.Errorf("create takeover notice: %w", err)
		}
	}
	return nil
}
