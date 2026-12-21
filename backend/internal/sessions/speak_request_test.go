package sessions

import (
	"context"
	"errors"
	"testing"
	"time"
)

type sentSpeakRequest struct {
	sessionID, userID string
	payload           map[string]any
}

// newSpeakRequestFixture returns an active session with a teacher, supervisor,
// and student present, plus a controllable clock and the recorded deliveries.
func newSpeakRequestFixture(t *testing.T) (*Service, string, *time.Time, *[]sentSpeakRequest) {
	t.Helper()
	svc, _, _, roles := newUS1Service()
	roles.roles[us1CircleID] = map[string]string{us1Teacher: roleTeacher, us1Super: roleSupervisor, us1Student: roleStudent}
	ctx := context.Background()
	created, err := svc.CreateAdHocSession(ctx, us1Teacher, us1CircleID)
	if err != nil {
		t.Fatal(err)
	}
	if _, _, err := svc.StartSession(ctx, us1Teacher, created.ID); err != nil {
		t.Fatal(err)
	}
	for _, userID := range []string{us1Super, us1Student} {
		if _, _, err := svc.JoinSession(ctx, userID, created.ID); err != nil {
			t.Fatal(err)
		}
	}
	now := time.Date(2026, 12, 19, 18, 0, 0, 0, time.UTC)
	sent := &[]sentSpeakRequest{}
	svc.speakRequests.now = func() time.Time { return now }
	svc.SetSpeakRequestNotifier(func(_ context.Context, sessionID, userID string, payload map[string]any) error {
		*sent = append(*sent, sentSpeakRequest{sessionID, userID, payload})
		return nil
	})
	return svc, created.ID, &now, sent
}

func TestRequestToSpeak_ManagerAsksPresentParticipant(t *testing.T) {
	for actor, role := range map[string]string{us1Teacher: roleTeacher, us1Super: roleSupervisor} {
		t.Run(role, func(t *testing.T) {
			svc, sessionID, _, sent := newSpeakRequestFixture(t)
			if err := svc.RequestToSpeak(context.Background(), actor, sessionID, us1Student); err != nil {
				t.Fatalf("RequestToSpeak: %v", err)
			}
			if len(*sent) != 1 {
				t.Fatalf("deliveries = %d, want 1", len(*sent))
			}
			got := (*sent)[0]
			if got.sessionID != sessionID || got.userID != us1Student {
				t.Fatalf("delivery = %+v, want the asked student only", got)
			}
			if got.payload["type"] != sessionEventSpeakRequested || got.payload["event_id"] == "" {
				t.Fatalf("envelope = %v", got.payload)
			}
			body := got.payload["payload"].(map[string]any)
			if body["session_id"] != sessionID || body["requested_by_role"] != role || body["expires_at"] != "2026-12-19T18:00:20Z" {
				t.Fatalf("payload = %v", body)
			}
		})
	}
}

func TestRequestToSpeak_RejectsWithoutDelivery(t *testing.T) {
	tests := []struct {
		name, actor, target string
		end                 bool
		want                error
	}{
		{"student asks", us1Student, us1Teacher, false, ErrModeratorRoleRequired},
		{"outsider asks", "outsider", us1Student, false, ErrNotCircleMember},
		{"asks self", us1Teacher, us1Teacher, false, ErrSpeakRequestSelf},
		{"target absent", us1Teacher, "absent-user", false, ErrSessionNotFound},
		{"session ended", us1Teacher, us1Student, true, ErrSessionAlreadyEnded},
	}
	for _, tt := range tests {
		t.Run(tt.name, func(t *testing.T) {
			svc, sessionID, _, sent := newSpeakRequestFixture(t)
			if tt.end {
				if _, err := svc.EndSession(context.Background(), us1Teacher, sessionID, EndReasonManual); err != nil {
					t.Fatal(err)
				}
			}
			if err := svc.RequestToSpeak(context.Background(), tt.actor, sessionID, tt.target); !errors.Is(err, tt.want) {
				t.Fatalf("error = %v, want %v", err, tt.want)
			}
			if len(*sent) != 0 {
				t.Fatalf("deliveries = %v, want none", *sent)
			}
		})
	}
}

func TestRequestToSpeak_LimitsRepeatsPerTargetAcrossManagers(t *testing.T) {
	svc, sessionID, now, sent := newSpeakRequestFixture(t)
	ctx := context.Background()
	if err := svc.RequestToSpeak(ctx, us1Teacher, sessionID, us1Student); err != nil {
		t.Fatal(err)
	}
	*now = now.Add(speakRequestInterval - time.Second)
	if err := svc.RequestToSpeak(ctx, us1Super, sessionID, us1Student); !errors.Is(err, ErrSpeakRequestLimited) {
		t.Fatalf("repeat error = %v, want ErrSpeakRequestLimited", err)
	}
	if err := svc.RequestToSpeak(ctx, us1Teacher, sessionID, us1Super); err != nil {
		t.Fatalf("another participant must not be limited: %v", err)
	}
	*now = now.Add(time.Second)
	if err := svc.RequestToSpeak(ctx, us1Super, sessionID, us1Student); err != nil {
		t.Fatalf("after the interval: %v", err)
	}
	if len(*sent) != 3 {
		t.Fatalf("deliveries = %d, want 3", len(*sent))
	}
}

func TestRequestToSpeak_FailedDeliveryCanBeRetried(t *testing.T) {
	svc, sessionID, _, _ := newSpeakRequestFixture(t)
	failure := errors.New("hub unavailable")
	svc.SetSpeakRequestNotifier(func(context.Context, string, string, map[string]any) error { return failure })
	for attempt := 1; attempt <= 2; attempt++ {
		if err := svc.RequestToSpeak(context.Background(), us1Teacher, sessionID, us1Student); !errors.Is(err, failure) {
			t.Fatalf("attempt %d error = %v, want the delivery failure", attempt, err)
		}
	}
}

func TestRequestToSpeak_FormerCircleMemberIsNotAsked(t *testing.T) {
	svc, sessionID, _, sent := newSpeakRequestFixture(t)
	delete(svc.roles.(*fakeRoles).roles[us1CircleID], us1Student)

	if err := svc.RequestToSpeak(context.Background(), us1Teacher, sessionID, us1Student); !errors.Is(err, ErrSessionNotFound) {
		t.Fatalf("error = %v, want ErrSessionNotFound", err)
	}
	if len(*sent) != 0 {
		t.Fatalf("deliveries = %v, want none", *sent)
	}
}

func TestRequestToSpeak_ConcurrentRequestsSendOnce(t *testing.T) {
	svc, sessionID, _, sent := newSpeakRequestFixture(t)
	const callers = 10
	results := make(chan error, callers)
	for range callers {
		go func() { results <- svc.RequestToSpeak(context.Background(), us1Teacher, sessionID, us1Student) }()
	}
	limited := 0
	for range callers {
		if err := <-results; errors.Is(err, ErrSpeakRequestLimited) {
			limited++
		} else if err != nil {
			t.Fatal(err)
		}
	}
	if limited != callers-1 || len(*sent) != 1 {
		t.Fatalf("limited = %d, deliveries = %d; want %d and 1", limited, len(*sent), callers-1)
	}
}
