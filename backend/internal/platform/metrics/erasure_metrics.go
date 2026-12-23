package metrics

import (
	"sync/atomic"
	"time"
)

// ErasureStep identifies one step of erasing a deleted account.
type ErasureStep int

const (
	// ErasureStepDatabase removes personal data from the database.
	ErasureStepDatabase ErasureStep = iota
	// ErasureStepFiles deletes the stored chat files.
	ErasureStepFiles
	// ErasureStepIdentity deletes the Firebase identity.
	ErasureStepIdentity
	// ErasureStepProjectCheck confirms the configured Firebase project before
	// the first run; a failure stops every step (SP-005).
	ErasureStepProjectCheck
	// ErasureStepExport writes the erased and pending list off the server; a
	// failure, or no destination, means a restore could lose recent changes
	// (SP-002, SP-003).
	ErasureStepExport
)

const erasureStepCount = int(ErasureStepExport) + 1

// ErasureMetrics counts failures of the erasure worker by step and holds what
// its last run found overdue. It never holds an account ID.
type ErasureMetrics struct {
	failures      [erasureStepCount]atomic.Int64
	overdue       atomic.Int64
	oldestSeconds atomic.Int64
	measuredUnix  atomic.Int64
}

// RecordFailure counts one item that a step could not finish and will retry.
func (m *ErasureMetrics) RecordFailure(step ErasureStep) {
	if m == nil || step < 0 || int(step) >= erasureStepCount {
		return
	}
	m.failures[step].Add(1)
}

// SetOverdue replaces the number of accounts past their erasure date with any
// step unfinished, and the time since the oldest of those dates. It records
// when it was called, so a worker that stopped measuring can be noticed.
func (m *ErasureMetrics) SetOverdue(accounts int, oldest time.Duration) {
	if m == nil {
		return
	}
	m.overdue.Store(int64(accounts))
	m.oldestSeconds.Store(int64(oldest.Seconds()))
	m.measuredUnix.Store(time.Now().Unix())
}

// ErasureMetricsSummary is a point-in-time copy of the erasure metrics.
type ErasureMetricsSummary struct {
	OverdueAccounts      int64
	OldestOverdueSeconds int64
	// LastMeasuredUnix is when the last measurement succeeded, in Unix
	// seconds; 0 before the first.
	LastMeasuredUnix int64
	DatabaseFailures int64
	FileFailures     int64
	IdentityFailures int64
	// ProjectCheckFailures counts runs refused because the known account was
	// not found in the configured Firebase project, or could not be checked.
	ProjectCheckFailures int64
	// ExportFailures counts runs whose erased list did not reach its off-server
	// destination, including runs on a server with no destination configured.
	ExportFailures int64
}

// Summary returns the current values.
func (m *ErasureMetrics) Summary() ErasureMetricsSummary {
	if m == nil {
		return ErasureMetricsSummary{}
	}
	return ErasureMetricsSummary{
		OverdueAccounts:      m.overdue.Load(),
		OldestOverdueSeconds: m.oldestSeconds.Load(),
		LastMeasuredUnix:     m.measuredUnix.Load(),
		DatabaseFailures:     m.failures[ErasureStepDatabase].Load(),
		FileFailures:         m.failures[ErasureStepFiles].Load(),
		IdentityFailures:     m.failures[ErasureStepIdentity].Load(),
		ProjectCheckFailures: m.failures[ErasureStepProjectCheck].Load(),
		ExportFailures:       m.failures[ErasureStepExport].Load(),
	}
}
