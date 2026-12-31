package rbac

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

// FindPendingJoinRequest returns the requester's waiting request to the circle.
func (r *Repository) FindPendingJoinRequest(ctx context.Context, circleID, requesterID string) (JoinRequest, bool, error) {
	request, err := scanJoinRequest(r.q.QueryRow(ctx, findPendingJoinRequestQuery, circleID, requesterID))
	if errors.Is(err, pgx.ErrNoRows) {
		return JoinRequest{}, false, nil
	}
	if err != nil {
		return JoinRequest{}, false, fmt.Errorf("find pending join request: %w", err)
	}
	return request, true, nil
}

// DeclinedRecently reports a decline in the last 24 hours.
func (r *Repository) DeclinedRecently(ctx context.Context, circleID, requesterID string) (bool, error) {
	var recent bool
	if err := r.q.QueryRow(ctx, declinedRecentlyQuery, circleID, requesterID).Scan(&recent); err != nil {
		return false, fmt.Errorf("check recent join decline: %w", err)
	}
	return recent, nil
}

// InsertJoinRequest records a waiting request.
func (r *Repository) InsertJoinRequest(ctx context.Context, circleID, requesterID, source string) (JoinRequest, error) {
	var id string
	if err := r.q.QueryRow(ctx, insertJoinRequestQuery, circleID, requesterID, source).Scan(&id); err != nil {
		return JoinRequest{}, fmt.Errorf("insert join request: %w", err)
	}
	return r.FindJoinRequest(ctx, circleID, id)
}

// FindJoinRequest returns one request of the circle.
func (r *Repository) FindJoinRequest(ctx context.Context, circleID, requestID string) (JoinRequest, error) {
	request, err := scanJoinRequest(r.q.QueryRow(ctx, findJoinRequestQuery, circleID, requestID))
	if errors.Is(err, pgx.ErrNoRows) {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	if err != nil {
		return JoinRequest{}, fmt.Errorf("find join request: %w", err)
	}
	return request, nil
}

// LockJoinRequest locks one request of the circle and returns it.
func (r *Repository) LockJoinRequest(ctx context.Context, circleID, requestID string) (JoinRequest, error) {
	var locked int
	err := r.q.QueryRow(ctx, lockJoinRequestQuery, circleID, requestID).Scan(&locked)
	if errors.Is(err, pgx.ErrNoRows) {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	if err != nil {
		return JoinRequest{}, fmt.Errorf("lock join request: %w", err)
	}
	return r.FindJoinRequest(ctx, circleID, requestID)
}

// LockMyPendingJoinRequest locks the requester's waiting request to the circle.
func (r *Repository) LockMyPendingJoinRequest(ctx context.Context, circleID, requesterID string) (JoinRequest, error) {
	var id string
	err := r.q.QueryRow(ctx, lockMyPendingJoinRequestQuery, circleID, requesterID).Scan(&id)
	if errors.Is(err, pgx.ErrNoRows) {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	if err != nil {
		return JoinRequest{}, fmt.Errorf("lock my join request: %w", err)
	}
	return r.FindJoinRequest(ctx, circleID, id)
}

// ResolveJoinRequest ends a waiting request. resolvedBy is empty when the
// requester or the system ended it.
func (r *Repository) ResolveJoinRequest(ctx context.Context, requestID, state, resolvedBy string) (JoinRequest, error) {
	var circleID string
	err := r.q.QueryRow(ctx, resolveJoinRequestQuery, requestID, state, resolvedBy).Scan(&circleID)
	if errors.Is(err, pgx.ErrNoRows) {
		return JoinRequest{}, ErrJoinRequestConflict
	}
	if err != nil {
		return JoinRequest{}, fmt.Errorf("resolve join request: %w", err)
	}
	return r.FindJoinRequest(ctx, circleID, requestID)
}

// ListPendingCircleJoinRequests returns a circle's waiting requests, oldest first.
func (r *Repository) ListPendingCircleJoinRequests(ctx context.Context, circleID string) ([]JoinRequest, error) {
	return r.listJoinRequests(ctx, listPendingCircleJoinRequestsQuery, circleID)
}

// ListMyPendingJoinRequests returns the requester's waiting requests in active circles.
func (r *Repository) ListMyPendingJoinRequests(ctx context.Context, requesterID string) ([]JoinRequest, error) {
	return r.listJoinRequests(ctx, listMyPendingJoinRequestsQuery, requesterID)
}

func (r *Repository) listJoinRequests(ctx context.Context, query, id string) ([]JoinRequest, error) {
	rows, err := r.q.Query(ctx, query, id)
	if err != nil {
		return nil, fmt.Errorf("list join requests: %w", err)
	}
	defer rows.Close()
	requests := make([]JoinRequest, 0)
	for rows.Next() {
		request, err := scanJoinRequest(rows)
		if err != nil {
			return nil, fmt.Errorf("scan join request: %w", err)
		}
		requests = append(requests, request)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("iterate join requests: %w", err)
	}
	return requests, nil
}

func scanJoinRequest(row pgx.Row) (JoinRequest, error) {
	var request JoinRequest
	err := row.Scan(&request.ID, &request.CircleID, &request.CircleName, &request.RequesterUserID,
		&request.RequesterDisplayName, &request.Source, &request.State, &request.CreatedAt, &request.ResolvedAt)
	return request, err
}

// joinRequestedEventPrefix starts the source event ID of a request notice; the
// request ID follows. The notice points at the circle, so the app can open its
// request list.
const joinRequestedEventPrefix = "circle_join_requested:"

// ProjectJoinRequested tells each active teacher and supervisor about a new
// request, in the request's transaction (ADR-039: a push for each request).
func (r *Repository) ProjectJoinRequested(ctx context.Context, request JoinRequest) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return errors.New("project join request notification: requires a source transaction")
	}
	requestID, err := uuid.Parse(request.ID)
	if err != nil {
		return fmt.Errorf("project join request notification: parse request id: %w", err)
	}
	circleID, err := uuid.Parse(request.CircleID)
	if err != nil {
		return fmt.Errorf("project join request notification: parse circle id: %w", err)
	}
	rows, err := tx.Query(ctx, joinRequestNotificationRecipientsQuery, request.CircleID)
	if err != nil {
		return fmt.Errorf("project join request notification: list staff: %w", err)
	}
	recipients, err := scanCircleNotificationRecipients(rows)
	if err != nil {
		return fmt.Errorf("project join request notification: %w", err)
	}
	now := time.Now().UTC()
	for _, recipientID := range recipients {
		input := notifications.CreateInput{
			RecipientID:   recipientID,
			Type:          notifications.EventCircleJoinRequested,
			SourceEventID: joinRequestedEventPrefix + requestID.String(),
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: circleID},
			Title:         "New join request",
			Body:          "Someone asked to join your circle. Open the app to answer.",
			CreatedAt:     &now,
			PushExpiresAt: now.Add(circleLifecycleNotificationTTL),
		}
		if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
			return fmt.Errorf("project join request notification for %s: %w", recipientID, err)
		}
	}
	return nil
}

// ProjectJoinResolved tells the requester that staff answered. The text is the
// same for both answers, so the lock screen does not show it.
func (r *Repository) ProjectJoinResolved(ctx context.Context, request JoinRequest) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return errors.New("project join answer notification: requires a source transaction")
	}
	requestID, err := uuid.Parse(request.ID)
	if err != nil {
		return fmt.Errorf("project join answer notification: parse request id: %w", err)
	}
	recipientID, err := uuid.Parse(request.RequesterUserID)
	if err != nil {
		return fmt.Errorf("project join answer notification: parse requester id: %w", err)
	}
	circleID, err := uuid.Parse(request.CircleID)
	if err != nil {
		return fmt.Errorf("project join answer notification: parse circle id: %w", err)
	}
	now := time.Now().UTC()
	input := notifications.CreateInput{
		RecipientID:   recipientID,
		Type:          notifications.EventCircleJoinResolved,
		SourceEventID: string(notifications.EventCircleJoinResolved) + ":" + requestID.String(),
		SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: circleID},
		Title:         "Answer to your join request",
		Body:          "Open the app for details.",
		CreatedAt:     &now,
		PushExpiresAt: now.Add(circleLifecycleNotificationTTL),
	}
	if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
		return fmt.Errorf("project join answer notification: %w", err)
	}
	return nil
}

// JoinRequestEligibilityRecheck sends a request notice only while the request
// waits and its recipient may still answer it.
func (r *Repository) JoinRequestEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceCircle || intent.SourceRef.ID == uuid.Nil {
		return false, nil
	}
	requestID, err := uuid.Parse(strings.TrimPrefix(intent.SourceEventID, joinRequestedEventPrefix))
	if err != nil || !strings.HasPrefix(intent.SourceEventID, joinRequestedEventPrefix) {
		return false, nil
	}
	var eligible bool
	if err := r.q.QueryRow(ctx, joinRequestNotificationEligibleQuery, requestID, intent.SourceRef.ID, intent.UserID).Scan(&eligible); err != nil {
		return false, fmt.Errorf("check join request notification eligibility: %w", err)
	}
	return eligible, nil
}

// CountStaffJoinRequests counts the requests that wait for the caller as a
// teacher or supervisor, by circle ID. Circles without any are left out.
func (r *Repository) CountStaffJoinRequests(ctx context.Context, staffID string) (map[string]int, error) {
	rows, err := r.q.Query(ctx, countStaffJoinRequestsQuery, staffID)
	if err != nil {
		return nil, fmt.Errorf("count staff join requests: %w", err)
	}
	counts := map[string]int{}
	var circleID string
	var count int
	if _, err := pgx.ForEachRow(rows, []any{&circleID, &count}, func() error {
		counts[circleID] = count
		return nil
	}); err != nil {
		return nil, fmt.Errorf("read staff join requests: %w", err)
	}
	return counts, nil
}
