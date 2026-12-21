package rbac

import (
	"context"
	"errors"
	"fmt"
	"sort"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

const (
	transferPending   = "pending"
	transferAccepted  = "accepted"
	transferRefused   = "refused"
	transferCancelled = "cancelled"
	transferExpired   = "expired"
	// transferUnavailable is shown but never stored.
	transferUnavailable = "unavailable"
)

var (
	// ErrTransferNotFound is returned when no such request exists for the caller.
	ErrTransferNotFound = errors.New("ownership transfer not found")
	// ErrTransferConflict is returned when a request can no longer be answered.
	ErrTransferConflict = errors.New("ownership transfer can no longer be answered")
	// ErrTransferPending is returned when the circle already has a valid request.
	ErrTransferPending = errors.New("ownership transfer is already pending")
	// ErrTransferRecipientIneligible is returned when the recipient may not own the circle.
	ErrTransferRecipientIneligible = errors.New("ownership transfer recipient is not eligible")
)

type ownershipTransferStore interface {
	Store
	activeUserShareLocker
	circleTeacherStore
	PendingOwnershipTransfer(ctx context.Context, circleID string) (OwnershipTransfer, error)
	FindOwnershipTransfer(ctx context.Context, transferID string) (OwnershipTransfer, error)
	LockOwnershipTransfer(ctx context.Context, transferID string) (OwnershipTransfer, error)
	InsertOwnershipTransfer(ctx context.Context, circleID, fromID, toID string) (OwnershipTransfer, error)
	ResolveOwnershipTransfer(ctx context.Context, transferID, state string) error
	ListReceivedOwnershipTransfers(ctx context.Context, userID string) ([]OwnershipTransfer, error)
}

type ownershipTransferNotificationProjector interface {
	ProjectOwnershipTransferRequested(context.Context, OwnershipTransfer) error
	ProjectOwnershipTransferDecided(context.Context, OwnershipTransfer) error
}

func transferStoreOf(store Store) (ownershipTransferStore, error) {
	transfers, ok := store.(ownershipTransferStore)
	if !ok {
		return nil, errors.New("ownership transfer store is not configured")
	}
	return transfers, nil
}

func (s *Service) withinTransferTransaction(ctx context.Context, fn func(ownershipTransferStore) error) error {
	return s.store.WithinTransaction(ctx, func(tx Store) error {
		transfers, err := transferStoreOf(tx)
		if err != nil {
			return err
		}
		return fn(transfers)
	})
}

// lockPeople locks accounts in ID order, before any circle, as every membership
// change does. It returns the accounts that are open.
func lockPeople(ctx context.Context, tx ownershipTransferStore, userIDs ...string) (map[string]bool, error) {
	sort.Strings(userIDs)
	open := make(map[string]bool, len(userIDs))
	for _, id := range userIDs {
		if open[id] {
			continue
		}
		err := tx.LockInviter(ctx, id)
		if errors.Is(err, ErrMemberNotFound) {
			continue
		}
		if err != nil {
			return nil, err
		}
		open[id] = true
	}
	return open, nil
}

// CreateOwnershipTransfer asks a current teacher or supervisor to take over a
// circle. Only its owner may ask, and only one valid request may wait.
func (s *Service) CreateOwnershipTransfer(ctx context.Context, actorID, circleID, recipientID string) (OwnershipTransfer, error) {
	if !isUUID(circleID) {
		return OwnershipTransfer{}, ErrCircleNotFound
	}
	recipient, err := uuid.Parse(recipientID)
	if err != nil {
		return OwnershipTransfer{}, &ValidationError{Fields: map[string]string{httpconst.FieldRecipientUserID: httpconst.ErrorMessageTransferRecipientInvalid}}
	}
	recipientID = recipient.String()
	var transfer OwnershipTransfer
	err = s.withinTransferTransaction(ctx, func(tx ownershipTransferStore) error {
		open, err := lockPeople(ctx, tx, actorID, recipientID)
		if err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if !open[actorID] || circle.TeacherID != actorID {
			return ErrForbidden
		}
		if circle.IsArchived {
			return ErrCircleArchived
		}
		if err := requireEligibleOwner(ctx, tx, circleID, actorID, recipientID); err != nil {
			return err
		}
		if err := endReplacedTransfer(ctx, tx, circleID); err != nil {
			return err
		}
		if transfer, err = tx.InsertOwnershipTransfer(ctx, circleID, actorID, recipientID); err != nil {
			return err
		}
		if projector, ok := tx.(ownershipTransferNotificationProjector); ok {
			return projector.ProjectOwnershipTransferRequested(ctx, transfer)
		}
		return nil
	})
	if err != nil {
		return OwnershipTransfer{}, fmt.Errorf("create ownership transfer: %w", err)
	}
	return transfer, nil
}

// requireEligibleOwner checks the recipient. RoleInCircle leaves out closed
// accounts.
func requireEligibleOwner(ctx context.Context, tx Store, circleID, ownerID, recipientID string) error {
	role, err := tx.RoleInCircle(ctx, circleID, recipientID)
	if err != nil {
		return fmt.Errorf("read transfer recipient role: %w", err)
	}
	if recipientID == ownerID || (role != RoleTeacher && role != RoleSupervisor) {
		return ErrTransferRecipientIneligible
	}
	return nil
}

// endReplacedTransfer closes a stored request that is no longer valid, because
// no job does, and refuses to replace a valid one.
func endReplacedTransfer(ctx context.Context, tx ownershipTransferStore, circleID string) error {
	previous, err := tx.PendingOwnershipTransfer(ctx, circleID)
	if errors.Is(err, ErrTransferNotFound) {
		return nil
	}
	if err != nil {
		return err
	}
	switch previous.State {
	case transferPending:
		return ErrTransferPending
	case transferExpired:
		return tx.ResolveOwnershipTransfer(ctx, previous.ID, transferExpired)
	default:
		return tx.ResolveOwnershipTransfer(ctx, previous.ID, transferCancelled)
	}
}

// CancelOwnershipTransfer withdraws the owner's unexpired request, even one that
// could not be accepted now.
func (s *Service) CancelOwnershipTransfer(ctx context.Context, actorID, circleID string) error {
	if !isUUID(circleID) {
		return ErrCircleNotFound
	}
	err := s.withinTransferTransaction(ctx, func(tx ownershipTransferStore) error {
		people := []string{actorID}
		pending, err := tx.PendingOwnershipTransfer(ctx, circleID)
		if err != nil && !errors.Is(err, ErrTransferNotFound) {
			return err
		}
		found := err == nil
		if found {
			people = append(people, pending.ToUserID)
		}
		open, err := lockPeople(ctx, tx, people...)
		if err != nil {
			return err
		}
		circle, err := tx.FindCircleByIDForUpdate(ctx, circleID)
		if err != nil {
			return err
		}
		if !open[actorID] || circle.TeacherID != actorID {
			return ErrForbidden
		}
		if !found {
			return ErrTransferNotFound
		}
		if pending, err = tx.LockOwnershipTransfer(ctx, pending.ID); err != nil {
			return err
		}
		if pending.State != transferPending && pending.State != transferUnavailable {
			return ErrTransferNotFound
		}
		return tx.ResolveOwnershipTransfer(ctx, pending.ID, transferCancelled)
	})
	if err != nil {
		return fmt.Errorf("cancel ownership transfer: %w", err)
	}
	return nil
}

// ListMyOwnershipTransfers returns the valid requests waiting for the caller.
func (s *Service) ListMyOwnershipTransfers(ctx context.Context, userID string) ([]OwnershipTransfer, error) {
	store, err := transferStoreOf(s.store)
	if err != nil {
		return nil, err
	}
	transfers, err := store.ListReceivedOwnershipTransfers(ctx, userID)
	if err != nil {
		return nil, fmt.Errorf("list my ownership transfers: %w", err)
	}
	if transfers == nil {
		transfers = []OwnershipTransfer{}
	}
	return transfers, nil
}

// AcceptOwnershipTransfer makes the named recipient the owner at once, and a
// teacher if they were a supervisor. The former owner stays a teacher.
func (s *Service) AcceptOwnershipTransfer(ctx context.Context, userID, transferID string) (OwnershipTransfer, error) {
	transfer, err := s.answerOwnershipTransfer(ctx, userID, transferID, transferAccepted, func(tx ownershipTransferStore, transfer OwnershipTransfer) error {
		if err := tx.UpdateMemberRole(ctx, transfer.CircleID, userID, RoleTeacher); err != nil {
			return err
		}
		return tx.SetPrimaryTeacher(ctx, transfer.CircleID, userID)
	})
	if err != nil {
		return OwnershipTransfer{}, fmt.Errorf("accept ownership transfer: %w", err)
	}
	s.audit.Log(ctx, logging.CircleOwnershipChangeEvent(userID, userID, transfer.FromUserID, transfer.CircleID))
	return transfer, nil
}

// RefuseOwnershipTransfer declines a request and changes nothing in the circle.
func (s *Service) RefuseOwnershipTransfer(ctx context.Context, userID, transferID string) error {
	unchanged := func(ownershipTransferStore, OwnershipTransfer) error { return nil }
	if _, err := s.answerOwnershipTransfer(ctx, userID, transferID, transferRefused, unchanged); err != nil {
		return fmt.Errorf("refuse ownership transfer: %w", err)
	}
	return nil
}

// answerOwnershipTransfer rechecks every validity rule under locks, applies the
// answer, and tells the sender. Anyone but the recipient gets ErrTransferNotFound.
func (s *Service) answerOwnershipTransfer(ctx context.Context, userID, transferID, answer string, apply func(ownershipTransferStore, OwnershipTransfer) error) (OwnershipTransfer, error) {
	if !isUUID(transferID) {
		return OwnershipTransfer{}, ErrTransferNotFound
	}
	var transfer OwnershipTransfer
	err := s.withinTransferTransaction(ctx, func(tx ownershipTransferStore) error {
		var err error
		if transfer, err = tx.FindOwnershipTransfer(ctx, transferID); err != nil {
			return err
		}
		if transfer.ToUserID != userID {
			return ErrTransferNotFound
		}
		if _, err := lockPeople(ctx, tx, userID, transfer.FromUserID); err != nil {
			return err
		}
		if _, err := tx.FindCircleByIDForUpdate(ctx, transfer.CircleID); err != nil {
			return err
		}
		if transfer, err = tx.LockOwnershipTransfer(ctx, transferID); err != nil {
			return err
		}
		if transfer.State != transferPending {
			return ErrTransferConflict
		}
		// Store the answer first: a change of owner cancels a waiting request.
		if err := tx.ResolveOwnershipTransfer(ctx, transferID, answer); err != nil {
			return err
		}
		if err := apply(tx, transfer); err != nil {
			return err
		}
		transfer.State = answer
		if projector, ok := tx.(ownershipTransferNotificationProjector); ok {
			return projector.ProjectOwnershipTransferDecided(ctx, transfer)
		}
		return nil
	})
	return transfer, err
}
