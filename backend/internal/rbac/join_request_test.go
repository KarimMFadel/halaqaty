package rbac

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
)

// joinRequestStub keeps join requests in memory for service unit tests. The
// SQL, locks and notices are covered by join_request_integration_test.go.
type joinRequestStub struct {
	*stubStore
	requests        map[string]JoinRequest
	declinedAt      map[string]time.Time
	nextRequest     int
	requestedEvents int
	resolvedEvents  int
}

func newJoinRequestStub(policy string) *joinRequestStub {
	store := newStubStore()
	store.circles[unitCircleID] = Circle{ID: unitCircleID, Name: "Circle", TeacherID: unitTeacherAID, InviteCode: "HLQ-7X2K", MaxCapacity: 30, JoinPolicy: policy}
	store.members[unitCircleID] = map[string]string{unitTeacherAID: RoleTeacher, unitSupervisorID: RoleSupervisor}
	return &joinRequestStub{stubStore: store, requests: map[string]JoinRequest{}, declinedAt: map[string]time.Time{}}
}

func (s *joinRequestStub) WithinTransaction(_ context.Context, fn func(Store) error) error {
	return fn(s)
}

func (s *joinRequestStub) FindPendingJoinRequest(_ context.Context, circleID, requesterID string) (JoinRequest, bool, error) {
	for _, request := range s.requests {
		if request.CircleID == circleID && request.RequesterUserID == requesterID && request.State == JoinRequestPending {
			return request, true, nil
		}
	}
	return JoinRequest{}, false, nil
}

func (s *joinRequestStub) DeclinedRecently(_ context.Context, circleID, requesterID string) (bool, error) {
	at, ok := s.declinedAt[circleID+requesterID]
	return ok && time.Since(at) < 24*time.Hour, nil
}

func (s *joinRequestStub) InsertJoinRequest(_ context.Context, circleID, requesterID, source string) (JoinRequest, error) {
	s.nextRequest++
	request := JoinRequest{
		ID:       fmt.Sprintf("%08x-2222-4222-8222-222222222222", s.nextRequest),
		CircleID: circleID, RequesterUserID: requesterID, Source: source,
		State: JoinRequestPending, CreatedAt: time.Now().UTC(),
	}
	s.requests[request.ID] = request
	return request, nil
}

func (s *joinRequestStub) FindJoinRequest(_ context.Context, circleID, requestID string) (JoinRequest, error) {
	request, ok := s.requests[requestID]
	if !ok || request.CircleID != circleID {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	return request, nil
}

func (s *joinRequestStub) LockJoinRequest(ctx context.Context, circleID, requestID string) (JoinRequest, error) {
	return s.FindJoinRequest(ctx, circleID, requestID)
}

func (s *joinRequestStub) LockMyPendingJoinRequest(ctx context.Context, circleID, requesterID string) (JoinRequest, error) {
	request, found, _ := s.FindPendingJoinRequest(ctx, circleID, requesterID)
	if !found {
		return JoinRequest{}, ErrJoinRequestNotFound
	}
	return request, nil
}

func (s *joinRequestStub) ResolveJoinRequest(_ context.Context, requestID, state, _ string) (JoinRequest, error) {
	request, ok := s.requests[requestID]
	if !ok || request.State != JoinRequestPending {
		return JoinRequest{}, ErrJoinRequestConflict
	}
	now := time.Now().UTC()
	request.State, request.ResolvedAt = state, &now
	s.requests[requestID] = request
	if state == JoinRequestDeclined {
		s.declinedAt[request.CircleID+request.RequesterUserID] = now
	}
	return request, nil
}

func (s *joinRequestStub) ListPendingCircleJoinRequests(_ context.Context, circleID string) ([]JoinRequest, error) {
	list := []JoinRequest{}
	for _, request := range s.requests {
		if request.CircleID == circleID && request.State == JoinRequestPending {
			list = append(list, request)
		}
	}
	return list, nil
}

func (s *joinRequestStub) ListMyPendingJoinRequests(_ context.Context, requesterID string) ([]JoinRequest, error) {
	list := []JoinRequest{}
	for _, request := range s.requests {
		if request.RequesterUserID == requesterID && request.State == JoinRequestPending {
			list = append(list, request)
		}
	}
	return list, nil
}

func (s *joinRequestStub) ProjectJoinRequested(context.Context, JoinRequest) error {
	s.requestedEvents++
	return nil
}

func (s *joinRequestStub) ProjectJoinResolved(context.Context, JoinRequest) error {
	s.resolvedEvents++
	return nil
}

func TestJoin_ApprovalCircleRecordsRequestInsteadOfMembership(t *testing.T) {
	for name, join := range map[string]func(*Service) (JoinResult, error){
		"link": func(svc *Service) (JoinResult, error) {
			return svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
		},
		"discovery": func(svc *Service) (JoinResult, error) {
			return svc.JoinPublicCircle(context.Background(), unitStudentID, unitCircleID)
		},
	} {
		t.Run(name, func(t *testing.T) {
			store := newJoinRequestStub(JoinPolicyApproval)
			result, err := join(NewService(store, nil))
			if err != nil {
				t.Fatalf("join: %v", err)
			}
			if result.Request == nil || result.Request.State != JoinRequestPending || result.Request.Source != name {
				t.Fatalf("want a pending %s request, got %+v", name, result.Request)
			}
			if _, member := store.members[unitCircleID][unitStudentID]; member {
				t.Fatal("asking must not add a membership")
			}
			if store.requestedEvents != 1 {
				t.Fatalf("staff notices: got %d want 1", store.requestedEvents)
			}
		})
	}
}

func TestJoin_OpenCircleStillJoinsAtOnce(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyOpen)
	result, err := NewService(store, nil).JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if err != nil || result.Request != nil || result.ID != unitCircleID {
		t.Fatalf("open join: result=%+v err=%v", result, err)
	}
	if store.members[unitCircleID][unitStudentID] != RoleStudent {
		t.Fatal("open join must add the student")
	}
}

func TestJoin_AskingTwiceReturnsTheWaitingRequest(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyApproval)
	svc := NewService(store, nil)
	first, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if err != nil {
		t.Fatalf("first ask: %v", err)
	}
	second, err := svc.JoinPublicCircle(context.Background(), unitStudentID, unitCircleID)
	if err != nil || second.Request == nil || second.Request.ID != first.Request.ID {
		t.Fatalf("second ask: got %+v err=%v, want request %s", second.Request, err, first.Request.ID)
	}
	if store.requestedEvents != 1 {
		t.Fatalf("a repeated ask must not notify again, got %d notices", store.requestedEvents)
	}
}

func TestJoin_ApprovalStillRefusesWhatCouldNotBeAccepted(t *testing.T) {
	for name, tc := range map[string]struct {
		arrange func(*joinRequestStub)
		want    error
	}{
		"full": {func(s *joinRequestStub) {
			circle := s.circles[unitCircleID]
			circle.MaxCapacity = 2
			s.circles[unitCircleID] = circle
			s.members[unitCircleID]["77777777-7777-7777-7777-777777777771"] = RoleStudent
			s.members[unitCircleID]["77777777-7777-7777-7777-777777777772"] = RoleStudent
		}, ErrCircleFull},
		"ten circles": {func(s *joinRequestStub) { joinOtherCircles(s.stubStore, unitStudentID, maxActiveMemberships) }, ErrCircleLimit},
		"archived": {func(s *joinRequestStub) {
			c := s.circles[unitCircleID]
			c.IsArchived = true
			s.circles[unitCircleID] = c
		}, ErrCircleArchived},
		"member":             {func(s *joinRequestStub) { s.members[unitCircleID][unitStudentID] = RoleStudent }, ErrAlreadyMember},
		"incomplete profile": {func(s *joinRequestStub) { s.incompleteProfiles = map[string]bool{unitStudentID: true} }, ErrProfileIncomplete},
	} {
		t.Run(name, func(t *testing.T) {
			store := newJoinRequestStub(JoinPolicyApproval)
			tc.arrange(store)
			_, err := NewService(store, nil).JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
			if !errors.Is(err, tc.want) {
				t.Fatalf("got %v want %v", err, tc.want)
			}
			if len(store.requests) != 0 {
				t.Fatal("a refused join must not leave a request")
			}
		})
	}
}

func TestJoinRequest_AcceptAddsStudentAndNotifiesRequester(t *testing.T) {
	for _, actor := range []string{unitTeacherAID, unitSupervisorID} {
		store := newJoinRequestStub(JoinPolicyApproval)
		svc := NewService(store, nil)
		asked, _ := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
		accepted, err := svc.AcceptJoinRequest(context.Background(), actor, unitCircleID, asked.Request.ID)
		if err != nil || accepted.State != JoinRequestAccepted {
			t.Fatalf("accept by %s: %+v %v", actor, accepted, err)
		}
		if store.members[unitCircleID][unitStudentID] != RoleStudent {
			t.Fatal("accepting must add a student membership")
		}
		if store.resolvedEvents != 1 {
			t.Fatalf("requester notices: got %d want 1", store.resolvedEvents)
		}
		if _, err := svc.AcceptJoinRequest(context.Background(), actor, unitCircleID, asked.Request.ID); !errors.Is(err, ErrJoinRequestConflict) {
			t.Fatalf("second accept: got %v want ErrJoinRequestConflict", err)
		}
	}
}

func TestJoinRequest_OnlyStaffDecide(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyApproval)
	store.members[unitCircleID][unitTeacherBID] = RoleStudent
	svc := NewService(store, nil)
	asked, _ := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	for _, actor := range []string{unitTeacherBID, unitStudentID, unitCreatorID} {
		if _, err := svc.AcceptJoinRequest(context.Background(), actor, unitCircleID, asked.Request.ID); !errors.Is(err, ErrForbidden) {
			t.Errorf("accept by %s: got %v want ErrForbidden", actor, err)
		}
		if _, err := svc.DeclineJoinRequest(context.Background(), actor, unitCircleID, asked.Request.ID); !errors.Is(err, ErrForbidden) {
			t.Errorf("decline by %s: got %v want ErrForbidden", actor, err)
		}
		if _, err := svc.ListJoinRequests(context.Background(), actor, unitCircleID); !errors.Is(err, ErrForbidden) {
			t.Errorf("list by %s: got %v want ErrForbidden", actor, err)
		}
	}
	if _, member := store.members[unitCircleID][unitStudentID]; member {
		t.Fatal("a refused decision must not add the requester")
	}
}

func TestJoinRequest_AcceptKeepsRequestWhenCircleIsFull(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyApproval)
	svc := NewService(store, nil)
	asked, _ := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	circle := store.circles[unitCircleID]
	circle.MaxCapacity = 2
	store.circles[unitCircleID] = circle
	store.members[unitCircleID]["77777777-7777-7777-7777-777777777771"] = RoleStudent
	store.members[unitCircleID]["77777777-7777-7777-7777-777777777772"] = RoleStudent
	if _, err := svc.AcceptJoinRequest(context.Background(), unitTeacherAID, unitCircleID, asked.Request.ID); !errors.Is(err, ErrCircleFull) {
		t.Fatalf("accept into a full circle: got %v want ErrCircleFull", err)
	}
	if store.requests[asked.Request.ID].State != JoinRequestPending {
		t.Fatal("the request must stay pending when accepting is refused")
	}
}

func TestJoinRequest_DeclineThenAskAgainOnlyAfter24Hours(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyApproval)
	svc := NewService(store, nil)
	asked, _ := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if _, err := svc.DeclineJoinRequest(context.Background(), unitSupervisorID, unitCircleID, asked.Request.ID); err != nil {
		t.Fatalf("decline: %v", err)
	}
	if _, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K"); !errors.Is(err, ErrJoinRequestTooSoon) {
		t.Fatalf("asking again at once: got %v want ErrJoinRequestTooSoon", err)
	}
	store.declinedAt[unitCircleID+unitStudentID] = time.Now().Add(-25 * time.Hour)
	again, err := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if err != nil || again.Request == nil || again.Request.ID == asked.Request.ID {
		t.Fatalf("asking after 24 hours: %+v %v", again.Request, err)
	}
}

func TestJoinRequest_RequesterCancelsOwnRequestOnly(t *testing.T) {
	store := newJoinRequestStub(JoinPolicyApproval)
	svc := NewService(store, nil)
	asked, _ := svc.JoinCircle(context.Background(), unitStudentID, "HLQ-7X2K")
	if err := svc.CancelMyJoinRequest(context.Background(), unitCreatorID, unitCircleID); !errors.Is(err, ErrJoinRequestNotFound) {
		t.Fatalf("another person's cancel: got %v want ErrJoinRequestNotFound", err)
	}
	if err := svc.CancelMyJoinRequest(context.Background(), unitStudentID, unitCircleID); err != nil {
		t.Fatalf("cancel: %v", err)
	}
	if store.requests[asked.Request.ID].State != JoinRequestCancelled {
		t.Fatal("the request must be cancelled")
	}
	if store.resolvedEvents != 0 {
		t.Fatal("cancelling one's own request sends no notice")
	}
}

func TestUpdateCircle_SupervisorMayChangeOnlyTheJoinPolicy(t *testing.T) {
	approval, name := JoinPolicyApproval, "New name"
	for label, tc := range map[string]struct {
		actor string
		req   UpdateCircleRequest
		want  error
	}{
		"supervisor switches policy":    {unitSupervisorID, UpdateCircleRequest{JoinPolicy: &approval}, nil},
		"teacher switches policy":       {unitTeacherAID, UpdateCircleRequest{JoinPolicy: &approval}, nil},
		"supervisor renames":            {unitSupervisorID, UpdateCircleRequest{Name: &name}, ErrForbidden},
		"supervisor policy and name":    {unitSupervisorID, UpdateCircleRequest{JoinPolicy: &approval, Name: &name}, ErrForbidden},
		"supervisor clears description": {unitSupervisorID, UpdateCircleRequest{JoinPolicy: &approval, Description: NullableStringUpdate{Set: true}}, ErrForbidden},
		"student switches policy":       {unitStudentID, UpdateCircleRequest{JoinPolicy: &approval}, ErrForbidden},
	} {
		t.Run(label, func(t *testing.T) {
			store := newJoinRequestStub(JoinPolicyOpen)
			store.members[unitCircleID][unitStudentID] = RoleStudent
			updated, err := NewService(store, nil).UpdateCircle(context.Background(), tc.actor, unitCircleID, tc.req)
			if !errors.Is(err, tc.want) {
				t.Fatalf("got %v want %v", err, tc.want)
			}
			if tc.want == nil && updated.JoinPolicy != JoinPolicyApproval {
				t.Fatalf("join policy: got %q want approval", updated.JoinPolicy)
			}
		})
	}
}

func TestCircleSettings_JoinPolicyDefaultsToOpenAndIsValidated(t *testing.T) {
	store := newStubStore()
	created, err := NewService(store, nil).CreateCircle(context.Background(), unitCreatorID, CreateCircleRequest{Name: "Circle"})
	if err != nil || created.JoinPolicy != JoinPolicyOpen {
		t.Fatalf("default join policy: %q %v", created.JoinPolicy, err)
	}
	_, err = NewService(newStubStore(), nil).CreateCircle(context.Background(), unitCreatorID, CreateCircleRequest{Name: "Circle", JoinPolicy: "invite-only"})
	var validation *ValidationError
	if !errors.As(err, &validation) || validation.Fields["join_policy"] == "" {
		t.Fatalf("unknown policy on create: %v", err)
	}
	for _, bad := range []string{"", "closed"} {
		store := newJoinRequestStub(JoinPolicyApproval)
		policy := bad
		_, err := NewService(store, nil).UpdateCircle(context.Background(), unitTeacherAID, unitCircleID, UpdateCircleRequest{JoinPolicy: &policy})
		if !errors.As(err, &validation) || validation.Fields["join_policy"] == "" {
			t.Errorf("update to %q: %v", bad, err)
		}
	}
}

func TestJoinHandlers_AnswerAcceptedWithTheRequest(t *testing.T) {
	for name, tc := range map[string]struct {
		path, body string
		serve      func(*Handler, http.ResponseWriter, *http.Request)
	}{
		"link":      {"/circles/join", `{"invite_code":"HLQ-7X2K"}`, (*Handler).JoinCircle},
		"discovery": {"/circles/" + unitCircleID + "/join", ``, (*Handler).JoinPublicCircle},
	} {
		t.Run(name, func(t *testing.T) {
			handler := NewHandler(NewService(newJoinRequestStub(JoinPolicyApproval), nil))
			req := httptest.NewRequest(http.MethodPost, tc.path, strings.NewReader(tc.body))
			req.Header.Set("Content-Type", "application/json")
			req.SetPathValue("circleId", unitCircleID)
			req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: unitStudentID}))
			rec := httptest.NewRecorder()
			tc.serve(handler, rec, req)
			if rec.Code != http.StatusAccepted || !strings.Contains(rec.Body.String(), `"state":"pending"`) || strings.Contains(rec.Body.String(), "invite_code") {
				t.Fatalf("status=%d body=%s", rec.Code, rec.Body.String())
			}
		})
	}
}

func TestJoinHandlers_TooSoonHasItsOwnCode(t *testing.T) {
	rec := httptest.NewRecorder()
	writeServiceError(rec, fmt.Errorf("join circle: %w", ErrJoinRequestTooSoon))
	if rec.Code != http.StatusConflict || !strings.Contains(rec.Body.String(), "ERR_JOIN_REQUEST_TOO_SOON") {
		t.Fatalf("status=%d body=%s", rec.Code, rec.Body.String())
	}
}
