package main

import (
	"bytes"
	"context"
	"errors"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/google/uuid"
)

type reapplierStub struct {
	got    []auth.ErasedListEntry
	ran    bool
	result auth.ErasedListRestore
	err    error
}

func (s *reapplierStub) ReapplyErasedList(_ context.Context, lists auth.ErasedLists) (auth.ErasedListRestore, error) {
	s.got, s.ran = lists.Entries, true
	return s.result, s.err
}

type auditStub struct{ events []logging.AuditEvent }

func (a *auditStub) Log(_ context.Context, event logging.AuditEvent) {
	a.events = append(a.events, event)
}

func TestReapplyErasedListCommandAuditsEachArchivedCircle(t *testing.T) {
	owner, circle := uuid.New(), uuid.New()
	stub := &reapplierStub{result: auth.ErasedListRestore{Reapplied: 1, ArchivedCircles: []auth.ArchivedCircle{{CircleID: circle, OwnerID: owner}}}}
	audit, out := &auditStub{}, &bytes.Buffer{}
	list := owner.String() + ",2027-01-05T10:00:00Z,t\n"

	if err := reapplyErasedList(context.Background(), stub, strings.NewReader(list), audit, out); err != nil {
		t.Fatalf("reapplyErasedList: %v", err)
	}
	if len(stub.got) != 1 || stub.got[0].UserID != owner.String() || !stub.got[0].EraseAfter.Equal(time.Date(2027, 1, 5, 10, 0, 0, 0, time.UTC)) {
		t.Fatalf("entries = %+v", stub.got)
	}
	if len(audit.events) != 1 || !reflect.DeepEqual(audit.events[0], logging.CircleArchiveEvent(owner.String(), circle.String())) {
		t.Fatalf("audit = %+v", audit.events)
	}
	if got := out.String(); got != "listed=1 reapplied=1 cancelled=0 reopened=0 archived_circles=1\n" {
		t.Fatalf("summary = %q", got)
	}
}

// An empty input is almost always a wrong file name; it must not pass as done.
func TestReapplyErasedListCommandRefusesAnEmptyList(t *testing.T) {
	stub := &reapplierStub{}
	if err := reapplyErasedList(context.Background(), stub, strings.NewReader(""), &auditStub{}, &bytes.Buffer{}); err == nil {
		t.Fatal("an empty list was accepted")
	}
	if stub.ran {
		t.Fatal("the database step ran for an empty list")
	}
}

func TestReapplyErasedListCommandReportsFailures(t *testing.T) {
	audit := &auditStub{}
	stub := &reapplierStub{err: errors.New("db down")}
	if err := reapplyErasedList(context.Background(), stub, strings.NewReader(uuid.NewString()+",2027-01-05T10:00:00Z,f\n"), audit, &bytes.Buffer{}); err == nil {
		t.Fatal("a failed step was reported as done")
	}
	if len(audit.events) != 0 {
		t.Fatalf("events logged for a rolled-back step: %+v", audit.events)
	}
	if err := reapplyErasedList(context.Background(), &reapplierStub{}, strings.NewReader("bad"), audit, &bytes.Buffer{}); err == nil {
		t.Fatal("a damaged list was accepted")
	}
}
