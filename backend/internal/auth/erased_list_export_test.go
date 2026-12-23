package auth

import (
	"bytes"
	"context"
	"errors"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

// erasedListSourceStub returns the entries it holds.
type erasedListSourceStub struct {
	entries []ErasedListEntry
	err     error
}

func (s *erasedListSourceStub) ListErasedForExport(context.Context) ([]ErasedListEntry, error) {
	return s.entries, s.err
}

// erasedListDestinationStub keeps every object written to it.
type erasedListDestinationStub struct {
	names  []string
	bodies []string
	err    error
}

func (d *erasedListDestinationStub) PutErasedList(_ context.Context, name string, body []byte) error {
	if d.err != nil {
		return d.err
	}
	d.names = append(d.names, name)
	d.bodies = append(d.bodies, string(body))
	return nil
}

var exportClock = time.Date(2026, 12, 23, 14, 5, 6, 0, time.UTC)

func newExportingWorker(source ErasedListSource, destination ErasedListDestination) (*AccountDeletionService, *metrics.ErasureMetrics) {
	service := newErasureWorker(&accountDeletionStoreStub{}, &accountAdminStub{})
	service.nowFn = func() time.Time { return exportClock }
	erasureMetrics := new(metrics.ErasureMetrics)
	service.SetErasureMetrics(erasureMetrics)
	service.SetErasedListExport(source, destination)
	return service, erasureMetrics
}

func twoErasedEntries() []ErasedListEntry {
	return []ErasedListEntry{
		{UserID: "11111111-1111-1111-1111-111111111111", EraseAfter: time.Date(2026, 12, 1, 8, 0, 0, 0, time.UTC), KeepName: true},
		{UserID: "22222222-2222-2222-2222-222222222222", EraseAfter: time.Date(2027, 1, 20, 9, 30, 0, 123000, time.FixedZone("x", 3600)), KeepName: false},
	}
}

// The list holds only the account ID, the erasure date and the name answer, in
// the columns restore step 4 reads (SP-002, SP-003).
func TestErasedListExportWritesTheListOffTheServer(t *testing.T) {
	source := &erasedListSourceStub{entries: twoErasedEntries()}
	destination := &erasedListDestinationStub{}
	service, _ := newExportingWorker(source, destination)

	if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
		t.Fatalf("ReconcilePending: %v", err)
	}
	if len(destination.names) != 1 || destination.names[0] != "halaqaty_erased_20261223T140506Z.csv" {
		t.Fatalf("written objects = %v", destination.names)
	}
	want := "# written 2026-12-23T14:05:06Z\n" +
		"11111111-1111-1111-1111-111111111111,2026-12-01T08:00:00Z,t\n" +
		"22222222-2222-2222-2222-222222222222,2027-01-20T08:30:00.000123Z,f\n" +
		"# end 2\n"
	if destination.bodies[0] != want {
		t.Fatalf("body = %q, want %q", destination.bodies[0], want)
	}
}

// Most runs write nothing: the list is written only when it changed (SP-002).
func TestErasedListExportWritesOnlyWhenTheListChanged(t *testing.T) {
	source := &erasedListSourceStub{entries: twoErasedEntries()}
	destination := &erasedListDestinationStub{}
	service, _ := newExportingWorker(source, destination)

	for run := 1; run <= 2; run++ {
		if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
			t.Fatalf("run %d: %v", run, err)
		}
	}
	if len(destination.names) != 1 {
		t.Fatalf("an unchanged list was written again: %v", destination.names)
	}
	source.entries = source.entries[:1]
	if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
		t.Fatalf("run after a change: %v", err)
	}
	if len(destination.names) != 2 {
		t.Fatalf("a changed list was not written: %v", destination.names)
	}
	// An empty list is a change too: the last person in it cancelled.
	source.entries = nil
	if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
		t.Fatalf("run with an empty list: %v", err)
	}
	// It still carries its time, which tells a restore who cancelled.
	if len(destination.bodies) != 3 || destination.bodies[2] != "# written 2026-12-23T14:05:06Z\n# end 0\n" {
		t.Fatalf("an emptied list was not written: %q", destination.bodies)
	}
}

// A failed write is counted and retried on the next run, even if the list did
// not change meanwhile.
func TestErasedListExportRetriesAFailedWrite(t *testing.T) {
	var logs bytes.Buffer
	source := &erasedListSourceStub{entries: twoErasedEntries()}
	destination := &erasedListDestinationStub{err: errors.New("storage unavailable for 11111111")}
	service, erasureMetrics := newExportingWorker(source, destination)
	service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))

	if _, err := service.ReconcilePending(context.Background(), 1); err == nil || !strings.Contains(err.Error(), "export the erased list") {
		t.Fatalf("failed write = %v, want an export error", err)
	}
	if got := erasureMetrics.Summary().ExportFailures; got != 1 {
		t.Fatalf("ExportFailures = %d, want 1", got)
	}
	if !strings.Contains(logs.String(), `"msg":"account_erasure_list_export_failed"`) || strings.Contains(logs.String(), "11111111") {
		t.Fatalf("unsafe or missing log: %s", logs.String())
	}
	destination.err = nil
	if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
		t.Fatalf("retry: %v", err)
	}
	if len(destination.names) != 1 {
		t.Fatalf("the failed list was not written on retry: %v", destination.names)
	}
}

// A database error is counted as an export failure and nothing is written.
func TestErasedListExportReportsAListError(t *testing.T) {
	source := &erasedListSourceStub{err: errors.New("db unavailable")}
	destination := &erasedListDestinationStub{}
	service, erasureMetrics := newExportingWorker(source, destination)

	if _, err := service.ReconcilePending(context.Background(), 1); err == nil {
		t.Fatal("a list error was not reported")
	}
	if len(destination.names) != 0 || erasureMetrics.Summary().ExportFailures != 1 {
		t.Fatalf("names=%v failures=%d", destination.names, erasureMetrics.Summary().ExportFailures)
	}
}

// A server without a destination loses pending deletions in a restore, so each
// run raises the export alert instead of passing quietly.
func TestErasedListExportAlertsWhenNotConfigured(t *testing.T) {
	var logs bytes.Buffer
	service := newErasureWorker(&accountDeletionStoreStub{}, &accountAdminStub{})
	erasureMetrics := new(metrics.ErasureMetrics)
	service.SetErasureMetrics(erasureMetrics)
	service.SetLogger(slog.New(slog.NewJSONHandler(&logs, nil)))

	if _, err := service.ReconcilePending(context.Background(), 1); err != nil {
		t.Fatalf("ReconcilePending: %v", err)
	}
	if erasureMetrics.Summary().ExportFailures != 1 || !strings.Contains(logs.String(), `"failure_class":"not_configured"`) {
		t.Fatalf("failures=%d log=%s", erasureMetrics.Summary().ExportFailures, logs.String())
	}
}

// Deletion requests keep arriving while the Firebase project is unconfirmed,
// so the list is still exported when erasure is stopped.
func TestErasedListExportRunsWhenErasureIsStopped(t *testing.T) {
	destination := &erasedListDestinationStub{}
	service := NewAccountDeletionService(&accountDeletionStoreStub{}, &accountAdminStub{})
	service.SetErasedUploads(noUploads{})
	service.SetErasedListExport(&erasedListSourceStub{entries: twoErasedEntries()}, destination)

	if _, err := service.ReconcilePending(context.Background(), 1); !errors.Is(err, ErrFirebaseProjectUnconfirmed) {
		t.Fatalf("ReconcilePending = %v, want ErrFirebaseProjectUnconfirmed", err)
	}
	if len(destination.names) != 1 {
		t.Fatalf("the list was not exported while erasure was stopped: %v", destination.names)
	}
}
