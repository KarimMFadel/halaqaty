package main

import (
	"context"
	"errors"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// realtimeSessionValidator applies to an open connection the same rules REST
// applies to a request: the session belongs to the user and is not revoked,
// expired or idle too long. An unusable ID is a denial, not an error, because an
// error aborts the delivery for everyone else on the topic.
func realtimeSessionValidator(repo *auth.SessionRepository, sessions *auth.SessionService) func(context.Context, string, string) (bool, error) {
	return func(ctx context.Context, sessionID, userID string) (bool, error) {
		if _, err := uuid.Parse(sessionID); err != nil {
			return false, nil
		}
		session, err := repo.GetByIDAndUserID(ctx, sessionID, userID)
		if errors.Is(err, auth.ErrSessionNotFound) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		return !sessions.IsExpired(session), nil
	}
}

// newRealtimeHub builds the hub with the check that a connection's device is
// still signed in (FR-034), which the hub alone does not require.
func newRealtimeHub(tickets *realtime.TicketService, topics realtime.SessionTopicAuthorizer, sessionOpen func(context.Context, string, string) (bool, error)) *realtime.Hub {
	hub := realtime.NewHub(tickets, topics)
	hub.SetSessionCheck(sessionOpen)
	return hub
}
