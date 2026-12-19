//go:build integration

package chat

import (
	"context"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

func TestNotificationEligibilityRecheck(t *testing.T) {
	repo := newChatRepo(t)
	ctx := context.Background()
	teacher := seedUser(t, repo, "elig-teacher")
	student := seedUser(t, repo, "elig-student")
	circle := seedCircle(t, repo, "Eligibility", teacher)
	sent := time.Now().UTC().Add(-time.Minute)
	seedMember(t, repo, circle, teacher, "teacher", sent.Add(-time.Hour))
	seedMember(t, repo, circle, student, "student", sent.Add(-time.Hour))
	group := seedMessage(t, repo, teacher, &circle, nil, sent, "group")
	direct := seedMessage(t, repo, teacher, nil, &student, sent, "direct")
	check := func(kind notifications.EventType, id notifications.SourceRef, want bool) {
		t.Helper()
		got, err := repo.NotificationEligibilityRecheck(ctx, notifications.DispatchIntent{Type: kind, UserID: student, SourceRef: id})
		if err != nil || got != want {
			t.Fatalf("%s eligible=%v err=%v, want %v", kind, got, err, want)
		}
	}
	groupRef := notifications.SourceRef{Type: notifications.SourceMessage, ID: group}
	directRef := notifications.SourceRef{Type: notifications.SourceMessage, ID: direct}
	check(notifications.EventGroupMessage, groupRef, true)
	check(notifications.EventPrivateMessage, directRef, true)
	for _, archived := range []bool{true, false} {
		if _, err := repo.pool.Exec(ctx, `UPDATE circles SET is_archived = $2 WHERE id = $1`, circle, archived); err != nil {
			t.Fatal(err)
		}
		check(notifications.EventGroupMessage, groupRef, !archived)
		check(notifications.EventPrivateMessage, directRef, !archived)
	}
	if _, err := repo.pool.Exec(ctx, `UPDATE circle_members SET joined_at = $1 WHERE circle_id = $2 AND user_id = $3`, sent.Add(time.Second), circle, student); err != nil {
		t.Fatal(err)
	}
	check(notifications.EventGroupMessage, groupRef, false)
	check(notifications.EventPrivateMessage, directRef, true)
	if _, err := repo.pool.Exec(ctx, `DELETE FROM circle_members WHERE circle_id = $1 AND user_id = $2`, circle, student); err != nil {
		t.Fatal(err)
	}
	check(notifications.EventPrivateMessage, directRef, false)
	seedMember(t, repo, circle, student, "student", sent.Add(-time.Hour))
	if _, err := repo.pool.Exec(ctx, `UPDATE messages SET deleted_at = NOW() WHERE id IN ($1, $2)`, group, direct); err != nil {
		t.Fatal(err)
	}
	check(notifications.EventGroupMessage, groupRef, false)
	check(notifications.EventPrivateMessage, directRef, false)
	canceled, cancel := context.WithCancel(ctx)
	cancel()
	if ok, err := repo.NotificationEligibilityRecheck(canceled, notifications.DispatchIntent{Type: notifications.EventGroupMessage, UserID: student, SourceRef: groupRef}); err == nil || ok {
		t.Fatalf("canceled query: eligible=%v err=%v", ok, err)
	}
}
