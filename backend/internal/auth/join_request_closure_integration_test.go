//go:build integration

package auth_test

import (
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
)

// ADR-039: closing an account cancels the person's waiting join requests, and
// archiving circles at an owner's closure cancels the requests to them.
func TestClosure_CancelsWaitingJoinRequests(t *testing.T) {
	f := newOwnerFixture(t)
	asker, other := f.User("Huda"), f.User("Zainab")
	mine := f.text(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source) VALUES ($1::uuid, $2::uuid, 'link') RETURNING id::text`, f.circle, asker)
	toSecond := f.text(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source) VALUES ($1::uuid, $2::uuid, 'discovery') RETURNING id::text`, f.second, other)

	if err := f.closeAs(asker, auth.ClosureDeactivation); err != nil {
		t.Fatalf("close the asker: %v", err)
	}
	if got := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, mine); got != "cancelled" {
		t.Fatalf("the asker's request is %s, want cancelled", got)
	}
	if got := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, toSecond); got != "pending" {
		t.Fatalf("another person's request is %s, want pending", got)
	}

	if err := f.closeAs(f.teacher, auth.ClosureDeletion, f.circle, f.second); err != nil {
		t.Fatalf("close the owner: %v", err)
	}
	if got := f.text(`SELECT state FROM circle_join_requests WHERE id = $1::uuid`, toSecond); got != "cancelled" {
		t.Fatalf("a request to an archived circle is %s, want cancelled", got)
	}
}

// Erasure deletes the requests the person made and forgets the answers they
// gave, which stay on the other person's record.
func TestEraseAccount_RemovesJoinRequests(t *testing.T) {
	f, _ := newErasureFixture(t)
	other := f.User("Zainab")
	f.Exec(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source, state, resolved_at, resolved_by_user_id)
		VALUES ($1::uuid, $2::uuid, 'link', 'declined', NOW(), $3::uuid)`, f.circle, f.student, f.teacher)
	f.Exec(`INSERT INTO circle_join_requests (circle_id, requester_user_id, source, state, resolved_at, resolved_by_user_id)
		VALUES ($1::uuid, $2::uuid, 'link', 'accepted', NOW(), $3::uuid)`, f.circle, other, f.student)
	deletionDue(f, t)
	f.erase(t)
	if got := f.count(t, `circle_join_requests WHERE requester_user_id = $1::uuid`, f.student); got != 0 {
		t.Errorf("the person's requests left = %d, want 0", got)
	}
	if got := f.count(t, `circle_join_requests WHERE resolved_by_user_id = $1::uuid`, f.student); got != 0 {
		t.Errorf("answers still naming the person = %d, want 0", got)
	}
	if got := f.count(t, `circle_join_requests WHERE requester_user_id = $1::uuid AND state = 'accepted'`, other); got != 1 {
		t.Error("the other person's answered request must stay")
	}
}
