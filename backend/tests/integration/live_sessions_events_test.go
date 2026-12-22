//go:build integration

package integration

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"sync"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// eventLog records the live events one service sends.
type eventLog struct {
	mu     sync.Mutex
	events []map[string]any
}

func (l *eventLog) record(_ context.Context, _, _ string, event map[string]any) error {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.events = append(l.events, event)
	return nil
}

// ofKind returns the payloads of the events of one type, in order.
func (l *eventLog) ofKind(kind string) []map[string]any {
	l.mu.Lock()
	defer l.mu.Unlock()
	var out []map[string]any
	for _, e := range l.events {
		if e["type"] == kind {
			out = append(out, e["payload"].(map[string]any))
		}
	}
	return out
}

// connectedGateway answers presence syncs with a fixed set of connected people.
type connectedGateway struct {
	integGateway
	connected []string
}

func (g *connectedGateway) ListParticipants(context.Context, sessions.MediaRoomRef) ([]string, error) {
	return g.connected, nil
}

// T112 (G-10): against the real presence tables, joining announces the
// person's stored name and circle role, and leaving or dropping off the media
// room announces their departure.
func TestLiveEventsIntegration_PresenceChangesAreAnnounced(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx := context.Background()
	gateway := &connectedGateway{}
	svc, err := sessions.NewServiceWithRoomKey(env.repo, gateway, &integRoles{pool: env.pool}, []byte("integration-room-key"))
	if err != nil {
		t.Fatal(err)
	}
	log := &eventLog{}
	svc.SetSessionEventNotifier(log.record)
	teacher, student, supervisor := env.userIDs["teacher"], env.userIDs["student"], env.userIDs["supervisor"]
	if _, err := env.pool.Exec(ctx, `INSERT INTO profiles (user_id, display_name) VALUES ($1::uuid, 'Ahmed') ON CONFLICT (user_id) DO UPDATE SET display_name = 'Ahmed'`, student); err != nil {
		t.Fatalf("name the student: %v", err)
	}

	created, err := svc.CreateAdHocSession(ctx, teacher, env.circleID)
	if err != nil {
		t.Fatal(err)
	}
	started, _, err := svc.StartSession(ctx, teacher, created.ID)
	if err != nil {
		t.Fatal(err)
	}
	for _, userID := range []string{student, supervisor} {
		if _, _, err := svc.JoinSession(ctx, userID, started.ID); err != nil {
			t.Fatalf("join %s: %v", userID, err)
		}
	}
	joined := log.ofKind("session.participant_joined")
	if len(joined) != 3 {
		t.Fatalf("joined events = %v, want the starter and both joiners", joined)
	}
	if got := joined[1]; got["user_id"] != student || got["display_name"] != "Ahmed" || got["role"] != "student" || got["session_id"] != started.ID {
		t.Fatalf("student joined payload = %v", got)
	}
	if got := joined[2]; got["user_id"] != supervisor || got["role"] != "supervisor" {
		t.Fatalf("supervisor joined payload = %v", got)
	}

	if _, err := svc.LeaveSession(ctx, student, started.ID, false); err != nil {
		t.Fatalf("leave: %v", err)
	}
	// The supervisor's connection drops; the grace for a new joiner has passed.
	if _, err := env.pool.Exec(ctx, `UPDATE session_participant_presence SET last_joined_at = NOW() - INTERVAL '5 minutes' WHERE session_id = $1::uuid`, started.ID); err != nil {
		t.Fatalf("age presence: %v", err)
	}
	gateway.connected = []string{teacher}
	if err := svc.SettleActiveSession(ctx, started); err != nil {
		t.Fatalf("settle: %v", err)
	}

	left := log.ofKind("session.participant_left")
	if len(left) != 2 || left[0]["user_id"] != student || left[1]["user_id"] != supervisor {
		t.Fatalf("left events = %v, want the student who left, then the supervisor who dropped off", left)
	}
	for _, payload := range left {
		if len(payload) != 2 || payload["session_id"] != started.ID {
			t.Errorf("left payload = %v, want only session_id and user_id", payload)
		}
	}

	// T114 (G-12): neither of them can be muted now.
	for _, userID := range []string{student, supervisor} {
		if err := svc.MuteParticipant(ctx, teacher, started.ID, userID); !errors.Is(err, sessions.ErrSessionNotFound) {
			t.Errorf("mute of %s after they left = %v, want ErrSessionNotFound", userID, err)
		}
	}
}

// A repeated removal changes nothing, so it is audited and announced once; a
// removal after the end tells nobody.
func TestLiveEventsIntegration_RemovalIsAuditedAndAnnouncedOnce(t *testing.T) {
	env := setupSessionIntegEnv(t)
	ctx := context.Background()
	log := &eventLog{}
	env.svc.SetSessionEventNotifier(log.record)
	var audit bytes.Buffer
	env.svc.SetAuditLogger(logging.NewAuditLogger(slog.New(slog.NewJSONHandler(&audit, nil))))
	teacher, student, supervisor := env.userIDs["teacher"], env.userIDs["student"], env.userIDs["supervisor"]

	created, err := env.svc.CreateAdHocSession(ctx, teacher, env.circleID)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := env.svc.StartSession(ctx, teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	for _, userID := range []string{student, supervisor} {
		if _, _, err := env.svc.JoinSession(ctx, userID, created.ID); err != nil {
			t.Fatalf("join: %v", err)
		}
	}
	for i := 0; i < 2; i++ {
		if _, err := env.svc.RemoveParticipant(ctx, teacher, created.ID, student); err != nil {
			t.Fatalf("removal %d: %v", i+1, err)
		}
	}
	if _, err := env.svc.EndSession(ctx, teacher, created.ID, sessions.EndReasonManual); err != nil {
		t.Fatal(err)
	}
	if _, err := env.svc.RemoveParticipant(ctx, teacher, created.ID, supervisor); err != nil {
		t.Fatalf("removal after the end: %v", err)
	}

	removed := log.ofKind("session.participant_removed")
	if len(removed) != 1 || removed[0]["user_id"] != student {
		t.Fatalf("removed events = %v, want the student once", removed)
	}
	if got := strings.Count(audit.String(), logging.ActionLiveSessionRemove); got != 2 {
		t.Fatalf("removal audit records = %d, want one per real removal (student, then supervisor): %s", got, audit.String())
	}
}
