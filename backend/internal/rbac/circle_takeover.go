package rbac

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

// ErrTakeoverUnavailable is returned when the circle is open, or its owner's
// account is not erased, so nobody may take it over: someone already did, or
// the owner can still return.
var ErrTakeoverUnavailable = errors.New("circle cannot be taken over")

// circleTakeoverStore is the part of the store a takeover needs.
type circleTakeoverStore interface {
	CircleOwnerErased(ctx context.Context, circleID string) (bool, error)
	ReopenCircle(ctx context.Context, circleID string) error
	ProjectCircleReopened(ctx context.Context, circleID, newOwnerID string) error
}

// TakeOverCircle makes a current teacher or supervisor of an archived circle,
// whose owner's account is erased, its owner and a teacher, and reopens the
// circle (F-001 T149, OQ-071, Karim 2026-12-23). The first to accept wins;
// anyone after gets ErrTakeoverUnavailable. Every other current member is told.
func (s *Service) TakeOverCircle(ctx context.Context, userID, circleID string) (CircleResponse, error) {
	if !isUUID(circleID) {
		return CircleResponse{}, ErrCircleNotFound
	}
	var circle Circle
	err := s.withinTransferTransaction(ctx, func(tx ownershipTransferStore) error {
		takeovers, ok := tx.(circleTakeoverStore)
		if !ok {
			return errors.New("circle takeover store is not configured")
		}
		// People, then the archive lock, then the circle: the order ownership
		// requests and archiving use. The update lock is the one joins take, so
		// two takeovers at once cannot both pass the circle limit.
		if err := tx.LockUser(ctx, userID); err != nil {
			if errors.Is(err, ErrMemberNotFound) {
				return ErrForbidden
			}
			return fmt.Errorf("lock user: %w", err)
		}
		open, err := lockPeople(ctx, tx, userID)
		if err != nil {
			return err
		}
		if !open[userID] {
			return ErrForbidden
		}
		if err := tx.LockArchive(ctx, circleID); err != nil {
			return err
		}
		if circle, err = tx.FindCircleByIDForUpdate(ctx, circleID); err != nil {
			return err
		}
		members, err := tx.LockMembers(ctx, circleID)
		if err != nil {
			return err
		}
		role, isMember := memberRole(members, userID)
		if !isMember || (role != RoleTeacher && role != RoleSupervisor) {
			return ErrForbidden
		}
		available, err := takeoverAvailable(ctx, takeovers, circle)
		if err != nil {
			return err
		}
		if !available {
			return ErrTakeoverUnavailable
		}
		count, err := tx.CountActiveMemberships(ctx, userID)
		if err != nil {
			return fmt.Errorf("count active memberships: %w", err)
		}
		if count >= maxActiveMemberships {
			return ErrCircleLimit
		}
		if role != RoleTeacher {
			if err := tx.UpdateMemberRole(ctx, circleID, userID, RoleTeacher); err != nil {
				return err
			}
		}
		if err := tx.SetPrimaryTeacher(ctx, circleID, userID); err != nil {
			return err
		}
		if err := takeovers.ReopenCircle(ctx, circleID); err != nil {
			return err
		}
		return takeovers.ProjectCircleReopened(ctx, circleID, userID)
	})
	if err != nil {
		return CircleResponse{}, fmt.Errorf("take over circle: %w", err)
	}
	s.audit.Log(ctx, logging.CircleTakeoverEvent(userID, circle.TeacherID, circleID))
	circle.TeacherID, circle.IsArchived = userID, false
	return circleResponse(circle), nil
}

// takeoverAvailable is true while the circle is archived and its owner erased.
func takeoverAvailable(ctx context.Context, takeovers circleTakeoverStore, circle Circle) (bool, error) {
	if !circle.IsArchived {
		return false, nil
	}
	erased, err := takeovers.CircleOwnerErased(ctx, circle.ID)
	if err != nil {
		return false, err
	}
	return erased, nil
}

// canTakeOver tells the app whether to offer the takeover to this member.
func (s *Service) canTakeOver(ctx context.Context, circle Circle, userID string) (bool, error) {
	takeovers, ok := s.store.(circleTakeoverStore)
	if !ok || !circle.IsArchived || circle.TeacherID == userID {
		return false, nil
	}
	role, err := s.store.RoleInCircle(ctx, circle.ID, userID)
	if err != nil {
		return false, fmt.Errorf("read takeover role: %w", err)
	}
	if role != RoleTeacher && role != RoleSupervisor {
		return false, nil
	}
	return takeoverAvailable(ctx, takeovers, circle)
}

// CircleOwnerErased tells whether the circle's owner account is erased.
func (r *Repository) CircleOwnerErased(ctx context.Context, circleID string) (bool, error) {
	var erased bool
	if err := r.q.QueryRow(ctx, circleOwnerErasedQuery, circleID).Scan(&erased); err != nil {
		if errors.Is(err, pgx.ErrNoRows) {
			return false, ErrCircleNotFound
		}
		return false, fmt.Errorf("read circle owner state: %w", err)
	}
	return erased, nil
}

// ReopenCircle clears the archive flag.
func (r *Repository) ReopenCircle(ctx context.Context, circleID string) error {
	if _, err := r.q.Exec(ctx, reopenCircleQuery, circleID); err != nil {
		return fmt.Errorf("reopen circle: %w", err)
	}
	return nil
}

// ProjectCircleReopened tells every other current member, in the takeover
// transaction, that the circle reopened. Each takeover is its own event.
func (r *Repository) ProjectCircleReopened(ctx context.Context, circleID, newOwnerID string) error {
	if r.notifications == nil {
		return nil
	}
	tx, ok := r.q.(pgx.Tx)
	if !ok {
		return errors.New("project circle reopened notifications: requires a source transaction")
	}
	circleUUID, err := uuid.Parse(circleID)
	if err != nil {
		return fmt.Errorf("project circle reopened notifications: parse circle id: %w", err)
	}
	rows, err := tx.Query(ctx, circleReopenedRecipientsQuery, circleUUID, newOwnerID)
	if err != nil {
		return fmt.Errorf("project circle reopened notifications: list members: %w", err)
	}
	recipients, err := scanCircleNotificationRecipients(rows)
	if err != nil {
		return fmt.Errorf("project circle reopened notifications: %w", err)
	}
	now := time.Now().UTC()
	for _, recipientID := range recipients {
		input := notifications.CreateInput{
			RecipientID:   recipientID,
			Type:          notifications.EventCircleReopened,
			SourceEventID: fmt.Sprintf("%s:%s:%d", notifications.EventCircleReopened, circleID, now.UnixNano()),
			SourceRef:     notifications.SourceRef{Type: notifications.SourceCircle, ID: circleUUID},
			Title:         "Circle reopened",
			Body:          "A circle you are in has a new teacher in charge and is open again.",
			CreatedAt:     &now,
			PushExpiresAt: now.Add(circleLifecycleNotificationTTL),
		}
		if _, _, err := notifications.CreateInTx(ctx, tx, input); err != nil {
			return fmt.Errorf("project circle reopened notification: %w", err)
		}
	}
	return nil
}

// TakeOverCircle handles POST /circles/{circleId}/takeover.
func (h *Handler) TakeOverCircle(w http.ResponseWriter, r *http.Request) {
	userID, ok := h.signedInCaller(w, r)
	if !ok {
		return
	}
	circle, err := h.service.TakeOverCircle(r.Context(), userID, r.PathValue("circleId"))
	if err != nil {
		writeServiceError(w, err)
		return
	}
	phttp.WriteJSON(w, http.StatusOK, circle)
}
