//go:build integration

package integration

import (
	"context"
	"os"
	"path/filepath"
	"testing"
)

const (
	migration028Up   = "000028_recitation_range_across_surahs.up.sql"
	migration028Down = "000028_recitation_range_across_surahs.down.sql"
)

// recitationRangeRows returns statements that store one range, as surah,
// from_ayah, to_surah_id, and to_ayah, in each table of migration 000028.
func recitationRangeRows(t *testing.T, f *staffPeriodFixture) map[string]func(from, to string) string {
	t.Helper()
	entry := f.completedEntry(t, f.owner)
	f.exec(t, `INSERT INTO memorization_progress (student_id, circle_id, session_id, queue_entry_id, surah_id, surah_name, from_ayah, to_ayah, type, date)
		SELECT e.student_id, $2::uuid, q.session_id, e.id, 1, 'Al-Fatihah', 1, 7, 'revision', NOW()
		FROM recitation_queue_entries e JOIN recitation_queue q ON q.id = e.queue_id WHERE e.id = $1::uuid`, entry, f.circle)
	rows := map[string]func(from, to string) string{}
	for _, table := range []string{"recitation_queue", "memorization_progress"} {
		rows[table] = func(from, to string) string {
			return `UPDATE ` + table + ` SET (surah_id, from_ayah) = (` + from + `), (to_surah_id, to_ayah) = (` + to + `)`
		}
	}
	return rows
}

func TestRecitationRangeMigration_ChecksBothTables(t *testing.T) {
	f := newStaffPeriodFixture(t)
	f.migrate(t, migration025Up)
	rows := recitationRangeRows(t, f)
	f.migrate(t, migration028Up)
	for table, update := range rows {
		for _, tc := range []struct{ name, from, to, code string }{
			{"one Surah", `1, 2`, `NULL, 5`, ""},
			{"one Ayah", `1, 2`, `NULL, 2`, ""},
			{"across Surahs", `78, 1`, `114, 6`, ""},
			{"end Ayah below the start Ayah", `78, 30`, `79, 20`, ""},
			{"end before the start in one Surah", `1, 5`, `NULL, 4`, "23514"},
			{"same Surah stored twice", `1, 1`, `1, 5`, "23514"},
			{"end Surah before the start", `79, 1`, `78, 5`, "23514"},
			{"start Ayah zero", `78, 0`, `79, 5`, "23514"},
			{"end Ayah zero", `78, 1`, `79, 0`, "23514"},
			{"unknown end Surah", `78, 1`, `115, 1`, "23503"},
		} {
			t.Run(table+"/"+tc.name, func(t *testing.T) {
				_, err := f.pool.Exec(context.Background(), update(tc.from, tc.to))
				if tc.code == "" && err != nil {
					t.Fatalf("valid range refused: %v", err)
				}
				if tc.code != "" && !isPgErrorCode(t, err, tc.code) {
					t.Fatalf("error = %v, want code %s", err, tc.code)
				}
			})
		}
	}
}

func TestRecitationRangeMigration_DownRefusesWhileALongRangeExists(t *testing.T) {
	down, err := os.ReadFile(filepath.Join("..", "..", "migrations", migration028Down))
	if err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"recitation_queue", "memorization_progress"} {
		t.Run(table, func(t *testing.T) {
			f := newStaffPeriodFixture(t)
			f.migrate(t, migration025Up)
			update := recitationRangeRows(t, f)[table]
			f.migrate(t, migration028Up)
			f.exec(t, update(`78, 1`, `114, 6`))
			if _, err := f.pool.Exec(context.Background(), string(down)); !isPgErrorCode(t, err, "P0001") {
				t.Fatalf("down migration error = %v, want refusal", err)
			}
			if got := f.id(t, `SELECT to_surah_id::text FROM `+table); got != "114" {
				t.Fatalf("refused down migration left end Surah %s", got)
			}

			f.exec(t, update(`1, 1`, `NULL, 7`))
			f.migrate(t, migration028Down)
			if got := f.id(t, `SELECT surah_id || ':' || from_ayah || '-' || to_ayah FROM `+table); got != "1:1-7" {
				t.Fatalf("range after down = %s, want 1:1-7", got)
			}
			f.migrate(t, migration028Up)
			f.exec(t, update(`78, 1`, `114, 6`))
		})
	}
}
