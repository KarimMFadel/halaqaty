package main

import (
	"context"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// speakRequestNotifier delivers a request to speak to one participant, on the
// devices that may still receive the session's live events.
func speakRequestNotifier(hub *realtime.Hub, recipients realtime.SessionEventAuthorizer) sessions.SpeakRequestNotifier {
	return func(ctx context.Context, sessionID, userID string, payload map[string]any) error {
		topic, err := realtime.NewSessionTopic(sessionID)
		if err != nil {
			return err
		}
		current := recipients(sessionID)
		// No event ID: each request is new, so there is nothing to deduplicate.
		return hub.BroadcastAuthorized(ctx, topic, realtime.AuthorizedDelivery{
			Payload: payload,
			Authorize: func(ctx context.Context, connection realtime.ConnectionIdentity) (bool, error) {
				if connection.UserID != userID {
					return false, nil
				}
				return current(ctx, connection)
			},
		})
	}
}

// circleEventNotifier delivers a circle-wide session event, such as a session
// going live, to the connections authorize still admits for that circle.
func circleEventNotifier(hub *realtime.Hub, authorize func(circleID string) realtime.DeliveryAuthorizer) sessions.CircleEventNotifier {
	return func(ctx context.Context, circleID, eventID string, payload map[string]any) error {
		topic, err := realtime.NewCircleTopic(circleID)
		if err != nil {
			return err
		}
		return hub.BroadcastAuthorized(ctx, topic, realtime.AuthorizedDelivery{
			EventID: eventID, Payload: payload, Authorize: authorize(circleID),
		})
	}
}

// sessionEventNotifier delivers a session event, such as its ending or a lock
// change, to everyone who may still receive its live events.
func sessionEventNotifier(hub *realtime.Hub, recipients realtime.SessionEventAuthorizer) sessions.SessionEventNotifier {
	return func(ctx context.Context, sessionID, eventID string, payload map[string]any) error {
		topic, err := realtime.NewSessionTopic(sessionID)
		if err != nil {
			return err
		}
		return hub.BroadcastAuthorized(ctx, topic, realtime.AuthorizedDelivery{
			EventID: eventID, Payload: payload, Authorize: recipients(sessionID),
		})
	}
}
