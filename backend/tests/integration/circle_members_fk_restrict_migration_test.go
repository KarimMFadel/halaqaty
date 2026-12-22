//go:build integration

package integration

import (
	"context"
	"testing"

	"github.com/jackc/pgx/v5/pgxpool"
)

// A database that had a legacy circles table before 000011 kept the CASCADE
// key, because 000014 skips when any circle_id key exists. 000036 must leave
// only the RESTRICT key in both that case and a fresh database.
func TestCircleMembersFKRestrictMigration(t *testing.T) {
	for _, legacy := range []bool{false, true} {
		name := "fresh"
		if legacy {
			name = "legacy cascade"
		}
		t.Run(name, func(t *testing.T) {
			ctx := context.Background()
			pool := openPool(t, ctx)
			defer pool.Close()
			conn := acquireConn(t, pool, ctx)
			defer conn.Release()

			schema := uniqueSchemaName(t)
			createSchema(t, conn, ctx, schema)
			defer dropSchema(t, pool, ctx, schema)

			for _, migration := range []string{
				"000010_auth_roles_profile.up.sql",
				"000011_auth_roles_profile_alignment.up.sql",
				"000012_auth_profiles_display_name.up.sql",
				"000013_create_circles.up.sql",
				"000014_circle_members_circle_fk.up.sql",
			} {
				runMigrationFile(t, conn, ctx, migration)
			}
			if legacy {
				if _, err := conn.Exec(ctx, `
					ALTER TABLE circle_members DROP CONSTRAINT fk_circle_members_circle_id_000014;
					ALTER TABLE circle_members ADD CONSTRAINT fk_circle_members_circle_id_000011
						FOREIGN KEY (circle_id) REFERENCES circles(id) ON DELETE CASCADE`); err != nil {
					t.Fatalf("simulate legacy cascade key: %v", err)
				}
			}

			runMigrationFile(t, conn, ctx, "000036_circle_members_fk_restrict.up.sql")
			assertOnlyRestrictCircleKey(t, conn, ctx, schema)

			// Replaying is harmless.
			runMigrationFile(t, conn, ctx, "000036_circle_members_fk_restrict.up.sql")
			assertOnlyRestrictCircleKey(t, conn, ctx, schema)
		})
	}
}

func assertOnlyRestrictCircleKey(t *testing.T, conn *pgxpool.Conn, ctx context.Context, schema string) {
	t.Helper()
	rows, err := conn.Query(ctx, `
		SELECT rc.constraint_name, rc.delete_rule
		FROM information_schema.referential_constraints rc
		JOIN information_schema.key_column_usage kcu
		  ON kcu.constraint_name = rc.constraint_name
		 AND kcu.constraint_schema = rc.constraint_schema
		WHERE rc.constraint_schema = $1
		  AND kcu.table_name = 'circle_members'
		  AND kcu.column_name = 'circle_id'`, schema)
	if err != nil {
		t.Fatalf("read circle_id keys: %v", err)
	}
	defer rows.Close()
	got := map[string]string{}
	for rows.Next() {
		var name, rule string
		if err := rows.Scan(&name, &rule); err != nil {
			t.Fatalf("scan circle_id key: %v", err)
		}
		got[name] = rule
	}
	if err := rows.Err(); err != nil {
		t.Fatalf("iterate circle_id keys: %v", err)
	}
	if len(got) != 1 || got["fk_circle_members_circle_id_000014"] != "RESTRICT" {
		t.Fatalf("circle_members.circle_id keys: got %v, want only fk_circle_members_circle_id_000014 RESTRICT", got)
	}
}
