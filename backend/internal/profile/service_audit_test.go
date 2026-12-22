package profile

import (
	"context"
	"fmt"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
)

type recordingAudit struct {
	events []logging.AuditEvent
}

func (r *recordingAudit) Log(_ context.Context, event logging.AuditEvent) {
	r.events = append(r.events, event)
}

func auditedService(record Record) (*Service, *recordingAudit) {
	svc, _ := birthDateService(record, birthDateNow)
	audit := &recordingAudit{}
	svc.SetAuditLogger(audit)
	return svc, audit
}

func TestServiceUpdateMe_AuditsChangedFieldNamesOnly(t *testing.T) {
	t.Parallel()
	svc, audit := auditedService(newSignUpRecord())

	_, err := svc.UpdateMe(context.Background(), "11111111-1111-1111-1111-111111111111", UpdateProfileRequest{
		FullName:  strPtr("Ali Hassan"),
		Country:   strPtr("eg"),
		BirthDate: strPtr("2001-04-17"),
		// Unchanged: the record already has "ar".
		PreferredLanguage: strPtr("ar"),
	})
	if err != nil {
		t.Fatalf("UpdateMe: %v", err)
	}

	if len(audit.events) != 1 {
		t.Fatalf("expected one audit event, got %d", len(audit.events))
	}
	event := audit.events[0]
	if event.Action != logging.ActionProfileUpdate || event.ActorUserID != "11111111-1111-1111-1111-111111111111" {
		t.Fatalf("unexpected event header: %+v", event)
	}
	want := []string{"birth_date", "country", "full_name"}
	if got := event.Metadata["changed_fields"]; !reflect.DeepEqual(got, want) {
		t.Fatalf("changed_fields = %v, want %v", got, want)
	}
	dump := fmt.Sprintf("%+v", event)
	for _, value := range []string{"Ali Hassan", "EG", "2001", "04-17"} {
		if strings.Contains(dump, value) {
			t.Fatalf("audit event leaks the value %q: %s", value, dump)
		}
	}
}

func TestServiceUpdateMe_FailedUpdateWritesNoAudit(t *testing.T) {
	t.Parallel()
	svc, audit := auditedService(newSignUpRecord())

	_, err := svc.UpdateMe(context.Background(), "11111111-1111-1111-1111-111111111111", UpdateProfileRequest{
		FullName: strPtr("A"),
	})
	if err == nil {
		t.Fatal("expected validation error")
	}
	if len(audit.events) != 0 {
		t.Fatalf("expected no audit event, got %+v", audit.events)
	}
}

func TestServiceUpdateMe_SameBirthYearIsNotAChange(t *testing.T) {
	t.Parallel()
	year := 2001
	completed := time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC)
	record := Record{
		Profile:     auth.UserProfile{ID: "11111111-1111-1111-1111-111111111111", PreferredLanguage: "ar", BirthYear: &year},
		CompletedAt: &completed,
	}
	svc, audit := auditedService(record)

	_, err := svc.UpdateMe(context.Background(), record.Profile.ID, UpdateProfileRequest{
		BirthDate: strPtr("2001-12-31"),
		Bio:       strPtr("hello"),
	})
	if err != nil {
		t.Fatalf("UpdateMe: %v", err)
	}
	if len(audit.events) != 1 {
		t.Fatalf("expected one audit event, got %d", len(audit.events))
	}
	if got, want := audit.events[0].Metadata["changed_fields"], []string{"bio"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("changed_fields = %v, want %v", got, want)
	}
}
