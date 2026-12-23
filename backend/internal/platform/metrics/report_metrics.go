package metrics

import (
	"sync/atomic"
	"time"
)

// ReportOverdueAfter is how long an open chat report may wait before staff
// are alerted. Staff commit to handling every report within 48 hours, so the
// alert leaves a day to act (OQ-073).
const ReportOverdueAfter = 24 * time.Hour

// ReportMetrics holds what the last look at the open chat reports found. It
// never holds a report or account ID.
type ReportMetrics struct {
	overdue       atomic.Int64
	oldestSeconds atomic.Int64
	measuredUnix  atomic.Int64
}

// SetWaiting replaces the number of open reports older than
// ReportOverdueAfter and the age of the oldest open report, and records when
// it was called, so a watch that stopped measuring can be noticed.
func (m *ReportMetrics) SetWaiting(overdue int, oldest time.Duration) {
	if m == nil {
		return
	}
	m.overdue.Store(int64(overdue))
	m.oldestSeconds.Store(int64(oldest.Seconds()))
	m.measuredUnix.Store(time.Now().Unix())
}

// ReportMetricsSummary is a point-in-time copy of the report metrics.
type ReportMetricsSummary struct {
	// OverdueReports counts open reports that have waited ReportOverdueAfter
	// or longer.
	OverdueReports int64
	// OldestOpenSeconds is the age of the oldest open report; 0 when none is
	// open.
	OldestOpenSeconds int64
	// LastMeasuredUnix is when the last measurement succeeded, in Unix
	// seconds; 0 before the first.
	LastMeasuredUnix int64
}

// Summary returns the current values.
func (m *ReportMetrics) Summary() ReportMetricsSummary {
	if m == nil {
		return ReportMetricsSummary{}
	}
	return ReportMetricsSummary{
		OverdueReports:    m.overdue.Load(),
		OldestOpenSeconds: m.oldestSeconds.Load(),
		LastMeasuredUnix:  m.measuredUnix.Load(),
	}
}
