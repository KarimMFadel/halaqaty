package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"sort"
	"strings"
	"sync"
	"time"

	"github.com/jackc/pgx/v5"
)

type sampleKey struct{ phase, name string }

type sampleSet struct {
	times    []time.Duration
	failures map[string]int
}

// recorder keeps every measurement of a run by phase and operation.
type recorder struct {
	mu    sync.Mutex
	phase string
	sets  map[sampleKey]*sampleSet
	order []sampleKey
}

func newRecorder() *recorder { return &recorder{sets: map[sampleKey]*sampleSet{}} }

func (r *recorder) setPhase(phase string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.phase = phase
}

func (r *recorder) set(name string) *sampleSet {
	key := sampleKey{r.phase, name}
	if r.sets[key] == nil {
		r.sets[key] = &sampleSet{failures: map[string]int{}}
		r.order = append(r.order, key)
	}
	return r.sets[key]
}

func (r *recorder) add(name string, took time.Duration) {
	r.mu.Lock()
	defer r.mu.Unlock()
	set := r.set(name)
	set.times = append(set.times, took)
}

func (r *recorder) fail(name, reason string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	r.set(name).failures[reason]++
}

func percentile(sorted []time.Duration, p int) time.Duration {
	if len(sorted) == 0 {
		return 0
	}
	return sorted[(len(sorted)*p+99)/100-1]
}

func milliseconds(d time.Duration) string {
	return fmt.Sprintf("%.1f", float64(d.Microseconds())/1000)
}

func (r *recorder) write(out io.Writer) {
	r.mu.Lock()
	defer r.mu.Unlock()
	phase := ""
	for _, key := range r.order {
		if key.phase != phase {
			phase = key.phase
			_, _ = fmt.Fprintf(out, "\n### %s\n\n| Operation | OK | Median ms | p95 ms | Max ms | Failed |\n|---|---:|---:|---:|---:|---|\n", phase)
		}
		set := r.sets[key]
		sort.Slice(set.times, func(i, j int) bool { return set.times[i] < set.times[j] })
		var failures []string
		for reason, count := range set.failures {
			failures = append(failures, fmt.Sprintf("%s: %d", reason, count))
		}
		sort.Strings(failures)
		_, _ = fmt.Fprintf(out, "| `%s` | %d | %s | %s | %s | %s |\n", key.name, len(set.times),
			milliseconds(percentile(set.times, 50)), milliseconds(percentile(set.times, 95)),
			milliseconds(percentile(set.times, 100)), strings.Join(failures, ", "))
	}
}

// databaseWatch samples what the API's connections are doing. Time in the
// database is estimated from how often a query is seen running, because
// pg_stat_statements needs a restart of a PostgreSQL that others are using.
type databaseWatch struct {
	mu                          sync.Mutex
	samples, busiest, connected int
	active                      int
	queries                     map[string]int
}

const databaseWatchInterval = 20 * time.Millisecond

func (w *databaseWatch) run(ctx context.Context, db *pgx.Conn) {
	ticker := time.NewTicker(databaseWatchInterval)
	defer ticker.Stop()
	for {
		select {
		case <-ctx.Done():
			return
		case <-ticker.C:
		}
		rows, err := db.Query(ctx, `SELECT state = 'active', regexp_replace(query, '\s+', ' ', 'g') FROM pg_stat_activity
			WHERE datname = current_database() AND pid <> pg_backend_pid() AND backend_type = 'client backend'`)
		if err != nil {
			continue
		}
		connected, active := 0, 0
		w.mu.Lock()
		for rows.Next() {
			var running bool
			var query string
			if rows.Scan(&running, &query) != nil {
				continue
			}
			connected++
			if running {
				active++
				w.queries[query]++
			}
		}
		rows.Close()
		w.samples++
		w.active += active
		w.busiest = max(w.busiest, active)
		w.connected = max(w.connected, connected)
		w.mu.Unlock()
	}
}

func (w *databaseWatch) write(ctx context.Context, out io.Writer, db *pgx.Conn) error {
	w.mu.Lock()
	defer w.mu.Unlock()
	_, _ = fmt.Fprintf(out, "\n### Database\n\nConnections open: %d at most. Busy at once: %d at most, %.2f on average over %d samples.\n",
		w.connected, w.busiest, float64(w.active)/float64(max(w.samples, 1)), w.samples)
	type seen struct {
		query string
		count int
	}
	var ranked []seen
	for query, count := range w.queries {
		ranked = append(ranked, seen{query, count})
	}
	sort.Slice(ranked, func(i, j int) bool { return ranked[i].count > ranked[j].count })
	_, _ = fmt.Fprint(out, "\n| Share of busy samples | Query |\n|---:|---|\n")
	for _, item := range ranked[:min(len(ranked), 12)] {
		text := []rune(strings.TrimSpace(strings.ReplaceAll(item.query, "|", "\\|")))
		_, _ = fmt.Fprintf(out, "| %.1f%% | `%s` |\n", 100*float64(item.count)/float64(max(w.active, 1)), string(text[:min(len(text), 170)]))
	}
	rows, err := db.Query(ctx, `SELECT s.relname, s.seq_scan, s.seq_tup_read, s.n_tup_ins, s.n_tup_upd, c.reltuples::bigint
		FROM pg_stat_user_tables s JOIN pg_class c ON c.oid = s.relid
		WHERE s.seq_tup_read + s.n_tup_ins + s.n_tup_upd > 0
		ORDER BY s.seq_tup_read + 100 * s.n_tup_upd DESC LIMIT 10`)
	if err != nil {
		return fmt.Errorf("read table statistics: %w", err)
	}
	defer rows.Close()
	_, _ = fmt.Fprint(out, "\n| Table | Full scans | Rows read by them | Rows added | Row updates | Rows in table |\n|---|---:|---:|---:|---:|---:|\n")
	for rows.Next() {
		var name string
		var scans, read, added, updated, live int64
		if err := rows.Scan(&name, &scans, &read, &added, &updated, &live); err != nil {
			return fmt.Errorf("scan table statistics: %w", err)
		}
		_, _ = fmt.Fprintf(out, "| `%s` | %d | %d | %d | %d | %d |\n", name, scans, read, added, updated, live)
	}
	return rows.Err()
}

// copyAPIErrors counts the warnings and errors the API logged, by message.
func copyAPIErrors(out io.Writer, path string) error {
	raw, err := os.ReadFile(path)
	if err != nil {
		return fmt.Errorf("read API log: %w", err)
	}
	counts := map[string]int{}
	for _, line := range strings.Split(string(raw), "\n") {
		var entry struct {
			Level   string `json:"level"`
			Message string `json:"msg"`
			Error   string `json:"error"`
		}
		if json.Unmarshal([]byte(line), &entry) == nil && (entry.Level == "ERROR" || entry.Level == "WARN") {
			counts[entry.Message+": "+entry.Error]++
		}
	}
	messages := make([]string, 0, len(counts))
	for message := range counts {
		messages = append(messages, message)
	}
	sort.Slice(messages, func(i, j int) bool { return counts[messages[i]] > counts[messages[j]] })
	_, _ = fmt.Fprintln(out, "\n### Warnings and errors in the API log")
	_, _ = fmt.Fprintln(out)
	for _, message := range messages[:min(len(messages), 12)] {
		_, _ = fmt.Fprintf(out, "- %d × %.200s\n", counts[message], message)
	}
	return nil
}
