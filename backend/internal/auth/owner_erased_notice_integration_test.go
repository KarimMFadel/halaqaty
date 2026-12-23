//go:build integration

package auth_test

import (
	"context"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
)

// When the owner of an archived circle is erased, every current member is told:
// its teachers and supervisors that they may take it over, the others that it
// stays archived until one of them does (Karim, 2026-12-23). Members of an
// active circle, closed accounts and the owner get nothing.
func TestEraseAccount_TellsMembersOfTheOwnersArchivedCircles(t *testing.T) {
	f := newClosureFixture(t)
	f.repo.SetChatErasure(chat.EraseMessagesAndUploads)
	f.repo.EnableOwnerErasedNotices(notifications.ProjectCircleOwnerErased)
	supervisor, closed := f.User("Sara"), f.User("Closed")
	f.Join(f.circle, supervisor, "supervisor")
	f.Join(f.circle, closed, "student")
	active := f.Circle("Still open", f.teacher)
	activeStudent := f.User("Active")
	f.Join(active, activeStudent, "student")
	f.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, f.circle)
	f.Exec(`UPDATE users SET deleted_at = NOW() WHERE id = $1::uuid`, closed)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 hour' WHERE id = $1::uuid`, f.teacher)

	if erased, err := f.repo.EraseAccount(context.Background(), f.teacher); err != nil || !erased {
		t.Fatalf("EraseAccount = %t, %v; want true", erased, err)
	}

	notices := func(user, kind string) int {
		return f.count(t, `notifications WHERE user_id = $1::uuid AND type = $2 AND source_ref_id = $3::uuid AND source_event_id LIKE 'circle_owner_erased:%'`,
			user, kind, f.circle)
	}
	if got := notices(supervisor, "circle_takeover_available"); got != 1 {
		t.Errorf("supervisor takeover notices = %d, want 1", got)
	}
	if got := notices(f.student, "circle_archived"); got != 1 {
		t.Errorf("student archive notices = %d, want 1", got)
	}
	if got := notices(f.student, "circle_takeover_available"); got != 0 {
		t.Errorf("the student was offered the circle")
	}
	for name, user := range map[string]string{"closed account": closed, "active circle member": activeStudent, "erased owner": f.teacher} {
		if got := f.count(t, `notifications WHERE user_id = $1::uuid AND source_event_id LIKE 'circle_owner_erased:%'`, user); got != 0 {
			t.Errorf("%s got %d notices", name, got)
		}
	}
}
