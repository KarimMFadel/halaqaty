package metrics

import (
	"testing"
	"time"
)

func TestReportMetrics_ReplacesGaugesAndRecordsTheTime(t *testing.T) {
	var m ReportMetrics
	m.SetWaiting(3, 30*time.Hour)
	before := time.Now().Unix()
	m.SetWaiting(1, 25*time.Hour)
	got := m.Summary()
	if got.LastMeasuredUnix < before || got.LastMeasuredUnix > time.Now().Unix() {
		t.Fatalf("LastMeasuredUnix = %d, want the time of the last measurement", got.LastMeasuredUnix)
	}
	want := ReportMetricsSummary{OverdueReports: 1, OldestOpenSeconds: 25 * 3600, LastMeasuredUnix: got.LastMeasuredUnix}
	if got != want {
		t.Fatalf("Summary = %+v, want %+v", got, want)
	}
}

func TestReportMetrics_NilIsSafe(t *testing.T) {
	var m *ReportMetrics
	m.SetWaiting(1, time.Second)
	if got := m.Summary(); got != (ReportMetricsSummary{}) {
		t.Fatalf("Summary = %+v, want zero", got)
	}
}
