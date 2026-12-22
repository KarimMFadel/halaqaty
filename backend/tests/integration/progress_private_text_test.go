//go:build integration

package integration

import (
	"context"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// sentTexts records what left the backend without a later access check.
type sentTexts struct {
	pushes, liveEvents []string
}

func (s *sentTexts) Send(_ context.Context, message notifications.PushMessage) error {
	s.pushes = append(s.pushes, fmt.Sprintf("%+v", message))
	return nil
}

// live records one live event. A join announces the person's name to the
// session (docs/contracts/ws_events.md), delivered only to people the hub
// still lets into it, who see the same name in the participant list; that
// one field is set aside so the search covers everything else.
func (s *sentTexts) live(payload map[string]any) error {
	if payload["type"] == "session.participant_joined" {
		if inner, ok := payload["payload"].(map[string]any); ok {
			trimmed := make(map[string]any, len(inner))
			for k, v := range inner {
				if k != "display_name" {
					trimmed[k] = v
				}
			}
			payload = map[string]any{"type": payload["type"], "event_id": payload["event_id"], "payload": trimmed}
		}
	}
	encoded, err := json.Marshal(payload)
	s.liveEvents = append(s.liveEvents, string(encoded))
	return err
}

// Names, grades, notes, assessments, and reasons appear only in responses to
// people who may read them (plan.md, "Security and privacy"; F-008 spec,
// "Notification content"). This runs each F-007 flow with marked text, then
// refuses and breaks it, and searches everything that is not such a response.
func TestPrivateText_StaysOutOfLogsNotificationsPushesAndErrors(t *testing.T) {
	ctx := context.Background()
	a := newExcuseAPI(t)
	notices, sent := notifications.NewRepository(a.Pool), &sentTexts{}
	a.sessions.SetNotificationRepository(notices)
	a.live.SetSpeakRequestNotifier(func(_ context.Context, _, _ string, payload map[string]any) error { return sent.live(payload) })
	a.live.SetSessionEventNotifier(func(_ context.Context, _, _ string, payload map[string]any) error { return sent.live(payload) })
	a.Exec(`UPDATE profiles SET display_name = 'NAME-CANARY', full_name = 'NAME-CANARY'`)
	a.Exec(`INSERT INTO device_tokens (user_id, token, platform) SELECT id, 'device-' || id, 'android' FROM users`)

	// Default quiet hours would hold back every push at night.
	a.Exec(`INSERT INTO notification_preferences (user_id, enabled, quiet_hours_start, quiet_hours_end) SELECT id, FALSE, '22:00', '07:00' FROM users`)

	// A live session: a request to speak, a graded recitation, a correction, the end.
	session := a.startAdHoc()
	a.join(session, a.student)
	succeed := func(step string, err error) {
		t.Helper()
		if err != nil {
			t.Fatalf("%s: %v", step, err)
		}
	}
	succeed("ask to speak", a.live.RequestToSpeak(ctx, a.teacher, session, a.student))
	turns := &completionFixture{pool: a.Pool, repo: queue.NewQueueRepository(a.Pool), teacher: a.teacher, students: []string{a.student}, session: session}
	_, entry := turns.activeRecitingEntry(t, a.student, true)
	grading := queue.NewTurnServiceWithAudit(turns.repo, queue.NewLogAuditSink(logging.NewAuditLogger(nil)))
	firstGrade, newGrade, firstNote, newNote := queue.GradeNeedsReview, queue.GradeAcceptable, "NOTE-CANARY", "NEW-NOTE-CANARY"
	entry, err := grading.Complete(ctx, entry.ID, entry.Version, a.teacher, &firstGrade, &firstNote, nil)
	succeed("grade", err)
	_, err = grading.Correct(ctx, entry.ID, entry.Version, a.teacher, &newGrade, &newNote)
	succeed("correct the grade", err)
	projector := queue.NewRealtimeOutboxProjector(turns.repo, realtime.NewHub(nil, nil), notices)
	succeed("deliver queue events", queue.NewOutboxDispatcher(turns.repo, projector, nil, nil, nil, nil).DispatchDue(ctx, 50))
	_, err = a.live.EndSession(ctx, a.teacher, session, sessions.EndReasonManual)
	succeed("end", err)

	// The absent classmate's excuse, its decision, a direct correction, an assessment.
	target := sessionTarget(session)
	request := a.decode(a.trySubmit(a.classmate, target, "REASON-CANARY"), http.StatusCreated)
	request = a.decide(request, "approved")
	correction := "/sessions/" + session + "/attendance/" + a.classmate
	a.expect(a.send(a.teacher, http.MethodPatch, correction, map[string]any{"status": "late", "reason": "CORRECTION-CANARY"}), http.StatusOK)
	assessment := assessmentCall{a.teacher, a.circle, a.student, "1", "needs_revision", "assessment"}
	decodeAssessment(t, a.assess(assessment))

	var errorBodies []string
	refused := func(want int, rec *httptest.ResponseRecorder) {
		t.Helper()
		a.expect(rec, want)
		errorBodies = append(errorBodies, rec.Body.String())
	}
	stranger := a.User("NAME-CANARY")
	tooLong := strings.Repeat("REASON-CANARY", 100)
	refused(http.StatusConflict, a.trySubmit(a.classmate, target, "OTHER-REASON-CANARY"))
	refused(http.StatusUnprocessableEntity, a.trySubmit(a.student, target, tooLong))
	refused(http.StatusForbidden, a.trySubmit(stranger, target, "REASON-CANARY"))
	refused(http.StatusConflict, a.tryEdit(a.classmate, request.ID, "REASON-CANARY", request.Version))
	refused(http.StatusNotFound, a.get(stranger, "/excuse-requests/"+request.ID))
	refused(http.StatusUnprocessableEntity, a.tryDecide(a.teacher, request.ID, "DECISION-CANARY", request.Version))
	refused(http.StatusUnprocessableEntity, a.send(a.teacher, http.MethodPatch, correction, map[string]any{"status": "STATUS-CANARY", "reason": "CORRECTION-CANARY"}))
	refused(http.StatusForbidden, a.send(a.classmate, http.MethodPatch, correction, map[string]any{"status": "late", "reason": "CORRECTION-CANARY"}))
	refused(http.StatusBadRequest, a.send(a.teacher, http.MethodPatch, correction, `{"REASON-CANARY":1}`))
	refused(http.StatusForbidden, a.get(stranger, "/circles/"+a.circle+"/progress/"+a.student))

	// PostgreSQL describes the whole refused row, so an unexpected failure must
	// not pass that description on.
	a.Exec(`ALTER TABLE attendance_excuse_requests ADD CHECK (false) NOT VALID`)
	a.Exec(`ALTER TABLE attendance_corrections ADD CHECK (false) NOT VALID`)
	a.Exec(`ALTER TABLE surah_assessments ADD CHECK (false) NOT VALID`)
	refused(http.StatusInternalServerError, a.trySubmit(a.student, target, "REASON-CANARY"))
	refused(http.StatusInternalServerError, a.send(a.teacher, http.MethodPatch, correction, map[string]any{"status": "absent", "reason": "CORRECTION-CANARY"}))
	assessment.key = "broken"
	refused(http.StatusInternalServerError, a.assess(assessment))

	succeed("push", notifications.NewDispatcher(notices, sent, auth.NewSessionRepository(a.Pool), nil, nil, nil).DispatchDue(ctx, 100))
	var rows string
	succeed("read notifications", a.Pool.QueryRow(ctx, `SELECT string_agg(n::text, E'\n') FROM notifications n`).Scan(&rows))

	places := map[string]string{
		"logs": a.logs.String(), "notification rows": rows, "error bodies": strings.Join(errorBodies, "\n"),
		"pushes": strings.Join(sent.pushes, "\n"), "live events": strings.Join(sent.liveEvents, "\n"),
	}
	for place, text := range places {
		for _, private := range []string{"CANARY", string(firstGrade), string(newGrade), assessment.outcome} {
			if strings.Contains(text, private) {
				t.Errorf("%s hold %q:\n%s", place, private, text)
			}
		}
	}

	// The search proves nothing about a flow that left no trace.
	for place, traces := range map[string][]string{
		"pushes":      {"session_started", "session_ended", "grade_posted", "excuse_requested", "excuse_decided"},
		"live events": {"session.speak_requested", "session.ended"},
		"logs":        {logging.ActionQueueGradeCorrection, "excuse request failed", "progress request failed"},
	} {
		for _, trace := range traces {
			if !strings.Contains(places[place], trace) {
				t.Errorf("%s hold no %s, so it was not checked", place, trace)
			}
		}
	}
}
