//go:build contract

package contract

import (
	"bytes"
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

const contractInvitationID = "abababab-abab-abab-abab-abababababab"

// gateInvitationStoreStub adds one pending student invitation for the caller
// to the circle stub, so the accept route reaches the profile gate.
type gateInvitationStoreStub struct {
	*circleStoreStub
	invitation rbac.CircleInvitation
}

func (s *gateInvitationStoreStub) WithinTransaction(ctx context.Context, fn func(rbac.Store) error) error {
	return fn(s)
}

func (s *gateInvitationStoreStub) LockInviter(context.Context, string) error { return nil }

func (s *gateInvitationStoreStub) ReplacePendingInvitation(context.Context, string, string, string, string) (rbac.CircleInvitation, error) {
	return s.invitation, nil
}

func (s *gateInvitationStoreStub) ListPendingCircleInvitations(context.Context, string) ([]rbac.CircleInvitation, error) {
	return []rbac.CircleInvitation{s.invitation}, nil
}

func (s *gateInvitationStoreStub) ListPendingUserInvitations(context.Context, string) ([]rbac.CircleInvitation, error) {
	return []rbac.CircleInvitation{s.invitation}, nil
}

func (s *gateInvitationStoreStub) FindInvitation(_ context.Context, invitationID string) (rbac.CircleInvitation, error) {
	if invitationID != s.invitation.ID {
		return rbac.CircleInvitation{}, rbac.ErrInvitationNotFound
	}
	return s.invitation, nil
}

func (s *gateInvitationStoreStub) LockInvitation(ctx context.Context, _, invitationID string) (rbac.CircleInvitation, error) {
	return s.FindInvitation(ctx, invitationID)
}

func (s *gateInvitationStoreStub) SetInvitationState(_ context.Context, _, state string) error {
	s.invitation.State = state
	return nil
}

func buildProfileGateRoutes(store rbac.Store) http.Handler {
	handler := rbac.NewHandler(rbac.NewService(store, nil))
	repo := &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), repo)
	mux := http.NewServeMux()
	mux.Handle("POST /circles", authMW.Require(http.HandlerFunc(handler.CreateCircle)))
	mux.Handle("POST /circles/join", authMW.Require(http.HandlerFunc(handler.JoinCircle)))
	mux.Handle("POST /circles/{circleId}/join", authMW.Require(http.HandlerFunc(handler.JoinPublicCircle)))
	mux.Handle("POST /circle-invitations/{invitationId}/accept", authMW.Require(http.HandlerFunc(handler.AcceptCircleInvitation)))
	return mux
}

// TestCircleProfileGateContract checks that every operation that makes the
// caller a circle member answers 403 ERR_PROFILE_INCOMPLETE until the profile
// and date of birth are complete, and succeeds once they are (ADR-040).
func TestCircleProfileGateContract(t *testing.T) {
	operations := []struct {
		name       string
		path       string
		body       string
		wantStatus int
	}{
		{name: "createCircle", path: "/circles", body: `{"name":"Gate Circle"}`, wantStatus: http.StatusCreated},
		{name: "joinCircle", path: "/circles/join", body: `{"invite_code":"HLQ-7X2K"}`, wantStatus: http.StatusOK},
		{name: "joinPublicCircle", path: "/circles/" + contractCircleID + "/join", wantStatus: http.StatusCreated},
		{name: "acceptCircleInvitation", path: "/circle-invitations/" + contractInvitationID + "/accept", wantStatus: http.StatusOK},
	}
	for _, op := range operations {
		for _, incomplete := range []bool{true, false} {
			name := op.name + "/complete"
			if incomplete {
				name = op.name + "/incomplete"
			}
			t.Run(name, func(t *testing.T) {
				circles := newCircleStoreStub()
				circles.circles[contractCircleID] = rbac.Circle{ID: contractCircleID, Name: "Circle", InviteCode: "HLQ-7X2K", CreatedAt: time.Now().UTC()}
				circles.members[contractCircleID] = map[string]string{contractTeacherAID: rbac.RoleTeacher}
				if incomplete {
					circles.incompleteProfiles = map[string]bool{testLocalUserID: true}
				}
				store := &gateInvitationStoreStub{circleStoreStub: circles, invitation: rbac.CircleInvitation{
					ID: contractInvitationID, CircleID: contractCircleID, InviterUserID: contractTeacherAID,
					RecipientUserID: testLocalUserID, Role: rbac.RoleStudent, State: "pending", CreatedAt: time.Now().UTC(),
				}}

				req := httptest.NewRequest(http.MethodPost, op.path, bytes.NewBufferString(op.body))
				req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
				req.Header.Set(httpconst.HeaderSessionID, testSessionID)
				req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
				rec := httptest.NewRecorder()
				buildProfileGateRoutes(store).ServeHTTP(rec, req)

				if !incomplete {
					if rec.Code != op.wantStatus {
						t.Fatalf("status: got %d want %d body=%s", rec.Code, op.wantStatus, rec.Body.String())
					}
					return
				}
				if rec.Code != http.StatusForbidden {
					t.Fatalf("status: got %d want 403 body=%s", rec.Code, rec.Body.String())
				}
				var env phttp.ErrorEnvelope
				if err := json.NewDecoder(rec.Body).Decode(&env); err != nil {
					t.Fatalf("decode error envelope: %v", err)
				}
				if env.Error.Code != httpconst.ErrorCodeProfileIncomplete {
					t.Fatalf("error code: got %q want %q", env.Error.Code, httpconst.ErrorCodeProfileIncomplete)
				}
				if _, joined := circles.members[contractCircleID][testLocalUserID]; joined {
					t.Fatal("caller became a member despite an incomplete profile")
				}
				if store.invitation.State != "pending" {
					t.Fatalf("invitation state: got %q want pending", store.invitation.State)
				}
			})
		}
	}
}
