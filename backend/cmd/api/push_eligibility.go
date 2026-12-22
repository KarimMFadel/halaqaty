package main

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

type eligibilityCheck func(context.Context, notifications.DispatchIntent) (bool, error)

type queueEligibility interface {
	ResolvePromptOccurrence(ctx context.Context, id string) (queue.PromptOccurrence, error)
	PromptOccurrenceEligible(ctx context.Context, id, recipientID, sessionID, promptType string) (bool, error)
	GradeNotificationEligible(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
}

type chatEligibility interface {
	NotificationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
}

type circleEligibility interface {
	InvitationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
	StudentJoinedCircleEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
	OwnershipTransferEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
	JoinRequestEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
}

type excuseEligibility interface {
	NotificationEligible(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
}

type lifecycleEligibility interface {
	LifecycleNotificationEligibilityRecheck(ctx context.Context, intent notifications.DispatchIntent) (bool, error)
}

// newPushEligibilityRecheck routes each rechecked push type to the feature that
// owns its source. sessions is nil when live sessions are not configured. An
// unrouted type is an error, so a missing route is logged instead of silently
// suppressing every push of that type.
func newPushEligibilityRecheck(prompts queueEligibility, chats chatEligibility, circles circleEligibility, excuses excuseEligibility, sessions lifecycleEligibility, reminder eligibilityCheck) eligibilityCheck {
	return func(ctx context.Context, intent notifications.DispatchIntent) (bool, error) {
		switch intent.Type {
		case notifications.EventQueueNextSoon:
			return promptEligible(ctx, prompts, intent, "queue.next_soon")
		case notifications.EventQueueYourTurn:
			return promptEligible(ctx, prompts, intent, "queue.your_turn")
		case notifications.EventGradePosted:
			return prompts.GradeNotificationEligible(ctx, intent)
		case notifications.EventGroupMessage, notifications.EventPrivateMessage:
			return chats.NotificationEligibilityRecheck(ctx, intent)
		case notifications.EventCircleInvitation:
			return circles.InvitationEligibilityRecheck(ctx, intent)
		case notifications.EventOwnershipTransferRequested:
			return circles.OwnershipTransferEligibilityRecheck(ctx, intent)
		case notifications.EventCircleJoinRequested:
			return circles.JoinRequestEligibilityRecheck(ctx, intent)
		case notifications.EventStudentJoinedCircle:
			return circles.StudentJoinedCircleEligibilityRecheck(ctx, intent)
		case notifications.EventExcuseRequested, notifications.EventExcuseDecided:
			return excuses.NotificationEligible(ctx, intent)
		case notifications.EventSessionStarted, notifications.EventSessionEnded:
			if sessions == nil {
				return false, errors.New("session eligibility repository unavailable")
			}
			return sessions.LifecycleNotificationEligibilityRecheck(ctx, intent)
		case notifications.EventSessionReminder:
			return reminder(ctx, intent)
		default:
			return false, fmt.Errorf("no push eligibility route for %s", intent.Type)
		}
	}
}

func promptEligible(ctx context.Context, prompts queueEligibility, intent notifications.DispatchIntent, kind string) (bool, error) {
	if intent.SourceRef.Type != notifications.SourceSession {
		return false, nil
	}
	fact, err := prompts.ResolvePromptOccurrence(ctx, intent.SourceEventID)
	if errors.Is(err, queue.ErrUnverifiablePrompt) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	if intent.PushExpiresAt.After(fact.SourceEventAt.Add(24 * time.Hour)) {
		return false, nil
	}
	return prompts.PromptOccurrenceEligible(ctx, intent.SourceEventID, intent.UserID.String(), intent.SourceRef.ID.String(), kind)
}
