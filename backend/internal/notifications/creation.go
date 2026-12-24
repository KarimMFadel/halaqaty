package notifications

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ProjectAccountClosureNotice writes one mandatory archive notice in the caller's transaction.
func ProjectAccountClosureNotice(ctx context.Context, tx pgx.Tx, recipientID, circleID uuid.UUID, now time.Time) error {
	_, _, err := CreateInTx(ctx, tx, CreateInput{
		RecipientID: recipientID, Type: EventCircleArchived,
		SourceEventID: "manager_deletion_circle_archived:" + circleID.String(),
		SourceRef:     SourceRef{Type: SourceCircle, ID: circleID},
		Title:         "Circle archived", Body: "A circle you joined has been archived.",
		CreatedAt: &now, PushExpiresAt: now.Add(30 * 24 * time.Hour), PreferenceOverride: true,
	})
	if err != nil {
		return fmt.Errorf("project account closure notice: %w", err)
	}
	return nil
}

// ProjectCircleTakeoverAvailable tells one current teacher or supervisor, in the
// caller's transaction, that restore step 4 or a closure by app staff archived
// their circle and that they may take it over (F-001 T149, F-022). After a
// restore the takeover opens when the owner is erased again. Each archive is its
// own event, so a circle archived again is announced again.
func ProjectCircleTakeoverAvailable(ctx context.Context, tx pgx.Tx, recipientID, circleID uuid.UUID, now time.Time) error {
	_, _, err := CreateInTx(ctx, tx, CreateInput{
		RecipientID: recipientID, Type: EventCircleTakeoverAvailable,
		SourceEventID: fmt.Sprintf("%s:%s:%d", EventCircleTakeoverAvailable, circleID, now.UnixNano()),
		SourceRef:     SourceRef{Type: SourceCircle, ID: circleID},
		Title:         "Circle archived", Body: "A circle you teach or supervise in was archived. Its owner can no longer manage it. When you can take it over, its page shows the button.",
		CreatedAt: &now, PushExpiresAt: now.Add(30 * 24 * time.Hour),
	})
	if err != nil {
		return fmt.Errorf("project circle takeover notice: %w", err)
	}
	return nil
}

// ProjectCircleOwnerErased tells one current member, in the erasure
// transaction, that the owner of their archived circle was erased. Teachers and
// supervisors learn they may take it over; everyone else that it stays
// archived until one of them does (Karim, 2026-12-23). The source names the
// owner, so a later owner's erasure is announced again.
func ProjectCircleOwnerErased(ctx context.Context, tx pgx.Tx, recipientID, circleID, ownerID uuid.UUID, staff bool, now time.Time) error {
	input := CreateInput{
		RecipientID:   recipientID,
		SourceEventID: circleOwnerErasedSource + circleID.String() + ":" + ownerID.String(),
		SourceRef:     SourceRef{Type: SourceCircle, ID: circleID},
		CreatedAt:     &now, PushExpiresAt: now.Add(30 * 24 * time.Hour),
	}
	if staff {
		input.Type, input.Title = EventCircleTakeoverAvailable, "You can take over a circle"
		input.Body = "The account of the owner of a circle you teach or supervise in was removed. You can take it over and reopen it."
	} else {
		input.Type, input.Title, input.PreferenceOverride = EventCircleArchived, "Circle archived", true
		input.Body = "The account of the owner of a circle you joined was removed. The circle stays archived until one of its teachers or supervisors takes it over."
	}
	if _, _, err := CreateInTx(ctx, tx, input); err != nil {
		return fmt.Errorf("project circle owner erased notice: %w", err)
	}
	return nil
}

// ProjectReportReceived tells one app staff member, in the caller's
// transaction, that a report is waiting. It names nobody.
func ProjectReportReceived(ctx context.Context, tx pgx.Tx, recipientID, reportID uuid.UUID, now time.Time) error {
	return projectModerationNotice(ctx, tx, CreateInput{
		RecipientID: recipientID, Type: EventReportReceived,
		SourceRef: SourceRef{Type: SourceReport, ID: reportID},
		Title:     "New report", Body: "A report is waiting for your review.",
	}, now)
}

// ProjectAccountWarning tells a person, in the caller's transaction, that app
// staff warned them. The reason is shown only inside the app.
func ProjectAccountWarning(ctx context.Context, tx pgx.Tx, recipientID, actionID uuid.UUID, now time.Time) error {
	return projectModerationNotice(ctx, tx, CreateInput{
		RecipientID: recipientID, Type: EventAccountWarning,
		SourceRef: SourceRef{Type: SourceAccountAction, ID: actionID},
		Title:     "Message about your account", Body: "Open the app to read an important message from the Halaqaty team.",
	}, now)
}

// ProjectCircleReopenedByStaff tells one member that the circle is open again
// because app staff reversed the closure of its owner's account.
func ProjectCircleReopenedByStaff(ctx context.Context, tx pgx.Tx, recipientID, circleID uuid.UUID, now time.Time) error {
	_, _, err := CreateInTx(ctx, tx, CreateInput{
		RecipientID: recipientID, Type: EventCircleReopened,
		SourceEventID: fmt.Sprintf("%s:%s:%d", EventCircleReopened, circleID, now.UnixNano()),
		SourceRef:     SourceRef{Type: SourceCircle, ID: circleID},
		Title:         "Circle reopened", Body: "A circle you are in is open again.",
		CreatedAt: &now, PushExpiresAt: now.Add(moderationNoticeTTL),
	})
	if err != nil {
		return fmt.Errorf("project circle reopened by staff: %w", err)
	}
	return nil
}

const moderationNoticeTTL = 30 * 24 * time.Hour

func projectModerationNotice(ctx context.Context, tx pgx.Tx, input CreateInput, now time.Time) error {
	input.SourceEventID = string(input.Type) + ":" + input.SourceRef.ID.String()
	input.CreatedAt, input.PushExpiresAt = &now, now.Add(moderationNoticeTTL)
	if _, _, err := CreateInTx(ctx, tx, input); err != nil {
		return fmt.Errorf("project %s notice: %w", input.Type, err)
	}
	return nil
}

// Create atomically stores one recipient history item and durable delivery intent.
func (r *Repository) Create(ctx context.Context, input CreateInput) (uuid.UUID, bool, error) {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return uuid.Nil, false, fmt.Errorf("begin notification creation: %w", err)
	}
	tx = r.WrapCreationTx(tx)
	defer func() { _ = tx.Rollback(ctx) }()

	id, inserted, err := CreateInTx(ctx, tx, input)
	if err != nil {
		return uuid.Nil, false, err
	}
	if err := tx.Commit(ctx); err != nil {
		return uuid.Nil, false, fmt.Errorf("commit notification creation: %w", err)
	}
	return id, inserted, nil
}

// CreateInTx writes history and delivery intent inside the source transition transaction.
func CreateInTx(ctx context.Context, tx pgx.Tx, input CreateInput) (uuid.UUID, bool, error) {
	if !knownEventType(input.Type) {
		return uuid.Nil, false, fmt.Errorf("unknown notification type %q", input.Type)
	}
	if input.PreferenceOverride && input.Type != EventCircleArchived {
		return uuid.Nil, false, errors.New("preference override is valid only for circle archive notices")
	}
	input.SourceEventID = strings.TrimSpace(input.SourceEventID)
	if input.SourceEventID == "" || input.RecipientID == uuid.Nil || input.SourceRef.ID == uuid.Nil ||
		input.Title == "" || input.Body == "" || input.PushExpiresAt.IsZero() {
		return uuid.Nil, false, errors.New("notification projection is incomplete")
	}
	if !knownSourceRefType(input.SourceRef.Type) {
		return uuid.Nil, false, fmt.Errorf("unknown notification source reference type %q", input.SourceRef.Type)
	}

	var createdAt any
	if input.CreatedAt != nil {
		createdAt = input.CreatedAt.UTC()
	}
	var id uuid.UUID
	err := tx.QueryRow(ctx, insertNotificationQuery,
		input.RecipientID,
		input.Type,
		input.SourceEventID,
		input.SourceRef.Type,
		input.SourceRef.ID,
		strings.TrimSpace(input.Title),
		strings.TrimSpace(input.Body),
		createdAt,
		input.PushExpiresAt.UTC(),
		input.PreferenceOverride,
		input.SuppressPush,
	).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		var existingID uuid.UUID
		var existingRef SourceRef
		if err := tx.QueryRow(ctx, findNotificationIDBySourceQuery,
			input.RecipientID, input.Type, input.SourceEventID).Scan(&existingID, &existingRef.Type, &existingRef.ID); err != nil {
			return uuid.Nil, false, fmt.Errorf("resolve replayed notification: %w", err)
		}
		if (input.Type == EventQueueNextSoon || input.Type == EventQueueYourTurn) && existingRef != input.SourceRef {
			return uuid.Nil, false, errors.New("replayed queue notification source reference mismatch")
		}
		if input.SuppressPush {
			if _, err := tx.Exec(ctx, suppressNotificationQuery, existingID, string(DeliveryExpired)); err != nil {
				return uuid.Nil, false, fmt.Errorf("suppress replayed notification: %w", err)
			}
		}
		return existingID, false, nil
	}
	if err != nil {
		return uuid.Nil, false, fmt.Errorf("insert notification projection: %w", err)
	}
	if tracked, ok := tx.(interface{ record(uuid.UUID, uuid.UUID) }); ok {
		tracked.record(input.RecipientID, id)
	}
	return id, true, nil
}

func knownEventType(eventType EventType) bool {
	for _, preference := range EventPreferences() {
		if preference.Type == eventType {
			return true
		}
	}
	return false
}

func knownSourceRefType(sourceRefType SourceRefType) bool {
	switch sourceRefType {
	case SourceSession, SourceMessage, SourceRecitation, SourceCircle, SourceInvitation, SourceQueue, SourceExcuseRequest, SourceOwnershipTransfer, SourceReport, SourceAccountAction:
		return true
	default:
		return false
	}
}
