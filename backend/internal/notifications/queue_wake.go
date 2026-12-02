package notifications

import (
	"context"
	"errors"
	"fmt"
)

// WakeQueueIntents rechecks held queue prompts after token registration. An
// empty userID scans a bounded batch so transient failures can be retried.
func (r *Repository) WakeQueueIntents(ctx context.Context, userID string, recheck func(context.Context, DispatchIntent) (bool, error)) error {
	if recheck == nil {
		return errors.New("queue wake requires eligibility recheck")
	}
	var user any
	if userID != "" {
		user = userID
	}
	rows, err := r.pool.Query(ctx, pendingQueueWakeQuery, user)
	if err != nil {
		return fmt.Errorf("list queue wake candidates: %w", err)
	}
	var intents []DispatchIntent
	for rows.Next() {
		var i DispatchIntent
		if err := rows.Scan(&i.ID, &i.UserID, &i.Type, &i.SourceEventID, &i.SourceRef.Type, &i.SourceRef.ID, &i.Title, &i.Body, &i.PushExpiresAt, &i.PreferenceOverride); err != nil {
			rows.Close()
			return fmt.Errorf("scan queue wake candidate: %w", err)
		}
		intents = append(intents, i)
	}
	err = rows.Err()
	rows.Close()
	if err != nil {
		return fmt.Errorf("read queue wake candidates: %w", err)
	}
	var errs []error
	for _, intent := range intents {
		eligible, err := recheck(ctx, intent)
		if err != nil {
			errs = append(errs, err)
			if _, deferErr := r.pool.Exec(ctx, deferQueueWakeQuery, intent.ID); deferErr != nil {
				errs = append(errs, deferErr)
			}
			continue
		}
		if !eligible {
			_, err = r.SuppressIntent(ctx, intent.ID, intent.UserID, DeliveryExpired)
		} else {
			_, err = r.pool.Exec(ctx, wakeQueueIntentQuery, intent.ID)
		}
		if err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}
