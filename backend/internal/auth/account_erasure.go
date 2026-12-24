package auth

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/pgtx"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ChatErasure erases a person's messages and upload names in the caller's
// transaction. The chat package owns those tables.
type ChatErasure func(ctx context.Context, tx pgx.Tx, userID string) error

// SetChatErasure configures the chat part of EraseAccount, which fails without it.
func (r *SessionRepository) SetChatErasure(erase ChatErasure) { r.eraseChat = erase }

// ListDueErasures pages the accounts past their erasure date, by user ID.
func (r *SessionRepository) ListDueErasures(ctx context.Context, afterID *string, limit int) ([]string, error) {
	rows, err := r.pool.Query(ctx, listDueErasuresQuery, afterID, limit)
	if err != nil {
		return nil, fmt.Errorf("list due erasures: %w", err)
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, fmt.Errorf("read due erasures: %w", err)
	}
	return ids, nil
}

// OverdueErasures counts the accounts past their erasure date that are not
// finished, and tells how long ago the oldest date was. withFiles lists the
// erased accounts that still have stored files.
func (r *SessionRepository) OverdueErasures(ctx context.Context, withFiles []string) (count int, oldest time.Duration, err error) {
	var seconds int64
	if err := r.pool.QueryRow(ctx, overdueErasuresQuery, withFiles).Scan(&count, &seconds); err != nil {
		return 0, 0, fmt.Errorf("count overdue erasures: %w", err)
	}
	return count, time.Duration(seconds) * time.Second, nil
}

// EraseAccount removes a person's data from the database in one transaction, if
// their erasure date has passed. It returns false when there was nothing to do:
// the account is not due, was restored, is already erased, or is locked by
// another transaction. The files and the Firebase identity are later steps.
// OwnerErasedNoticeProjector writes, in the erasure transaction, the notice
// that the owner of an archived circle was erased; staff are told they may take
// it over.
type OwnerErasedNoticeProjector func(ctx context.Context, tx pgx.Tx, recipientID, circleID, ownerID uuid.UUID, staff bool, now time.Time) error

// EnableOwnerErasedNotices tells every current member of an archived circle,
// when its owner is erased, that the circle stays archived; its teachers and
// supervisors learn they may take it over (Karim, 2026-12-23).
func (r *SessionRepository) EnableOwnerErasedNotices(notice OwnerErasedNoticeProjector) {
	r.ownerErasedNotice = notice
}

func (r *SessionRepository) EraseAccount(ctx context.Context, userID string) (bool, error) {
	if r.eraseChat == nil {
		return false, errors.New("erase account: chat erasure is not configured")
	}
	return pgtx.RetryDeadlock(func() (bool, error) { return r.eraseAccountOnce(ctx, userID) })
}

func (r *SessionRepository) eraseAccountOnce(ctx context.Context, userID string) (bool, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return false, fmt.Errorf("begin account erasure: %w", err)
	}
	defer func() { _ = tx.Rollback(ctx) }()
	if r.ownerErasedNotice != nil && r.wrapNotificationTx != nil {
		tx = r.wrapNotificationTx(tx)
	}

	var keepName bool
	err = tx.QueryRow(ctx, lockDueAccountQuery, userID).Scan(&keepName)
	if errors.Is(err, pgx.ErrNoRows) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("lock account for erasure: %w", err)
	}
	if err := r.eraseChat(ctx, tx, userID); err != nil {
		return false, fmt.Errorf("erase chat: %w", err)
	}
	if err := r.keepClosedEmail(ctx, tx, userID); err != nil {
		return false, err
	}
	for _, step := range erasureSteps(keepName) {
		if _, err := tx.Exec(ctx, step.query, userID); err != nil {
			return false, fmt.Errorf("erase %s: %w", step.name, err)
		}
	}
	if err := r.notifyOwnerErased(ctx, tx, userID); err != nil {
		return false, err
	}
	if err := tx.Commit(ctx); err != nil {
		return false, fmt.Errorf("commit account erasure: %w", err)
	}
	return true, nil
}

// notifyOwnerErased tells the current members of each archived circle the
// erased person owned that it stays archived until staff take it over.
func (r *SessionRepository) notifyOwnerErased(ctx context.Context, tx pgx.Tx, userID string) error {
	if r.ownerErasedNotice == nil {
		return nil
	}
	rows, err := tx.Query(ctx, ownerErasedCircleMembersQuery, userID)
	if err != nil {
		return fmt.Errorf("list members of the erased owner's circles: %w", err)
	}
	type member struct {
		CircleID, UserID uuid.UUID
		Staff            bool
	}
	members, err := pgx.CollectRows(rows, pgx.RowToStructByPos[member])
	if err != nil {
		return fmt.Errorf("read members of the erased owner's circles: %w", err)
	}
	owner, err := uuid.Parse(userID)
	if err != nil {
		return fmt.Errorf("erased owner ID: %w", err)
	}
	now := time.Now().UTC()
	for _, m := range members {
		if err := r.ownerErasedNotice(ctx, tx, m.UserID, m.CircleID, owner, m.Staff, now); err != nil {
			return fmt.Errorf("create owner erased notice: %w", err)
		}
	}
	return nil
}

type erasureStep struct{ name, query string }

// erasureSteps lists the statements after the chat erasure. Each takes the user
// ID. The "Erasure inventory" of the F-001 data model gives the reasons.
func erasureSteps(keepName bool) []erasureStep {
	steps := []erasureStep{
		{"notifications", deleteNotificationsQuery},
		{"notification preferences", deleteNotificationPreferencesQuery},
		{"sessions", deleteUserSessionsQuery},
		{"device tokens", deleteUserDeviceTokensQuery},
		{"invitations", revokePendingInvitationsQuery},
		{"ownership transfers", cancelOwnershipTransfersQuery},
		{"warnings and closures", deleteAccountActionsQuery},
		{"join requests", deleteJoinRequestsQuery},
		{"join request decisions", forgetJoinRequestDecisionsQuery},
		{"next assignments", deleteNextAssignmentsQuery},
	}
	if keepName {
		steps = append(steps, erasureStep{"profile", eraseProfileKeepingNameQuery})
	} else {
		steps = append(steps,
			erasureStep{"profile", deleteProfileQuery},
			erasureStep{"progress notes", eraseProgressNotesQuery},
			erasureStep{"queue notes", eraseQueueNotesQuery},
			erasureStep{"grade change notes", eraseGradeChangeNotesQuery},
			erasureStep{"attendance correction reasons", eraseAttendanceCorrectionReasonsQuery},
		)
	}
	return append(steps, erasureStep{"account", markAccountErasedQuery})
}

// ListErasedForExport reads the erased-account list that the erasure worker
// writes off the server (SP-002, SP-003).
func (r *SessionRepository) ListErasedForExport(ctx context.Context) ([]ErasedListEntry, error) {
	rows, err := r.pool.Query(ctx, listErasedForExportQuery)
	if err != nil {
		return nil, fmt.Errorf("list erased accounts for export: %w", err)
	}
	entries, err := pgx.CollectRows(rows, func(row pgx.CollectableRow) (ErasedListEntry, error) {
		var entry ErasedListEntry
		err := row.Scan(&entry.UserID, &entry.EraseAfter, &entry.KeepName)
		return entry, err
	})
	if err != nil {
		return nil, fmt.Errorf("read erased accounts for export: %w", err)
	}
	return entries, nil
}
