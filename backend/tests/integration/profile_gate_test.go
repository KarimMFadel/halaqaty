//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
)

// completeTestProfile marks a fixture user's profile as finished with a date
// of birth, as PUT /auth/me does on first completion. Circles refuse anyone
// else (ADR-040).
func completeTestProfile(t *testing.T, pool *pgxpool.Pool, userID string) {
	t.Helper()
	if _, err := pool.Exec(context.Background(), `
INSERT INTO profiles (user_id, completed_at, birth_year)
VALUES ($1::uuid, NOW(), 1990)
ON CONFLICT (user_id) DO UPDATE SET completed_at = COALESCE(profiles.completed_at, NOW()), birth_year = COALESCE(profiles.birth_year, 1990)
`, userID); err != nil {
		t.Fatalf("complete test profile for %s: %v", userID, err)
	}
}

// TestProfileGate_RefusesCircleEntryUntilProfileComplete runs the real
// repository and HTTP chain: a person without a finished profile and date of
// birth cannot create, join or accept a place in a circle, and can once the
// profile is completed through the profile service.
func TestProfileGate_RefusesCircleEntryUntilProfileComplete(t *testing.T) {
	env := setupCircleRoleEnv(t)
	ctx := context.Background()
	newcomer := env.userIDs["outsider"]
	if _, err := env.pool.Exec(ctx, `UPDATE profiles SET completed_at = NULL, birth_year = NULL WHERE user_id = $1::uuid`, newcomer); err != nil {
		t.Fatalf("reset newcomer profile: %v", err)
	}

	public := env.createCircle(t, "creator", `{"name":"Gate Public Circle"}`)
	invitation, err := env.svc.CreateCircleInvitation(ctx, env.userIDs["creator"], public.ID, rbac.CreateCircleInvitationRequest{
		RecipientUserID: newcomer, Role: rbac.RoleStudent,
	})
	if err != nil {
		t.Fatalf("invite newcomer: %v", err)
	}

	refused := []struct {
		name string
		path string
		body string
	}{
		{name: "create", path: "/circles", body: `{"name":"Newcomer Circle"}`},
		{name: "join by code", path: "/circles/join", body: `{"invite_code":"` + public.InviteCode + `"}`},
		{name: "join public", path: "/circles/" + public.ID + "/join"},
		{name: "accept invitation", path: "/circle-invitations/" + invitation.ID + "/accept"},
	}
	for _, tc := range refused {
		resp := env.joinCircle(t, "outsider", tc.path, tc.body)
		if resp.Code != http.StatusForbidden {
			t.Fatalf("%s: got %d want 403 body=%s", tc.name, resp.Code, resp.Body.String())
		}
		var envelope phttp.ErrorEnvelope
		if err := json.Unmarshal(resp.Body.Bytes(), &envelope); err != nil {
			t.Fatalf("%s: decode error: %v", tc.name, err)
		}
		if envelope.Error.Code != httpconst.ErrorCodeProfileIncomplete {
			t.Fatalf("%s: code %q want %q", tc.name, envelope.Error.Code, httpconst.ErrorCodeProfileIncomplete)
		}
	}
	if got := env.count(t, `SELECT COUNT(*) FROM circle_members WHERE user_id = $1::uuid`, newcomer); got != 0 {
		t.Fatalf("newcomer memberships: got %d want 0", got)
	}
	if got := env.count(t, `SELECT COUNT(*) FROM circles WHERE name = 'Newcomer Circle'`); got != 0 {
		t.Fatalf("newcomer circles: got %d want 0", got)
	}

	// A date of birth alone, without first completion, is not enough: the
	// profile must be completed through the profile form.
	if _, err := env.pool.Exec(ctx, `UPDATE profiles SET birth_year = 1990 WHERE user_id = $1::uuid`, newcomer); err != nil {
		t.Fatalf("set birth year only: %v", err)
	}
	if _, err := env.svc.AcceptCircleInvitation(ctx, newcomer, invitation.ID); !errors.Is(err, rbac.ErrProfileIncomplete) {
		t.Fatalf("accept with birth year only: got %v want %v", err, rbac.ErrProfileIncomplete)
	}

	fullName, country, birthDate := "Newcomer Person", "EG", "1995-06-01"
	if _, err := profile.NewService(profile.NewRepository(env.pool)).UpdateMe(ctx, newcomer, profile.UpdateProfileRequest{
		FullName: &fullName, Country: &country, BirthDate: &birthDate,
	}); err != nil {
		t.Fatalf("complete profile: %v", err)
	}
	if _, err := env.svc.AcceptCircleInvitation(ctx, newcomer, invitation.ID); err != nil {
		t.Fatalf("accept after completion: %v", err)
	}
	if resp := env.joinCircle(t, "outsider", "/circles", `{"name":"Newcomer Circle"}`); resp.Code != http.StatusCreated {
		t.Fatalf("create after completion: got %d body=%s", resp.Code, resp.Body.String())
	}
}
