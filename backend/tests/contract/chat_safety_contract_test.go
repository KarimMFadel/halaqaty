//go:build contract

package contract

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

type safetyServiceStub struct {
	err           error
	reportedMsg   uuid.UUID
	reportedUser  uuid.UUID
	reason        chat.ReportReason
	note          string
	blocked       uuid.UUID
	unblocked     uuid.UUID
	blockList     []chat.BlockedPerson
	reportedCalls int
}

func (s *safetyServiceStub) ReportMessage(_ context.Context, _, messageID uuid.UUID, reason chat.ReportReason, note string) error {
	s.reportedCalls++
	s.reportedMsg, s.reason, s.note = messageID, reason, note
	return s.err
}

func (s *safetyServiceStub) ReportPerson(_ context.Context, _, personID uuid.UUID, reason chat.ReportReason, note string) error {
	s.reportedCalls++
	s.reportedUser, s.reason, s.note = personID, reason, note
	return s.err
}

func (s *safetyServiceStub) Block(_ context.Context, _, blockedID uuid.UUID) error {
	s.blocked = blockedID
	return s.err
}

func (s *safetyServiceStub) Unblock(_ context.Context, _, blockedID uuid.UUID) error {
	s.unblocked = blockedID
	return s.err
}

func (s *safetyServiceStub) ListBlocks(context.Context, uuid.UUID) ([]chat.BlockedPerson, error) {
	return s.blockList, s.err
}

func safetyRouter(service chat.ChatSafetyService) http.Handler {
	authMW := middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID})
	return api.NewRouter(api.MiddlewareSet{Auth: authMW, ChatSafetyHandler: chat.NewSafetyHandler(service)}).Handler()
}

func safetyRequest(method, path, body string, authed bool) *http.Request {
	req := httptest.NewRequest(method, path, strings.NewReader(body))
	if authed {
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	}
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	return req
}

func TestChatSafetyContract_RoutesMatchOpenAPI(t *testing.T) {
	document := strings.ReplaceAll(readChatOpenAPI(t, "../../../docs/contracts/openapi.yaml"), "\r\n", "\n")
	operations := parseChatOpenAPIOperations(document)
	for operationID, route := range map[string]string{
		"createChatReport": api.RouteChatReportCreate,
		"listBlockedUsers": api.RouteUserBlocksGet,
		"blockUser":        api.RouteUserBlockPut,
		"unblockUser":      api.RouteUserBlockDelete,
	} {
		if _, ok := operations[operationID]; !ok {
			t.Errorf("%s is missing from the OpenAPI contract", operationID)
			continue
		}
		method, path, _ := strings.Cut(route, " ")
		path = strings.TrimPrefix(path, "/api/v1")
		pathAt := strings.Index(document, "\n  "+path+":\n")
		operationAt := strings.Index(document, "\n    "+strings.ToLower(method)+":\n      operationId: "+operationID+"\n")
		if pathAt < 0 || operationAt < pathAt {
			t.Errorf("%s route %q does not match the contract", operationID, route)
		}
	}
	for _, operationID := range []string{"createChatReport", "blockUser"} {
		if !operations[operationID].responses["404"] || !operations[operationID].responses["204"] {
			t.Errorf("%s must declare 204 and 404", operationID)
		}
	}
}

func TestChatSafetyContract_ReportShapes(t *testing.T) {
	messageID, personID := uuid.New(), uuid.New()
	cases := []struct {
		name   string
		body   string
		status int
		field  string
	}{
		{"message report", `{"message_id":"` + messageID.String() + `","reason":"harassment","note":"يسب"}`, http.StatusNoContent, ""},
		{"person report", `{"user_id":"` + personID.String() + `","reason":"spam"}`, http.StatusNoContent, ""},
		{"both targets", `{"message_id":"` + messageID.String() + `","user_id":"` + personID.String() + `","reason":"spam"}`, http.StatusUnprocessableEntity, "message_id"},
		{"no target", `{"reason":"spam"}`, http.StatusUnprocessableEntity, "message_id"},
		{"unknown reason", `{"user_id":"` + personID.String() + `","reason":"rude"}`, http.StatusUnprocessableEntity, "reason"},
		{"long note", `{"user_id":"` + personID.String() + `","reason":"other","note":"` + strings.Repeat("ب", 301) + `"}`, http.StatusUnprocessableEntity, "note"},
		{"bad message id", `{"message_id":"nope","reason":"spam"}`, http.StatusUnprocessableEntity, "message_id"},
		{"self", `{"user_id":"` + testLocalUserID + `","reason":"spam"}`, http.StatusUnprocessableEntity, "user_id"},
		{"unknown field", `{"user_id":"` + personID.String() + `","reason":"spam","content":"copy"}`, http.StatusBadRequest, ""},
	}
	for _, tt := range cases {
		t.Run(tt.name, func(t *testing.T) {
			service := &safetyServiceStub{}
			rec := httptest.NewRecorder()
			safetyRouter(service).ServeHTTP(rec, safetyRequest(http.MethodPost, "/api/v1/reports", tt.body, true))
			if rec.Code != tt.status {
				t.Fatalf("status = %d, want %d; body=%s", rec.Code, tt.status, rec.Body.String())
			}
			if tt.field != "" && !strings.Contains(rec.Body.String(), `"`+tt.field+`"`) {
				t.Fatalf("error does not name %s: %s", tt.field, rec.Body.String())
			}
			if tt.status != http.StatusNoContent && service.reportedCalls != 0 {
				t.Fatal("a rejected request reached the service")
			}
		})
	}

	service := &safetyServiceStub{err: chat.ErrSafetyTargetNotFound}
	rec := httptest.NewRecorder()
	safetyRouter(service).ServeHTTP(rec, safetyRequest(http.MethodPost, "/api/v1/reports", `{"message_id":"`+messageID.String()+`","reason":"spam"}`, true))
	if rec.Code != http.StatusNotFound || strings.Contains(rec.Body.String(), messageID.String()) {
		t.Fatalf("invisible target = %d %s, want a 404 naming nothing", rec.Code, rec.Body.String())
	}
	rec = httptest.NewRecorder()
	safetyRouter(&safetyServiceStub{}).ServeHTTP(rec, safetyRequest(http.MethodPost, "/api/v1/reports", `{"user_id":"`+personID.String()+`","reason":"spam"}`, false))
	if rec.Code != http.StatusUnauthorized {
		t.Fatalf("unauthenticated report = %d, want 401", rec.Code)
	}
}

func TestChatSafetyContract_BlockListBlockUnblock(t *testing.T) {
	personID := uuid.New()
	name := "Bilal"
	blockedAt := time.Date(2026, 12, 23, 9, 0, 0, 0, time.UTC)
	service := &safetyServiceStub{blockList: []chat.BlockedPerson{{UserID: personID, DisplayName: &name, BlockedAt: blockedAt}, {UserID: uuid.New(), BlockedAt: blockedAt}}}
	handler := safetyRouter(service)

	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, safetyRequest(http.MethodPut, "/api/v1/users/me/blocks/"+personID.String(), "", true))
	if rec.Code != http.StatusNoContent || service.blocked != personID {
		t.Fatalf("block = %d, blocked=%s", rec.Code, service.blocked)
	}
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, safetyRequest(http.MethodDelete, "/api/v1/users/me/blocks/"+personID.String(), "", true))
	if rec.Code != http.StatusNoContent || service.unblocked != personID {
		t.Fatalf("unblock = %d, unblocked=%s", rec.Code, service.unblocked)
	}
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, safetyRequest(http.MethodPut, "/api/v1/users/me/blocks/"+testLocalUserID, "", true))
	if rec.Code != http.StatusUnprocessableEntity {
		t.Fatalf("self block = %d, want 422", rec.Code)
	}

	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, safetyRequest(http.MethodGet, "/api/v1/users/me/blocks", "", true))
	if rec.Code != http.StatusOK {
		t.Fatalf("list = %d %s", rec.Code, rec.Body.String())
	}
	var list struct {
		Data []map[string]any `json:"data"`
	}
	if err := json.Unmarshal(rec.Body.Bytes(), &list); err != nil || len(list.Data) != 2 {
		t.Fatalf("list body = %s, err=%v", rec.Body.String(), err)
	}
	if list.Data[0]["user_id"] != personID.String() || list.Data[0]["display_name"] != name || list.Data[0]["blocked_at"] != "2026-12-23T09:00:00Z" {
		t.Fatalf("first entry = %v", list.Data[0])
	}
	if value, present := list.Data[1]["display_name"]; !present || value != nil {
		t.Fatalf("an erased person's name must be null, got %v (present=%t)", value, present)
	}

	notFound := safetyRouter(&safetyServiceStub{err: chat.ErrSafetyTargetNotFound})
	rec = httptest.NewRecorder()
	notFound.ServeHTTP(rec, safetyRequest(http.MethodPut, "/api/v1/users/me/blocks/"+personID.String(), "", true))
	if rec.Code != http.StatusNotFound {
		t.Fatalf("unreachable block = %d, want 404", rec.Code)
	}
}
