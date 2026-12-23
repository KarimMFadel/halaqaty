package profile

import (
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
)

func termsRequest(body string, principal bool) *http.Request {
	req := httptest.NewRequest(http.MethodPut, "/auth/me/terms", strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	if principal {
		req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: handlerTestUserID}))
	}
	return req
}

func termsHandler(store *termsStoreStub) *Handler {
	svc := NewService(&stubStore{})
	svc.SetTermsStore(store)
	return NewHandler(svc)
}

// PUT /auth/me/terms (OQ-078).
func TestHandler_AcceptTerms(t *testing.T) {
	cases := []struct {
		name       string
		handler    *Handler
		body       string
		principal  bool
		wantStatus int
		wantCode   string
		wantStored int
	}{
		{name: "current version is stored", handler: termsHandler(&termsStoreStub{changed: true}), body: `{"version":"` + CurrentTermsVersion + `"}`, principal: true, wantStatus: http.StatusNoContent, wantStored: 1},
		{name: "repeat answers the same", handler: termsHandler(&termsStoreStub{}), body: `{"version":"` + CurrentTermsVersion + `"}`, principal: true, wantStatus: http.StatusNoContent, wantStored: 1},
		{name: "another version is refused", handler: termsHandler(&termsStoreStub{changed: true}), body: `{"version":"2020-01-01"}`, principal: true, wantStatus: http.StatusUnprocessableEntity, wantCode: httpconst.ErrorCodeTermsVersionUnknown},
		{name: "a missing version is refused", handler: termsHandler(&termsStoreStub{changed: true}), body: `{}`, principal: true, wantStatus: http.StatusUnprocessableEntity, wantCode: httpconst.ErrorCodeTermsVersionUnknown},
		{name: "a malformed body is refused", handler: termsHandler(&termsStoreStub{changed: true}), body: `{"version":`, principal: true, wantStatus: http.StatusBadRequest},
		{name: "no principal", handler: termsHandler(&termsStoreStub{changed: true}), body: `{"version":"` + CurrentTermsVersion + `"}`, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized},
		{name: "a closed account", handler: termsHandler(&termsStoreStub{err: auth.ErrUserNotFound}), body: `{"version":"` + CurrentTermsVersion + `"}`, principal: true, wantStatus: http.StatusUnauthorized, wantCode: httpconst.ErrorCodeUnauthorized, wantStored: 1},
		{name: "a store failure", handler: termsHandler(&termsStoreStub{err: http.ErrHandlerTimeout}), body: `{"version":"` + CurrentTermsVersion + `"}`, principal: true, wantStatus: http.StatusInternalServerError, wantCode: httpconst.ErrorCodeInternalServerError, wantStored: 1},
		{name: "no service", handler: &Handler{}, body: `{"version":"` + CurrentTermsVersion + `"}`, principal: true, wantStatus: http.StatusInternalServerError, wantCode: httpconst.ErrorCodeInternalServerError},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := httptest.NewRecorder()
			tc.handler.AcceptTerms(rec, termsRequest(tc.body, tc.principal))
			if rec.Code != tc.wantStatus {
				t.Fatalf("status = %d, want %d body=%s", rec.Code, tc.wantStatus, rec.Body.String())
			}
			if tc.wantCode != "" {
				if got := decodeHandlerError(t, rec).Error.Code; got != tc.wantCode {
					t.Fatalf("code = %q, want %q", got, tc.wantCode)
				}
			}
			if tc.handler.service != nil {
				store := tc.handler.service.terms.(*termsStoreStub)
				if len(store.accepted) != tc.wantStored {
					t.Fatalf("stored %v, want %d writes", store.accepted, tc.wantStored)
				}
			}
		})
	}
}
