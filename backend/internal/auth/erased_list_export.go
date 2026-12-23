package auth

import (
	"bytes"
	"context"
	"crypto/sha256"
	"errors"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

// erasedListExportTimeout bounds the list query and the write together.
const erasedListExportTimeout = time.Minute

// ErasedListEntry is one line of the erased-account list: an account that was
// erased recently or is waiting for erasure (SP-002, SP-003). It holds nothing
// else about the person.
type ErasedListEntry struct {
	UserID     string
	EraseAfter time.Time
	KeepName   bool
}

// ErasedListSource reads the list from the database.
type ErasedListSource interface {
	ListErasedForExport(ctx context.Context) ([]ErasedListEntry, error)
}

// ErasedListDestination stores a written list off the server, under a new name
// each time, so a later write never replaces an earlier one.
type ErasedListDestination interface {
	PutErasedList(ctx context.Context, name string, body []byte) error
}

// SetErasedListExport makes each erasure run write the list off the server when
// it changed. Without it every run raises the export alert.
func (s *AccountDeletionService) SetErasedListExport(source ErasedListSource, destination ErasedListDestination) {
	s.exportSource, s.exportDestination = source, destination
}

// exportErasedList writes the list when it differs from the last one written
// by this process. The first run after a start always writes. A failed write
// is retried by the next run. Logs name only the cause, never an account.
func (s *AccountDeletionService) exportErasedList(ctx context.Context) error {
	if s.exportSource == nil || s.exportDestination == nil {
		s.metrics.RecordFailure(metrics.ErasureStepExport)
		s.log().WarnContext(ctx, "account_erasure_list_export_failed", "failure_class", "not_configured")
		return nil
	}
	ctx, cancel := context.WithTimeout(ctx, erasedListExportTimeout)
	defer cancel()
	// The time is taken before the read, so the list is never stamped later
	// than what it holds.
	now := s.nowFn().UTC()
	entries, err := s.exportSource.ListErasedForExport(ctx)
	if err != nil {
		return s.exportFailed(ctx, "store", fmt.Errorf("export the erased list: %w", err))
	}
	// The written time changes every run, so only the lines decide a write.
	sum := sha256.Sum256(encodeErasedList(entries, time.Time{}))
	if s.exported && sum == s.exportedSum {
		return nil
	}
	name := "halaqaty_erased_" + now.Format("20060102T150405Z") + ".csv"
	if err := s.exportDestination.PutErasedList(ctx, name, encodeErasedList(entries, now)); err != nil {
		return s.exportFailed(ctx, "storage", errors.New("export the erased list: the write failed"))
	}
	s.exported, s.exportedSum = true, sum
	return nil
}

func (s *AccountDeletionService) exportFailed(ctx context.Context, failureClass string, err error) error {
	s.metrics.RecordFailure(metrics.ErasureStepExport)
	s.log().ErrorContext(ctx, "account_erasure_list_export_failed", "failure_class", failureClass)
	return err
}

// encodeErasedList writes a "# written" line with the time, unless it is zero,
// then one CSV line per account, then "# end <count>" after a time: ID, erasure date in UTC (RFC 3339), and t or
// f for keep_name. Restore step 4 reads these columns from this list and from
// the daily list beside each dump, and uses the time to see who cancelled.
func encodeErasedList(entries []ErasedListEntry, written time.Time) []byte {
	var body bytes.Buffer
	if !written.IsZero() {
		fmt.Fprintf(&body, "%s%s\n", erasedListHeader, written.UTC().Format(time.RFC3339))
	}
	for _, entry := range entries {
		keep := "f"
		if entry.KeepName {
			keep = "t"
		}
		fmt.Fprintf(&body, "%s,%s,%s\n", entry.UserID, entry.EraseAfter.UTC().Format(time.RFC3339Nano), keep)
	}
	if !written.IsZero() {
		fmt.Fprintf(&body, "%s%d\n", erasedListFooter, len(entries))
	}
	return body.Bytes()
}
