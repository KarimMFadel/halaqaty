//go:build integration

package sessions

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestActiveSessionInCircle_FindsOnlyTheRunningSession(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	circle := f.Circle("Al-Noor", f.User("Ali"))
	repo := NewSessionRepository(f.Pool)
	f.Session(circle, time.Now().Add(-3*time.Hour))
	if _, active, err := repo.ActiveSessionInCircle(context.Background(), circle); err != nil || active {
		t.Fatalf("an ended session is not active: active=%v err=%v", active, err)
	}
	running := f.Session(circle, time.Now().Add(-time.Minute))
	f.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, running)
	id, active, err := repo.ActiveSessionInCircle(context.Background(), circle)
	if err != nil || !active || id != running {
		t.Fatalf("got id=%s active=%v err=%v, want %s", id, active, err, running)
	}
}

// F-022: when app staff archive a circle, its live session ends in the database.
func TestEndCircleSession_EndsTheRunningSessionOnce(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	circle := f.Circle("Al-Noor", f.User("Ali"))
	repo := NewSessionRepository(f.Pool)
	running := f.Session(circle, time.Now().Add(-time.Minute))
	f.Exec(`UPDATE sessions SET status = 'active', actual_end = NULL WHERE id = $1::uuid`, running)
	_, _, gateway, _ := newPresenceService(t)
	svc := NewService(repo, gateway, &fakeRoles{roles: map[string]map[string]string{}})
	for range 2 { // the second call finds no live session and succeeds
		if err := svc.EndCircleSession(context.Background(), circle); err != nil {
			t.Fatal(err)
		}
	}
	if _, active, err := repo.ActiveSessionInCircle(context.Background(), circle); err != nil || active {
		t.Fatalf("after closing: active=%v err=%v", active, err)
	}
}
