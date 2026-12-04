package main

import (
	"context"
	"errors"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
)

func notificationSessionValidator(repo *auth.SessionRepository) func(context.Context, string, string) (bool, error) {
	return func(ctx context.Context, sessionID, userID string) (bool, error) {
		session, err := repo.GetByIDAndUserID(ctx, sessionID, userID)
		if errors.Is(err, auth.ErrSessionNotFound) {
			return false, nil
		}
		if err != nil {
			return false, err
		}
		return session.RevokedAt == nil && time.Now().Before(session.ExpiresAt), nil
	}
}
