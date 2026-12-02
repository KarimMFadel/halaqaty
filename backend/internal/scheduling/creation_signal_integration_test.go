//go:build integration

package scheduling

import (
	"context"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

func TestReminderOwnerSignalsOnlyNewCommittedProjections(t *testing.T) {
	ctx := context.Background()
	f := seedReminderFixture(t, ctx)
	probe := testsupport.StartCreationSignalProbe(t, f.pool, f.notices)
	f.sched.SetNotificationTransactionWrapper(f.notices.WrapCreationTx)
	count, err := f.scanner.EnqueueDueReminders(ctx, f.scanNow)
	if err != nil || count != 4 {
		t.Fatalf("first scan count=%d err=%v", count, err)
	}
	for i := 0; i < count; i++ {
		user, id := probe.Next(t)
		var exists bool
		if err := f.pool.QueryRow(ctx, "SELECT EXISTS (SELECT 1 FROM notifications WHERE user_id=$1 AND id=$2 AND type='session_reminder')", user, id).Scan(&exists); err != nil || !exists {
			t.Fatalf("signal %s:%s is not committed: %t %v", user, id, exists, err)
		}
	}
	count, err = f.scanner.EnqueueDueReminders(ctx, f.scanNow)
	if err != nil || count != 0 {
		t.Fatalf("rescan count=%d err=%v", count, err)
	}
	probe.ExpectNone(t)
}
