package metrics

import (
	"testing"
	"time"
)

func TestErasureMetrics_CountsByStepAndReplacesGauges(t *testing.T) {
	var m ErasureMetrics
	m.RecordFailure(ErasureStepDatabase)
	m.RecordFailure(ErasureStepFiles)
	m.RecordFailure(ErasureStepFiles)
	m.RecordFailure(ErasureStepIdentity)
	m.RecordFailure(ErasureStepProjectCheck)
	m.RecordFailure(ErasureStep(99))
	m.SetOverdue(4, 90*time.Second)
	before := time.Now().Unix()
	m.SetOverdue(1, 30*time.Second)
	got := m.Summary()
	if got.LastMeasuredUnix < before || got.LastMeasuredUnix > time.Now().Unix() {
		t.Fatalf("LastMeasuredUnix = %d, want the time of the last measurement", got.LastMeasuredUnix)
	}
	want := ErasureMetricsSummary{OverdueAccounts: 1, OldestOverdueSeconds: 30, LastMeasuredUnix: got.LastMeasuredUnix, DatabaseFailures: 1, FileFailures: 2, IdentityFailures: 1, ProjectCheckFailures: 1}
	if got != want {
		t.Fatalf("Summary = %+v, want %+v", got, want)
	}
}

func TestErasureMetrics_NilIsSafe(t *testing.T) {
	var m *ErasureMetrics
	m.RecordFailure(ErasureStepDatabase)
	m.SetOverdue(1, time.Second)
	if got := m.Summary(); got != (ErasureMetricsSummary{}) {
		t.Fatalf("Summary = %+v, want zero", got)
	}
}
