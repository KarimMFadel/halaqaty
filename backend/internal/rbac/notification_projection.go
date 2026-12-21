package rbac

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const (
	circleLifecycleNotificationTTL         = 24 * time.Hour
	studentJoinNotificationRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid AND cm.role = 'teacher' AND u.deleted_at IS NULL
ORDER BY cm.user_id`
	circleArchiveNotificationRecipientsQuery = `
SELECT cm.user_id
FROM circle_members cm
JOIN users u ON u.id = cm.user_id
WHERE cm.circle_id = $1::uuid AND u.deleted_at IS NULL
ORDER BY cm.user_id`
)

// ProjectStudentJoinedCircle creates the teacher history and push intent in
// the same transaction as the accepted membership insertion.
func (r *Repository) ProjectStudentJoinedCircle(ctx context.Context, circleID, studentID string) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return fmt.Errorf("project student circle-join notification: requires a source transaction")
	}
	circleUUID, err := uuid.Parse(circleID)
	if err != nil {
		return fmt.Errorf("project student circle-join notification: parse circle id: %w", err)
	}
	rows, err := tx.Query(ctx, studentJoinNotificationRecipientsQuery, circleUUID)
	if err != nil {
		return fmt.Errorf("project student circle-join notification: list teachers: %w", err)
	}
	recipients, err := scanCircleNotificationRecipients(rows)
	if err != nil {
		return fmt.Errorf("project student circle-join notification: %w", err)
	}
	studentUUID, err := uuid.Parse(studentID)
	if err != nil {
		return fmt.Errorf("project student circle-join notification: parse student id: %w", err)
	}
	now := time.Now().UTC()
	expires := now.Add(circleLifecycleNotificationTTL)
	for _, recipientID := range recipients {
		input := notifications.CreateInput{
			RecipientID:   recipientID,
			Type:          notifications.EventStudentJoinedCircle,
			SourceEventID: "student_joined_circle:" + circleUUID.String() + ":" + studentUUID.String(),
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: circleUUID},
			Title:         "A student joined your circle",
			Body:          "A student joined your circle.",
			CreatedAt:     &now,
			PushExpiresAt: expires,
		}
		if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
			return fmt.Errorf("project student circle-join notification for teacher %s: %w", recipientID, err)
		}
	}
	return nil
}

// ProjectCircleArchived creates one notice per current active member in the
// same transaction as the archive transition.
func (r *Repository) ProjectCircleArchived(ctx context.Context, circleID string) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return fmt.Errorf("project circle archive notifications: requires a source transaction")
	}
	circleUUID, err := uuid.Parse(circleID)
	if err != nil {
		return fmt.Errorf("project circle archive notifications: parse circle id: %w", err)
	}
	rows, err := tx.Query(ctx, circleArchiveNotificationRecipientsQuery, circleUUID)
	if err != nil {
		return fmt.Errorf("project circle archive notifications: list members: %w", err)
	}
	recipients, err := scanCircleNotificationRecipients(rows)
	if err != nil {
		return fmt.Errorf("project circle archive notifications: %w", err)
	}
	now := time.Now().UTC()
	expires := now.Add(circleLifecycleNotificationTTL)
	for _, recipientID := range recipients {
		input := notifications.CreateInput{
			RecipientID:   recipientID,
			Type:          notifications.EventCircleArchived,
			SourceEventID: "circle_archived:" + circleID,
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: circleUUID},
			Title:         "Circle archived",
			Body:          "A circle you joined has been archived.",
			CreatedAt:     &now,
			PushExpiresAt: expires,
		}
		if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
			return fmt.Errorf("project circle archive notification for member %s: %w", recipientID, err)
		}
	}
	return nil
}

// ProjectCircleInvitation stores the addressed recipient's history and push intent atomically.
func (r *Repository) ProjectCircleInvitation(ctx context.Context, invitation CircleInvitation) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return fmt.Errorf("project circle invitation notification: requires a source transaction")
	}
	invitationID, err := uuid.Parse(invitation.ID)
	if err != nil {
		return fmt.Errorf("project circle invitation notification: parse invitation id: %w", err)
	}
	recipientID, err := uuid.Parse(invitation.RecipientUserID)
	if err != nil {
		return fmt.Errorf("project circle invitation notification: parse recipient id: %w", err)
	}
	now := time.Now().UTC()
	input := notifications.CreateInput{
		RecipientID:   recipientID,
		Type:          notifications.EventCircleInvitation,
		SourceEventID: "circle_invitation:" + invitationID.String(),
		SourceRef:     notifications.SourceRef{Type: notifications.SourceInvitation, ID: invitationID},
		Title:         "Circle invitation",
		Body:          "You have a circle invitation. Open the app to review it.",
		CreatedAt:     &now,
		PushExpiresAt: now.Add(circleLifecycleNotificationTTL),
	}
	if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
		return fmt.Errorf("project circle invitation notification: %w", err)
	}
	return nil
}

// ProjectOwnershipTransferRequested tells the recipient about a request.
func (r *Repository) ProjectOwnershipTransferRequested(ctx context.Context, transfer OwnershipTransfer) error {
	return r.projectOwnershipTransfer(ctx, transfer, transfer.ToUserID, notifications.CreateInput{
		Type:  notifications.EventOwnershipTransferRequested,
		Title: "New circle request",
		Body:  "Open it to read and answer.",
	})
}

// ProjectOwnershipTransferDecided tells the sender that there is an answer. The
// text is the same for an acceptance and a refusal (FR-039).
func (r *Repository) ProjectOwnershipTransferDecided(ctx context.Context, transfer OwnershipTransfer) error {
	return r.projectOwnershipTransfer(ctx, transfer, transfer.FromUserID, notifications.CreateInput{
		Type:  notifications.EventOwnershipTransferDecided,
		Title: "Answer to your request",
		Body:  "Open it for details.",
	})
}

func (r *Repository) projectOwnershipTransfer(ctx context.Context, transfer OwnershipTransfer, recipientID string, input notifications.CreateInput) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return fmt.Errorf("project %s notification: requires a source transaction", input.Type)
	}
	transferID, err := uuid.Parse(transfer.ID)
	if err != nil {
		return fmt.Errorf("project %s notification: parse transfer id: %w", input.Type, err)
	}
	if input.RecipientID, err = uuid.Parse(recipientID); err != nil {
		return fmt.Errorf("project %s notification: parse recipient id: %w", input.Type, err)
	}
	now := time.Now().UTC()
	input.SourceEventID = string(input.Type) + ":" + transfer.ID
	input.SourceRef = notifications.SourceRef{Type: notifications.SourceOwnershipTransfer, ID: transferID}
	input.CreatedAt = &now
	input.PushExpiresAt = now.Add(circleLifecycleNotificationTTL)
	if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
		return fmt.Errorf("project %s notification: %w", input.Type, err)
	}
	return nil
}

// OwnershipTransferEligibilityRecheck reports whether a request may still be
// answered by the recipient of its notice.
func (r *Repository) OwnershipTransferEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceOwnershipTransfer {
		return false, nil
	}
	transfer, err := r.FindOwnershipTransfer(ctx, intent.SourceRef.ID.String())
	if errors.Is(err, ErrTransferNotFound) {
		return false, nil
	}
	if err != nil {
		return false, fmt.Errorf("check ownership transfer notification eligibility: %w", err)
	}
	return transfer.State == transferPending && transfer.ToUserID == intent.UserID.String(), nil
}

func scanCircleNotificationRecipients(rows pgx.Rows) ([]uuid.UUID, error) {
	defer rows.Close()
	var recipients []uuid.UUID
	for rows.Next() {
		var recipientID uuid.UUID
		if err := rows.Scan(&recipientID); err != nil {
			return nil, fmt.Errorf("scan recipient: %w", err)
		}
		recipients = append(recipients, recipientID)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate recipients: %w", err)
	}
	return recipients, nil
}

// InvitationEligibilityRecheck checks the current source authorization before push delivery.
func (r *Repository) InvitationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceInvitation || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	var eligible bool
	if err := r.q.QueryRow(ctx, invitationNotificationEligibleQuery, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check invitation notification eligibility: %w", err)
	}
	return eligible, nil
}

// StudentJoinedCircleEligibilityRecheck checks whether the recipient is
// still a teacher in the circle and the circle is not archived.
func (r *Repository) StudentJoinedCircleEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceCircle || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	var eligible bool
	if err := r.q.QueryRow(ctx, studentJoinedCircleNotificationEligibleQuery, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check student joined circle notification eligibility: %w", err)
	}
	return eligible, nil
}
