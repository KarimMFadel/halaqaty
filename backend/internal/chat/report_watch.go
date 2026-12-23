package chat

import (
	"context"
	"fmt"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
)

// DefaultReportWatchInterval is how often the open reports are counted. The
// count reads only the partial index on open reports.
const DefaultReportWatchInterval = 15 * time.Minute

// ReportWatch measures how long open chat reports have waited, so staff are
// alerted before the 48-hour response commitment is missed (OQ-073).
type ReportWatch struct {
	repo    *Repository
	metrics *metrics.ReportMetrics
}

// NewReportWatch constructs the watch.
func NewReportWatch(repo *Repository, m *metrics.ReportMetrics) *ReportWatch {
	return &ReportWatch{repo: repo, metrics: m}
}

// Measure counts the open reports that waited metrics.ReportOverdueAfter or
// longer, and the age of the oldest open report.
func (w *ReportWatch) Measure(ctx context.Context) error {
	var overdue int
	var oldestSeconds float64
	if err := w.repo.pool.QueryRow(ctx, waitingReportsQuery, metrics.ReportOverdueAfter.Seconds()).Scan(&overdue, &oldestSeconds); err != nil {
		return fmt.Errorf("measure waiting chat reports: %w", err)
	}
	w.metrics.SetWaiting(overdue, time.Duration(oldestSeconds*float64(time.Second)))
	return nil
}

// Run measures at once and then every interval until ctx ends. A failed
// measurement is returned to onError and retried at the next tick; the
// metric's time then goes stale, which raises its own alert.
func (w *ReportWatch) Run(ctx context.Context, interval time.Duration, onError func(error)) {
	ticker := time.NewTicker(interval)
	defer ticker.Stop()
	for {
		if err := w.Measure(ctx); err != nil && ctx.Err() == nil && onError != nil {
			onError(err)
		}
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
	}
}
