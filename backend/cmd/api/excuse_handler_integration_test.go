//go:build integration

package main

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

// Submitting through the production wiring must store the request and signal
// its notice to the teacher.
func TestExcuseHandler_ProductionWiringSignalsTheTeacher(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student := f.User("Teacher"), f.User("Student")
	circle := f.Circle("Home", teacher)
	f.Join(circle, student, "student")
	session := f.Session(circle, time.Now().Add(-time.Hour))
	f.Exec(`INSERT INTO session_attendance (session_id, user_id, roster_source, base_status, effective_status, finalized_at)
		VALUES ($1::uuid, $2::uuid, 'start_snapshot', 'absent', 'absent', NOW())`, session, student)

	notices := notifications.NewRepository(f.Pool)
	probe := testsupport.StartCreationSignalProbe(t, f.Pool, notices)
	router := NewRouter(MiddlewareSet{
		Auth:          middleware.NewAuthMiddleware(authenticatedRouteVerifier{}, auth.NewSessionService(time.Hour), actorSessionRepo{env: &queueAuditEnv{actorID: student}}),
		ExcuseHandler: newExcuseHandler(attendance.NewExcuseRepository(f.Pool), notices),
	}).Handler()

	req := httptest.NewRequest(http.MethodPost, "/api/v1/circles/"+circle+"/excuse-requests",
		strings.NewReader(`{"target":{"session_id":"`+session+`"},"reason":"I was ill"}`))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer test-token")
	req.Header.Set(httpconst.HeaderSessionID, "session-1")
	rec := httptest.NewRecorder()
	router.ServeHTTP(rec, req)
	if rec.Code != http.StatusCreated {
		t.Fatalf("submit: status %d, want 201: %s", rec.Code, rec.Body.String())
	}
	if recipient, _ := probe.Next(t); recipient != teacher {
		t.Fatalf("signalled %s, want the teacher %s", recipient, teacher)
	}
}
