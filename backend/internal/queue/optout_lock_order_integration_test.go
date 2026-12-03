//go:build integration

package queue

import (
	"context"
	"errors"
	"testing"
	"time"

	"github.com/google/uuid"
)

func TestOptOutDecisionWaitsForSessionLock(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	old, student := activePrompt(t, f.repo, f.round.ID)
	service := NewOptOutService(f.repo)
	request, err := service.Request(ctx, f.session, student)
	if err != nil {
		t.Fatal(err)
	}
	lock := qLockSession(t, f.repo, f.session)
	blockedCtx, cancel := context.WithTimeout(ctx, 5*time.Second)
	done := make(chan error, 1)
	go func() {
		_, err := service.DecideForSession(blockedCtx, f.session, request.Request.ID, f.teacher, OptOutRequestStatusApproved, request.Entry.Version)
		done <- err
	}()
	defer func() { cancel(); _ = lock.Rollback(ctx); <-done }()
	var pid int
	if err := lock.QueryRow(ctx, `SELECT pg_backend_pid()`).Scan(&pid); err != nil {
		t.Fatal(err)
	}
	for {
		var blocked bool
		if err := f.repo.pool.QueryRow(blockedCtx, `SELECT EXISTS(SELECT 1 FROM pg_stat_activity WHERE $1 = ANY(pg_blocking_pids(pid)))`, pid).Scan(&blocked); err != nil {
			t.Fatal(err)
		}
		if blocked {
			break
		}
		select {
		case err := <-done:
			done <- err
			t.Fatalf("decision finished before session lock released: %v", err)
		case <-blockedCtx.Done():
			t.Fatal("decision did not block")
		case <-time.After(10 * time.Millisecond):
		}
	}
	probe, err := f.repo.pool.Begin(ctx)
	if err != nil {
		t.Fatal(err)
	}
	_, err = probe.Exec(ctx, `SELECT id FROM recitation_queue_entries WHERE id=$1::uuid FOR UPDATE NOWAIT`, request.Entry.ID)
	_ = probe.Rollback(ctx)
	if err != nil {
		t.Fatalf("decision locked entry before session: %v", err)
	}
	cancel()
	if err := <-done; !errors.Is(err, context.Canceled) {
		done <- err
		t.Fatalf("cancel blocked decision: %v", err)
	}
	done <- nil
	if err := lock.Rollback(ctx); err != nil {
		t.Fatal(err)
	}
	if _, err := service.DecideForSession(ctx, f.session, request.Request.ID, f.teacher, OptOutRequestStatusApproved, request.Entry.Version); err != nil {
		t.Fatalf("decision after lock release: %v", err)
	}
	assertInvalidated(t, f.repo, old)
	replacement, recipient := activePrompt(t, f.repo, f.round.ID)
	if replacement == old || recipient == student {
		t.Fatal("approval did not replace next prompt")
	}
}

func TestOptOutDecisionWrongSessionDoesNotWaitForOwnerLock(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 3)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	_, student := activePrompt(t, f.repo, f.round.ID)
	service := NewOptOutService(f.repo)
	request, err := service.Request(ctx, f.session, student)
	if err != nil {
		t.Fatal(err)
	}
	lock := qLockSession(t, f.repo, f.session)
	defer func() { _ = lock.Rollback(ctx) }()
	decisionCtx, cancel := context.WithTimeout(ctx, time.Second)
	defer cancel()
	_, err = service.DecideForSession(decisionCtx, uuid.NewString(), request.Request.ID, f.teacher, OptOutRequestStatusApproved, request.Entry.Version)
	var queueErr *QueueError
	if !errors.As(err, &queueErr) || queueErr.Code != QueueErrorCodeInvalidTransition {
		t.Fatalf("wrong session decision: %v; want invalid transition", err)
	}
}
