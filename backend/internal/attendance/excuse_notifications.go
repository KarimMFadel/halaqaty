package attendance

import (
	"context"
	"fmt"
	"strconv"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

const excuseNotificationTTL = 24 * time.Hour

// notifyReviewers tells the circle's current staff about a new explanation. The
// version keeps each explanation after a rejection a separate event.
func notifyReviewers(ctx context.Context, tx pgx.Tx, reviewers []string, requestID string, version int64) error {
	event := "excuse:" + requestID + ":submitted:" + strconv.FormatInt(version, 10)
	for _, reviewer := range reviewers {
		if err := createExcuseNotice(ctx, tx, reviewer, requestID, notifications.CreateInput{
			Type: notifications.EventExcuseRequested, SourceEventID: event,
			Title: "New excuse request", Body: "A student sent an excuse request. Open the app to review it.",
		}); err != nil {
			return err
		}
	}
	return nil
}

func notifyStudent(ctx context.Context, tx pgx.Tx, studentID, requestID, decisionID string) error {
	return createExcuseNotice(ctx, tx, studentID, requestID, notifications.CreateInput{
		Type: notifications.EventExcuseDecided, SourceEventID: "excuse:" + requestID + ":decision:" + decisionID,
		Title: "Excuse request reviewed", Body: "Your excuse request was reviewed. Open the app to see the decision.",
	})
}

// createExcuseNotice completes a notice whose text must stay neutral: it shows
// on lock screens, so it holds no name, reason, decision, or circle.
func createExcuseNotice(ctx context.Context, tx pgx.Tx, recipientID, requestID string, notice notifications.CreateInput) error {
	recipient, err := uuid.Parse(recipientID)
	if err != nil {
		return fmt.Errorf("parse excuse notice recipient: %w", err)
	}
	source, err := uuid.Parse(requestID)
	if err != nil {
		return fmt.Errorf("parse excuse notice source: %w", err)
	}
	notice.RecipientID = recipient
	notice.SourceRef = notifications.SourceRef{Type: notifications.SourceExcuseRequest, ID: source}
	notice.PushExpiresAt = time.Now().Add(excuseNotificationTTL)
	if _, _, err := notifications.CreateInTx(ctx, tx, notice); err != nil {
		return fmt.Errorf("create excuse notice: %w", err)
	}
	return nil
}

// NotificationEligible rechecks an excuse push before delivery. An archived
// circle or a closed student account stops both types. Reviewers must still be
// current staff; a student still learns the decision after leaving the circle.
func (r *ExcuseRepository) NotificationEligible(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceExcuseRequest {
		return false, nil
	}
	var eligible bool
	if err := r.pool.QueryRow(ctx, excuseNotificationEligibleQuery, intent.SourceRef.ID, intent.UserID, string(intent.Type)).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check excuse notification eligibility: %w", err)
	}
	return eligible, nil
}
