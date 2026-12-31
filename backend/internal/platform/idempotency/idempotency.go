// Package idempotency makes a repeated create or change request answer with the
// first result. One person's key names one command, for every feature that uses
// it (ADR-048).
package idempotency

import (
	"context"
	"crypto/sha256"
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"
)

// ErrReplayConflict means the key was reused for different command input.
var ErrReplayConflict = errors.New("idempotency key already used for different input")

// Querier is the open transaction that holds both the command and its replay row.
type Querier interface {
	QueryRow(context.Context, string, ...any) pgx.Row
	Exec(context.Context, string, ...any) (pgconn.CommandTag, error)
}

// ReplayRecord is the durable response identity of one actor's command.
type ReplayRecord struct {
	ActorID            string
	IdempotencyKey     string
	CommandFingerprint string
	ResponseStatus     int
	ResponseResourceID *string
}

// LoadReplay reads a stored command result.
func LoadReplay(ctx context.Context, tx Querier, actorID, key string) (*ReplayRecord, error) {
	var record ReplayRecord
	var resource sql.NullString
	err := tx.QueryRow(ctx, getReplayQuery, actorID, key).Scan(
		&record.ActorID, &record.IdempotencyKey, &record.CommandFingerprint,
		&record.ResponseStatus, &resource,
	)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, nil
	}
	if err != nil {
		return nil, fmt.Errorf("load replay: %w", err)
	}
	if resource.Valid {
		record.ResponseResourceID = &resource.String
	}
	return &record, nil
}

// ReplayOrExecute runs inside the caller's transaction. The advisory transaction
// lock serializes the same actor/key; commit mutation and replay together.
func ReplayOrExecute(ctx context.Context, tx Querier, actorID, key, fingerprint string, execute func(context.Context) (int, *string, error)) (ReplayRecord, bool, error) {
	if _, err := tx.Exec(ctx, lockReplayQuery, actorID, key); err != nil {
		return ReplayRecord{}, false, fmt.Errorf("lock replay: %w", err)
	}
	prior, err := LoadReplay(ctx, tx, actorID, key)
	if err != nil {
		return ReplayRecord{}, false, err
	}
	if prior != nil {
		if prior.CommandFingerprint != fingerprint {
			return ReplayRecord{}, false, ErrReplayConflict
		}
		return *prior, true, nil
	}
	status, resource, err := execute(ctx)
	if err != nil {
		return ReplayRecord{}, false, fmt.Errorf("execute command: %w", err)
	}
	record := ReplayRecord{ActorID: actorID, IdempotencyKey: key, CommandFingerprint: fingerprint, ResponseStatus: status, ResponseResourceID: resource}
	result, err := tx.Exec(ctx, insertReplayQuery, actorID, key, fingerprint, status, resource)
	if err != nil {
		return ReplayRecord{}, false, fmt.Errorf("store replay: %w", err)
	}
	if result.RowsAffected() != 1 {
		return ReplayRecord{}, false, ErrReplayConflict
	}
	return record, false, nil
}

// Fingerprint identifies what a command does, so that a key cannot be reused
// for something else. operation keeps equal content of two commands apart.
func Fingerprint(operation string, command any) (string, error) {
	encoded, err := json.Marshal(command)
	if err != nil {
		return "", fmt.Errorf("encode command: %w", err)
	}
	return fmt.Sprintf("%s:%x", operation, sha256.Sum256(encoded)), nil
}

// CreateOnce runs create for the first request with this key and returns the ID
// it made. A repeat returns the same ID with replayed set, and the caller must
// check that the actor may still see that item.
func CreateOnce(ctx context.Context, tx Querier, actorID, key, operation string, content any, create func() (string, error)) (id string, replayed bool, err error) {
	fingerprint, err := Fingerprint(operation, content)
	if err != nil {
		return "", false, err
	}
	record, replayed, err := ReplayOrExecute(ctx, tx, actorID, key, fingerprint, func(context.Context) (int, *string, error) {
		created, err := create()
		return http.StatusCreated, &created, err
	})
	if err != nil {
		return "", false, err
	}
	if record.ResponseResourceID == nil {
		return "", false, errors.New("replay row names no item")
	}
	return *record.ResponseResourceID, replayed, nil
}
