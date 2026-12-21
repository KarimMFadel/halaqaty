//go:build integration

package queue

import (
	"context"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
)

// Events and stored prompt facts name the end Surah only for a range that ends
// in another Surah, so a round in one Surah keeps its earlier payload.
func TestRealtimeOutboxProjector_RangeFieldsFollowTheEndSurah(t *testing.T) {
	endSurah := 114
	for _, tc := range []struct {
		name string
		in   QuranRange
		want map[string]any
	}{
		{"one Surah", QuranRange{SurahID: 78, FromAyah: 1, ToAyah: 40},
			map[string]any{"surah_id": 78.0, "surah_name": "An-Naba", "from_ayah": 1.0, "to_ayah": 40.0}},
		{"across Surahs", QuranRange{SurahID: 78, FromAyah: 1, ToSurahID: &endSurah, ToAyah: 6},
			map[string]any{"surah_id": 78.0, "surah_name": "An-Naba", "from_ayah": 1.0, "to_surah_id": 114.0, "to_surah_name": "An-Nas", "to_ayah": 6.0}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			ctx := context.Background()
			repo := newQueueRepository(t)
			teacherID, studentID := qSeedUser(t, repo, "range-teacher"), qSeedUser(t, repo, "range-student")
			circleID := qSeedCircle(t, repo, teacherID)
			qSeedMember(t, repo, circleID, teacherID, "teacher", time.Now().UTC())
			qSeedMember(t, repo, circleID, studentID, "student", time.Now().UTC())
			sessionID := qInsertSession(t, repo, circleID, teacherID, "managers_and_student")
			if _, err := repo.pool.Exec(ctx, `UPDATE sessions SET status = 'active', queue_population_policy = 'all_active_students' WHERE id = $1::uuid`, sessionID); err != nil {
				t.Fatal(err)
			}

			tickets := realtime.NewTicketService(outboxRealtimeTicketReader{circleID: circleID})
			hub := realtime.NewHub(tickets, outboxRealtimeAuthorizer{allowed: map[string]bool{studentID: true}})
			projector := NewRealtimeOutboxProjector(repo, hub)
			hub.RegisterSessionEventProvider(projector.QueueState)
			server := httptest.NewServer(hub)
			defer server.Close()

			round, err := NewRoundService(repo).Prepare(ctx, PrepareRoundInput{SessionID: sessionID, Type: RoundTypeRevision,
				SurahID: tc.in.SurahID, FromAyah: tc.in.FromAyah, ToSurahID: tc.in.ToSurahID, ToAyah: tc.in.ToAyah, CreatedBy: teacherID})
			if err != nil || round.Lifecycle != RoundLifecycleActive {
				t.Fatalf("prepare: %+v, %v", round, err)
			}
			student := outboxRealtimeConnect(t, repo, server, tickets, studentID, sessionID)
			defer func() { _ = student.Close() }()
			turns := NewTurnService(repo)
			advanced, err := turns.Advance(ctx, round.ID, round.Version)
			if err != nil {
				t.Fatal(err)
			}
			if _, err := turns.Start(ctx, *advanced.SelectedEntryID, 1, teacherID); err != nil {
				t.Fatal(err)
			}

			events, err := repo.ClaimDueOutboxEvents(ctx, 10)
			if err != nil {
				t.Fatal(err)
			}
			storedEnd := false
			for _, event := range events {
				storedEnd = storedEnd || strings.Contains(string(event.EventMetadata), "to_surah_id")
				if err := projector.ProjectAndDeliver(ctx, event); err != nil {
					t.Fatalf("project %s: %v", event.EventType, err)
				}
			}
			if storedEnd != (tc.in.ToSurahID != nil) {
				t.Fatalf("stored prompt facts name an end Surah = %t", storedEnd)
			}

			seen := map[string]bool{}
			for !seen[realtime.EventQueueYourTurn] {
				event := outboxRealtimeRead(t, student)
				kind, _ := event["type"].(string)
				seen[kind] = true
				if kind != realtime.EventQueueRoundStarted && kind != realtime.EventQueueYourTurn {
					continue
				}
				payload, _ := event["payload"].(map[string]any)
				for _, key := range []string{"surah_id", "surah_name", "from_ayah", "to_surah_id", "to_surah_name", "to_ayah"} {
					got, present := payload[key]
					want, wanted := tc.want[key]
					if present != wanted || got != want {
						t.Errorf("%s: %s = %v (present %t), want %v", kind, key, got, present, want)
					}
				}
			}
			if !seen[realtime.EventQueueRoundStarted] {
				t.Fatal("round_started was not delivered")
			}
		})
	}
}
