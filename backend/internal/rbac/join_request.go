package rbac

import (
	"context"
	"errors"
	"fmt"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

var (
	// ErrJoinRequestNotFound is returned when a join request does not exist in
	// the circle, or is not the caller's to see.
	ErrJoinRequestNotFound = errors.New("join request not found")
	// ErrJoinRequestConflict is returned when a join request was already
	// answered, cancelled or can no longer be accepted.
	ErrJoinRequestConflict = errors.New("join request is no longer pending")
	// ErrJoinRequestTooSoon is returned when someone asks again within 24 hours
	// of a decline (Karim, 2026-12-22).
	ErrJoinRequestTooSoon = errors.New("asked again too soon after a decline")
)

// joinRequestStore is the persistence of join requests (ADR-039).
type joinRequestStore interface {
	FindPendingJoinRequest(ctx context.Context, circleID, requesterID string) (JoinRequest, bool, error)
	DeclinedRecently(ctx context.Context, circleID, requesterID string) (bool, error)
	InsertJoinRequest(ctx context.Context, circleID, requesterID, source string) (JoinRequest, error)
	FindJoinRequest(ctx context.Context, circleID, requestID string) (JoinRequest, error)
	LockJoinRequest(ctx context.Context, circleID, requestID string) (JoinRequest, error)
	LockMyPendingJoinRequest(ctx context.Context, circleID, requesterID string) (JoinRequest, error)
	ResolveJoinRequest(ctx context.Context, requestID, state, resolvedBy string) (JoinRequest, error)
	ListPendingCircleJoinRequests(ctx context.Context, circleID string) ([]JoinRequest, error)
	ListMyPendingJoinRequests(ctx context.Context, requesterID string) ([]JoinRequest, error)
}

type joinRequestNotificationProjector interface {
	ProjectJoinRequested(ctx context.Context, request JoinRequest) error
	ProjectJoinResolved(ctx context.Context, request JoinRequest) error
}

func joinRequests(store Store) (joinRequestStore, error) {
	requests, ok := store.(joinRequestStore)
	if !ok {
		return nil, errors.New("join request store is not configured")
	}
	return requests, nil
}

// askToJoin records a request for a circle that needs approval, or returns the
// one already waiting. The caller holds the requester's user lock and the
// circle lock and has checked that the request could be accepted now.
func askToJoin(ctx context.Context, tx Store, circle Circle, userID, source string) (JoinRequest, error) {
	requests, err := joinRequests(tx)
	if err != nil {
		return JoinRequest{}, err
	}
	existing, found, err := requests.FindPendingJoinRequest(ctx, circle.ID, userID)
	if err != nil || found {
		return existing, err
	}
	tooSoon, err := requests.DeclinedRecently(ctx, circle.ID, userID)
	if err != nil {
		return JoinRequest{}, err
	}
	if tooSoon {
		return JoinRequest{}, ErrJoinRequestTooSoon
	}
	request, err := requests.InsertJoinRequest(ctx, circle.ID, userID, source)
	if err != nil {
		return JoinRequest{}, err
	}
	request.CircleName = circle.Name
	if projector, ok := tx.(joinRequestNotificationProjector); ok {
		if err := projector.ProjectJoinRequested(ctx, request); err != nil {
			return JoinRequest{}, fmt.Errorf("project join request notification: %w", err)
		}
	}
	return request, nil
}

// ListJoinRequests returns the circle's waiting requests to its active teachers
// and supervisors.
func (s *Service) ListJoinRequests(ctx context.Context, actorID, circleID string) (JoinRequestListResponse, error) {
	if !isUUID(circleID) {
		return JoinRequestListResponse{}, ErrCircleNotFound
	}
	if err := s.requireCircleStaff(ctx, circleID, actorID); err != nil {
		return JoinRequestListResponse{}, err
	}
	requests, err := joinRequests(s.store)
	if err != nil {
		return JoinRequestListResponse{}, err
	}
	list, err := requests.ListPendingCircleJoinRequests(ctx, circleID)
	if err != nil {
		return JoinRequestListResponse{}, fmt.Errorf("list join requests: %w", err)
	}
	return JoinRequestListResponse{Data: list}, nil
}

// ListMyJoinRequests returns the caller's waiting requests in active circles.
func (s *Service) ListMyJoinRequests(ctx context.Context, userID string) (JoinRequestListResponse, error) {
	requests, err := joinRequests(s.store)
	if err != nil {
		return JoinRequestListResponse{}, err
	}
	list, err := requests.ListMyPendingJoinRequests(ctx, userID)
	if err != nil {
		return JoinRequestListResponse{}, fmt.Errorf("list my join requests: %w", err)
	}
	return JoinRequestListResponse{Data: list}, nil
}

// AcceptJoinRequest adds the requester as a student. It runs the join checks
// again in the join's lock order: the requester, then the circle, then its
// members. When a check fails the request stays pending (ADR-039).
func (s *Service) AcceptJoinRequest(ctx context.Context, actorID, circleID, requestID string) (JoinRequest, error) {
	if !isUUID(circleID) || !isUUID(requestID) {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	// Authorize before locking the requester, so a refused caller learns
	// nothing about the request and cannot hold anyone's lock.
	if err := s.requireCircleStaff(ctx, circleID, actorID); err != nil {
		return JoinRequest{}, err
	}
	requests, err := joinRequests(s.store)
	if err != nil {
		return JoinRequest{}, err
	}
	initial, err := requests.FindJoinRequest(ctx, circleID, requestID)
	if err != nil {
		return JoinRequest{}, err
	}
	var accepted JoinRequest
	err = s.store.WithinTransaction(ctx, func(tx Store) error {
		if err := tx.LockUser(ctx, initial.RequesterUserID); err != nil {
			if errors.Is(err, ErrMemberNotFound) {
				return ErrJoinRequestConflict
			}
			return err
		}
		if err := requireCompleteProfile(ctx, tx, initial.RequesterUserID); err != nil {
			return err
		}
		circle, members, err := lockCircleAsStaff(ctx, tx, circleID, actorID)
		if err != nil {
			return err
		}
		txRequests, err := joinRequests(tx)
		if err != nil {
			return err
		}
		request, err := txRequests.LockJoinRequest(ctx, circleID, requestID)
		if err != nil {
			return err
		}
		if request.State != JoinRequestPending || request.RequesterUserID != initial.RequesterUserID {
			return ErrJoinRequestConflict
		}
		// Joining another way ends the request; one left pending is stale.
		if _, isMember := memberRole(members, request.RequesterUserID); isMember {
			return ErrJoinRequestConflict
		}
		if countStudents(members) >= circleCapacity(circle) {
			return ErrCircleFull
		}
		count, err := tx.CountActiveMemberships(ctx, request.RequesterUserID)
		if err != nil {
			return fmt.Errorf("count requester memberships: %w", err)
		}
		if count >= maxActiveMemberships {
			return ErrCircleLimit
		}
		// Resolve first: adding the member ends any request still waiting.
		accepted, err = resolveJoinRequest(ctx, tx, txRequests, request, JoinRequestAccepted, actorID)
		if err != nil {
			return err
		}
		return tx.InsertMember(ctx, circleID, request.RequesterUserID, RoleStudent)
	})
	if err != nil {
		return JoinRequest{}, fmt.Errorf("accept join request: %w", err)
	}
	s.audit.Log(ctx, logging.CircleJoinEvent(accepted.RequesterUserID, circleID))
	return accepted, nil
}

// DeclineJoinRequest ends a waiting request. The person may ask again 24 hours
// later.
func (s *Service) DeclineJoinRequest(ctx context.Context, actorID, circleID, requestID string) (JoinRequest, error) {
	if !isUUID(circleID) || !isUUID(requestID) {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	if err := s.requireCircleStaff(ctx, circleID, actorID); err != nil {
		return JoinRequest{}, err
	}
	var declined JoinRequest
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		if _, _, err := lockCircleAsStaff(ctx, tx, circleID, actorID); err != nil {
			return err
		}
		requests, err := joinRequests(tx)
		if err != nil {
			return err
		}
		request, err := requests.LockJoinRequest(ctx, circleID, requestID)
		if err != nil {
			return err
		}
		if request.State != JoinRequestPending {
			return ErrJoinRequestConflict
		}
		declined, err = resolveJoinRequest(ctx, tx, requests, request, JoinRequestDeclined, actorID)
		return err
	})
	if err != nil {
		return JoinRequest{}, fmt.Errorf("decline join request: %w", err)
	}
	return declined, nil
}

// CancelMyJoinRequest withdraws the caller's waiting request to a circle.
func (s *Service) CancelMyJoinRequest(ctx context.Context, userID, circleID string) error {
	if !isUUID(circleID) {
		return ErrJoinRequestNotFound
	}
	err := s.store.WithinTransaction(ctx, func(tx Store) error {
		requests, err := joinRequests(tx)
		if err != nil {
			return err
		}
		request, err := requests.LockMyPendingJoinRequest(ctx, circleID, userID)
		if err != nil {
			return err
		}
		_, err = requests.ResolveJoinRequest(ctx, request.ID, JoinRequestCancelled, "")
		return err
	})
	if err != nil {
		return fmt.Errorf("cancel join request: %w", err)
	}
	return nil
}

func resolveJoinRequest(ctx context.Context, tx Store, requests joinRequestStore, request JoinRequest, state, actorID string) (JoinRequest, error) {
	resolved, err := requests.ResolveJoinRequest(ctx, request.ID, state, actorID)
	if err != nil {
		return JoinRequest{}, err
	}
	if projector, ok := tx.(joinRequestNotificationProjector); ok {
		if err := projector.ProjectJoinResolved(ctx, resolved); err != nil {
			return JoinRequest{}, fmt.Errorf("project join answer notification: %w", err)
		}
	}
	return resolved, nil
}

// requireCircleStaff refuses anyone who is not an active teacher or supervisor
// of the circle, before any lock is taken.
func (s *Service) requireCircleStaff(ctx context.Context, circleID, actorID string) error {
	if _, err := s.store.FindCircleByID(ctx, circleID); err != nil {
		return err
	}
	role, err := s.store.RoleInCircle(ctx, circleID, actorID)
	if err != nil {
		return fmt.Errorf("read join request actor: %w", err)
	}
	if role != RoleTeacher && role != RoleSupervisor {
		return ErrForbidden
	}
	return nil
}

// lockCircleAsStaff locks an active circle and its members and checks again
// that the actor is an active teacher or supervisor there.
func lockCircleAsStaff(ctx context.Context, tx Store, circleID, actorID string) (Circle, []Member, error) {
	circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
	if err != nil {
		return Circle{}, nil, err
	}
	if circle.IsArchived {
		return Circle{}, nil, ErrCircleArchived
	}
	members, err := tx.LockMembers(ctx, circleID)
	if err != nil {
		return Circle{}, nil, err
	}
	if err := requireActiveMember(ctx, tx, circleID, actorID); err != nil {
		return Circle{}, nil, err
	}
	role, ok := memberRole(members, actorID)
	if !ok || (role != RoleTeacher && role != RoleSupervisor) {
		return Circle{}, nil, ErrForbidden
	}
	return circle, members, nil
}
