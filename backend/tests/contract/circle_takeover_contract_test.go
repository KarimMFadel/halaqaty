//go:build contract

package contract

import (
	"context"
	"encoding/json"
	"net/http"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

const takeoverPath = "/circles/" + contractCircleID + "/takeover"

// takeoverStore is the transfer store with an erased or living owner.
type takeoverStore struct {
	*transferStore
	ownerErased bool
	reopened    int
}

func (s *takeoverStore) WithinTransaction(ctx context.Context, fn func(rbac.Store) error) error {
	if s.failure != nil {
		return s.failure
	}
	return fn(s)
}

func (s *takeoverStore) CircleOwnerErased(context.Context, string) (bool, error) {
	return s.ownerErased, nil
}

func (s *takeoverStore) ReopenCircle(_ context.Context, circleID string) error {
	circle := s.circles[circleID]
	circle.IsArchived = false
	s.circles[circleID] = circle
	return nil
}

func (s *takeoverStore) ProjectCircleReopened(context.Context, string, string) error {
	s.reopened++
	return nil
}

// newTakeoverStore has an archived circle owned by another teacher.
func newTakeoverStore(callerRole string, ownerErased bool) *takeoverStore {
	store := &takeoverStore{transferStore: newTransferStore(contractTeacherAID, callerRole), ownerErased: ownerErased}
	circle := store.circles[contractCircleID]
	circle.IsArchived = true
	store.circles[contractCircleID] = circle
	return store
}

func TestCircleTakeoverContract(t *testing.T) {
	for _, tc := range []struct {
		name        string
		role        string
		ownerErased bool
		signedIn    bool
		status      int
		code        string
	}{
		{"no credentials", rbac.RoleSupervisor, true, false, http.StatusUnauthorized, httpconst.ErrorCodeUnauthorized},
		{"supervisor takes over", rbac.RoleSupervisor, true, true, http.StatusOK, ""},
		{"teacher takes over", rbac.RoleTeacher, true, true, http.StatusOK, ""},
		{"student", rbac.RoleStudent, true, true, http.StatusForbidden, httpconst.ErrorCodeForbidden},
		{"owner not erased", rbac.RoleSupervisor, false, true, http.StatusConflict, httpconst.ErrorCodeCircleTakeoverUnavailable},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := newTakeoverStore(tc.role, tc.ownerErased)
			rec := sendTransfer(store, http.MethodPost, takeoverPath, ``, tc.signedIn)
			if rec.Code != tc.status {
				t.Fatalf("status = %d, want %d: %s", rec.Code, tc.status, rec.Body.String())
			}
			if tc.code != "" {
				expectClosureError(t, rec, tc.status, tc.code)
				if store.circles[contractCircleID].TeacherID != contractTeacherAID || store.reopened != 0 {
					t.Fatal("a refused takeover changed the circle")
				}
				return
			}
			var body rbac.CircleResponse
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil {
				t.Fatal(err)
			}
			if body.IsArchived || body.CanTakeOver || store.circles[contractCircleID].TeacherID != testLocalUserID ||
				store.members[contractCircleID][testLocalUserID] != rbac.RoleTeacher || store.reopened != 1 {
				t.Fatalf("body=%+v owner=%s role=%s reopened=%d", body, store.circles[contractCircleID].TeacherID,
					store.members[contractCircleID][testLocalUserID], store.reopened)
			}
		})
	}
}
