package profile

import (
	"context"
	"errors"
	"reflect"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

type termsStoreStub struct {
	accepted []string
	changed  bool
	err      error
}

func (s *termsStoreStub) AcceptTerms(_ context.Context, userID, version string) (bool, error) {
	s.accepted = append(s.accepted, userID+":"+version)
	return s.changed, s.err
}

func termsService(store *termsStoreStub) (*Service, *recordingAudit) {
	svc := NewService(&stubStore{})
	audit := &recordingAudit{}
	svc.SetAuditLogger(audit)
	svc.SetTermsStore(store)
	return svc, audit
}

// OQ-078: only the current version can be accepted, so an old app cannot
// record terms the person never saw.
func TestServiceAcceptTerms_RefusesAnyOtherVersion(t *testing.T) {
	t.Parallel()
	for _, version := range []string{"", "2020-01-01", CurrentTermsVersion + " "} {
		store := &termsStoreStub{changed: true}
		svc, audit := termsService(store)
		if err := svc.AcceptTerms(context.Background(), "user-1", version); !errors.Is(err, ErrUnknownTermsVersion) {
			t.Fatalf("AcceptTerms(%q) = %v, want ErrUnknownTermsVersion", version, err)
		}
		if len(store.accepted) != 0 || len(audit.events) != 0 {
			t.Fatalf("AcceptTerms(%q) stored %v and logged %d events", version, store.accepted, len(audit.events))
		}
	}
}

func TestServiceAcceptTerms_StoresTheCurrentVersionAndAuditsAChange(t *testing.T) {
	t.Parallel()
	store := &termsStoreStub{changed: true}
	svc, audit := termsService(store)

	if err := svc.AcceptTerms(context.Background(), "user-1", CurrentTermsVersion); err != nil {
		t.Fatalf("AcceptTerms: %v", err)
	}
	if want := []string{"user-1:" + CurrentTermsVersion}; !reflect.DeepEqual(store.accepted, want) {
		t.Fatalf("stored %v, want %v", store.accepted, want)
	}
	if len(audit.events) != 1 {
		t.Fatalf("audit events = %d, want 1", len(audit.events))
	}
	event := audit.events[0]
	if event.Action != logging.ActionProfileUpdate || event.ActorUserID != "user-1" {
		t.Fatalf("unexpected event: %+v", event)
	}
	if got, want := event.Metadata["changed_fields"], []string{"terms_version"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("changed_fields = %v, want %v", got, want)
	}

	store.changed = false
	if err := svc.AcceptTerms(context.Background(), "user-1", CurrentTermsVersion); err != nil {
		t.Fatalf("repeat AcceptTerms: %v", err)
	}
	if len(audit.events) != 1 {
		t.Fatalf("a repeat that changed nothing was audited")
	}
}

func TestServiceAcceptTerms_PassesStoreErrorsAndNeedsAStore(t *testing.T) {
	t.Parallel()
	failing := &termsStoreStub{err: errors.New("db down")}
	svc, _ := termsService(failing)
	if err := svc.AcceptTerms(context.Background(), "user-1", CurrentTermsVersion); err == nil {
		t.Fatal("AcceptTerms hid a store error")
	}
	if err := NewService(&stubStore{}).AcceptTerms(context.Background(), "user-1", CurrentTermsVersion); err == nil {
		t.Fatal("AcceptTerms without a terms store succeeded")
	}
}
