package main

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

// routeRecorder implements every eligibility source and records which one ran.
type routeRecorder struct {
	route      string
	promptFact queue.PromptOccurrence
	promptErr  error
}

func (r *routeRecorder) record(route string) (bool, error) {
	r.route = route
	return true, nil
}

func (r *routeRecorder) ResolvePromptOccurrence(context.Context, string) (queue.PromptOccurrence, error) {
	return r.promptFact, r.promptErr
}

func (r *routeRecorder) PromptOccurrenceEligible(_ context.Context, _, _, _, promptType string) (bool, error) {
	return r.record(promptType)
}

func (r *routeRecorder) GradeNotificationEligible(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("grade")
}

func (r *routeRecorder) NotificationEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("chat")
}

func (r *routeRecorder) InvitationEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("invitation")
}

func (r *routeRecorder) StudentJoinedCircleEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("student joined")
}

func (r *routeRecorder) OwnershipTransferEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("ownership transfer")
}

func (r *routeRecorder) JoinRequestEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("join request")
}

func (r *routeRecorder) NotificationEligible(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("excuse")
}

func (r *routeRecorder) LifecycleNotificationEligibilityRecheck(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("session lifecycle")
}

func (r *routeRecorder) reminder(context.Context, notifications.DispatchIntent) (bool, error) {
	return r.record("reminder")
}

func TestPushEligibilityRecheckRoutesEachType(t *testing.T) {
	now := time.Now()
	for eventType, want := range map[notifications.EventType]string{
		notifications.EventQueueNextSoon:       "queue.next_soon",
		notifications.EventQueueYourTurn:       "queue.your_turn",
		notifications.EventGradePosted:         "grade",
		notifications.EventGroupMessage:        "chat",
		notifications.EventPrivateMessage:      "chat",
		notifications.EventCircleInvitation:    "invitation",
		notifications.EventStudentJoinedCircle: "student joined",
		notifications.EventExcuseRequested:     "excuse",
		notifications.EventExcuseDecided:       "excuse",
		notifications.EventSessionStarted:      "session lifecycle",
		notifications.EventSessionEnded:        "session lifecycle",
		notifications.EventSessionReminder:     "reminder",

		notifications.EventOwnershipTransferRequested: "ownership transfer",
		notifications.EventCircleJoinRequested:        "join request",
	} {
		t.Run(string(eventType), func(t *testing.T) {
			sources := &routeRecorder{promptFact: queue.PromptOccurrence{SourceEventAt: now}}
			recheck := newPushEligibilityRecheck(sources, sources, sources, sources, sources, sources.reminder)
			eligible, err := recheck(context.Background(), notifications.DispatchIntent{
				Type: eventType, UserID: uuid.New(), PushExpiresAt: now.Add(time.Hour),
				SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()},
			})
			if err != nil || !eligible || sources.route != want {
				t.Fatalf("eligible=%v err=%v route=%q, want %q", eligible, err, sources.route, want)
			}
		})
	}
}

func TestPushEligibilityRecheckRefusesOrReportsUnusableSources(t *testing.T) {
	now := time.Now()
	lookupErr := errors.New("database unavailable")
	for _, tc := range []struct {
		name      string
		eventType notifications.EventType
		expiresAt time.Time
		promptErr error
		wantErr   bool
	}{
		{name: "unverifiable prompt", eventType: notifications.EventQueueYourTurn, promptErr: queue.ErrUnverifiablePrompt},
		{name: "prompt past 24 hours", eventType: notifications.EventQueueYourTurn, expiresAt: now.Add(25 * time.Hour)},
		{name: "prompt lookup failure", eventType: notifications.EventQueueYourTurn, promptErr: lookupErr, wantErr: true},
		{name: "live sessions not configured", eventType: notifications.EventSessionStarted, wantErr: true},
		{name: "type without a route", eventType: notifications.EventCircleArchived, wantErr: true},
	} {
		t.Run(tc.name, func(t *testing.T) {
			sources := &routeRecorder{promptFact: queue.PromptOccurrence{SourceEventAt: now}, promptErr: tc.promptErr}
			recheck := newPushEligibilityRecheck(sources, sources, sources, sources, nil, sources.reminder)
			eligible, err := recheck(context.Background(), notifications.DispatchIntent{
				Type: tc.eventType, PushExpiresAt: tc.expiresAt,
				SourceRef: notifications.SourceRef{Type: notifications.SourceSession, ID: uuid.New()},
			})
			if eligible || (err != nil) != tc.wantErr || sources.route != "" {
				t.Fatalf("eligible=%v err=%v route=%q, want a refusal with error=%v", eligible, err, sources.route, tc.wantErr)
			}
		})
	}
}
