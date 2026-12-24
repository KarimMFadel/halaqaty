//go:build integration

package integration

import (
	"context"
	"os"
	"path/filepath"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
)

const insertAssignment = `INSERT INTO next_assignments (circle_id, student_id, part, surah_id, from_ayah, to_surah_id, to_ayah) VALUES ($1::uuid, $2::uuid, `

func TestNextAssignmentsMigration_ChecksRows(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	teacher, student, stranger := f.User("Teacher"), f.User("Student"), f.User("Stranger")
	circle := f.Circle("Circle", teacher)
	f.Join(circle, student, "student")
	for _, tc := range []struct{ name, person, values, code string }{
		{"one Surah", student, `'new_memorization', 67, 1, NULL, 15)`, ""},
		{"across Surahs", student, `'revision', 78, 30, 79, 20)`, ""},
		{"same part twice", student, `'new_memorization', 67, 1, NULL, 15)`, "23505"},
		{"test is not a part", student, `'test', 67, 1, NULL, 15)`, "23514"},
		{"end before the start", student, `'old_revision', 67, 5, NULL, 4)`, "23514"},
		{"same Surah stored twice", student, `'old_revision', 67, 1, 67, 5)`, "23514"},
		{"unknown Surah", student, `'old_revision', 115, 1, NULL, 1)`, "23503"},
		{"not a member", stranger, `'old_revision', 67, 1, NULL, 15)`, "23503"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, err := f.Pool.Exec(context.Background(), insertAssignment+tc.values, circle, tc.person)
			if tc.code == "" && err != nil {
				t.Fatalf("valid row refused: %v", err)
			}
			if tc.code != "" && !isPgErrorCode(t, err, tc.code) {
				t.Fatalf("error = %v, want code %s", err, tc.code)
			}
		})
	}
}

func TestNextAssignmentsMigration_GoesDownAndUpAgain(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	for _, direction := range []struct {
		name    string
		present bool
	}{{"down", false}, {"up", true}} {
		sql, err := os.ReadFile(filepath.Join("..", "..", "migrations", "000043_next_assignments."+direction.name+".sql"))
		if err != nil {
			t.Fatal(err)
		}
		f.Exec(string(sql))
		var present bool
		if err := f.Pool.QueryRow(context.Background(), `SELECT to_regclass('next_assignments') IS NOT NULL`).Scan(&present); err != nil || present != direction.present {
			t.Fatalf("after %s: table present %v, %v; want %v", direction.name, present, err, direction.present)
		}
	}
}
