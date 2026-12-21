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
	m.RecordFailure(ErasureStep(99))
	m.SetOverdue(4, 90*time.Second)
	m.SetOverdue(1, 30*time.Second)
	want := ErasureMetricsSummary{OverdueAccounts: 1, OldestOverdueSeconds: 30, DatabaseFailures: 1, FileFailures: 2, IdentityFailures: 1}
	if got := m.Summary(); got != want {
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
