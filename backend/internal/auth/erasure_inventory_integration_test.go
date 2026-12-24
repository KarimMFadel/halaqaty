//go:build integration

package auth_test

import (
	"context"
	"slices"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/jackc/pgx/v5"
)

// erasureRule says what erasure does with each column of one table, on the
// rows that belong to the erased person.
type erasureRule struct {
	// rowsDeleted means the person's rows go, whatever columns they have.
	rowsDeleted bool
	// erase lists columns cleared or neutralized for everybody.
	erase string
	// unlessNameKept lists columns cleared only without a kept name (FR-055).
	unlessNameKept string
	// keep lists columns that hold no personal text, or text about others.
	keep string
}

// erasureInventory covers every table, not only those with a foreign key to
// users: some tables hold a user ID without one. The reasons are in the
// "Erasure inventory" of specs/001-auth-roles-profile/data-model.md; add a new
// column there too.
var erasureInventory = map[string]erasureRule{
	"users":    {erase: "firebase_uid email terms_version terms_accepted_at is_staff", keep: "id created_at updated_at deleted_at erase_after erased_at keep_name closed_by_staff_at"},
	"profiles": {erase: "full_name country phone bio avatar_url completed_at preferred_language timezone birth_year", unlessNameKept: "display_name", keep: "user_id created_at updated_at"},

	"user_sessions":                {rowsDeleted: true},
	"device_tokens":                {rowsDeleted: true},
	"notifications":                {rowsDeleted: true},
	"notification_device_attempts": {rowsDeleted: true},
	"notification_preferences":     {rowsDeleted: true},

	"messages":                   {erase: "content search_vector is_pinned pinned_at", keep: "id circle_id dm_recipient_id sender_id idempotency_key message_type upload_id reply_to_id pinned_by sent_at deleted_at"},
	"chat_uploads":               {erase: "original_file_name state", keep: "id uploader_id authorization_circle_id dm_peer_id object_key mime_type size_bytes duration_seconds created_at updated_at purged_at"},
	"message_reads":              {keep: "message_id user_id read_at"},
	"message_moderation_audits":  {keep: "id message_id circle_id actor_id action occurred_at"},
	"chat_event_outbox":          {keep: "event_id message_id event_type recipient_id available_at delivered_at attempt_count parked_at"},
	"circle_invitations":         {erase: "state", keep: "id circle_id inviter_user_id recipient_user_id role created_at resolved_at"},
	"circle_ownership_transfers": {erase: "state", keep: "id circle_id from_user_id to_user_id created_at expires_at resolved_at"},
	"circle_join_requests":       {rowsDeleted: true},
	"next_assignments":           {rowsDeleted: true},
	"user_blocks":                {rowsDeleted: true},
	// Reports about the person are deleted; their own reports stay for staff
	// without their ID or note (OQ-077).
	"chat_reports": {erase: "reporter_user_id note", keep: "id reported_user_id message_id reason status created_at reviewed_at reporter_role outcome reviewed_by"},
	// About the person; what they decided as app staff stays (ADR-045).
	"account_actions": {rowsDeleted: true},
	// Holds no user ID. TestClosedPerson_DeletionAndEmailFingerprint covers it.
	"closed_email_fingerprints": {keep: "fingerprint created_at expires_at"},

	"memorization_progress":         {unlessNameKept: "notes", keep: "id student_id circle_id session_id queue_entry_id surah_id surah_name from_ayah to_surah_id to_ayah type grade date created_at updated_at"},
	"recitation_queue_entries":      {unlessNameKept: "teacher_notes", keep: "id queue_id student_id position status grade version started_at completed_at resolved_by created_at updated_at"},
	"recitation_grade_changes":      {unlessNameKept: "previous_notes new_notes", keep: "id queue_entry_id previous_grade new_grade changed_by changed_at notes_erased"},
	"recitation_queue":              {keep: "id session_id round_number round_type surah_id from_ayah to_surah_id to_ayah grading_required lifecycle selected_entry_id version created_by created_at activated_at finalized_at"},
	"recitation_queue_preorder":     {keep: "queue_id student_id position added_by created_at"},
	"surah_assessments":             {keep: "id student_id circle_id surah_id outcome assessed_by assessed_at idempotency_key"},
	"queue_command_receipts":        {keep: "session_id actor_id idempotency_key command resource_id result_version created_at"},
	"queue_event_outbox":            {keep: "event_id session_id round_id event_type resource_id round_version event_metadata available_at delivered_at attempt_count parked_at source_event_at"},
	"queue_opt_out_requests":        {keep: "id queue_entry_id requested_by status decided_by requested_at decided_at idempotency_key"},
	"queue_prompt_occurrence_index": {keep: "projected_event_id parent_event_id occurrence_ordinal prompt_type recipient_id queue_entry_id invalidated_at"},

	"attendance_corrections":       {unlessNameKept: "reason", keep: "id session_id user_id actor_id at previous_status new_status excuse_decision_id"},
	"attendance_excuse_requests":   {erase: "reason", keep: "id circle_id student_id session_id schedule_id original_local_date status version submitted_at"},
	"attendance_excuse_decisions":  {keep: "id request_id decision decided_by decided_at"},
	"session_attendance":           {keep: "session_id user_id base_status effective_status first_presence_at roster_source finalized_at updated_at"},
	"session_participant_presence": {keep: "id session_id user_id first_joined_at last_joined_at last_left_at reconnect_count is_currently_present removed_at hand_raised_at"},

	"circles":              {keep: "id name teacher_id invite_code is_archived created_at updated_at description rules max_capacity is_private gender_restriction language grading_policy join_policy"},
	"circle_members":       {keep: "circle_id user_id role joined_at updated_at"},
	"circle_staff_periods": {keep: "id circle_id user_id role started_at ended_at source"},
	"sessions": {keep: "id circle_id created_by status scheduled_at actual_start actual_end end_reason media_mode media_room_ref is_locked participant_count created_at updated_at " +
		"queue_population_policy queue_finalization_policy queue_opt_out_policy queue_grade_visibility queue_grade_correction queue_policy_version"},
	"planned_session_details": {keep: "session_id schedule_id original_local_date title start_local_time end_local_time duration_minutes planned_end_at planning_timezone cancelled_at version"},
	"schedules":               {keep: "id circle_id created_by current_version stopped_from_local_date created_at updated_at"},
	"schedule_revisions": {keep: "schedule_id version effective_local_date mode title anchor_local_date start_local_time end_local_time duration_minutes timezone end_local_date " +
		"week_cadence weekdays interval_count interval_unit"},
	"schedule_selected_dates": {keep: "schedule_id revision local_date"},
	"schedule_occurrence_exceptions": {keep: "schedule_id original_local_date series_version version replacement_local_date replacement_start_local_time replacement_end_local_time " +
		"replacement_duration_minutes replacement_title cancelled_at updated_by created_at updated_at"},
	"schedule_request_replays": {keep: "actor_id idempotency_key command_fingerprint response_status response_resource_id created_at"},

	"quran_surahs":    {keep: "id name_arabic name_transliterated ayah_count"},
	"quran_divisions": {keep: "id surah_id from_ayah to_ayah juz_number hizb_number rub_number"},
}

// SC-009: a new column must not reach production without a decision about
// erasure.
func TestErasureInventory_CoversEveryColumn(t *testing.T) {
	f := testsupport.NewProgressFixture(t)
	rows, err := f.Pool.Query(context.Background(), `
		SELECT table_name::text, array_agg(column_name::text ORDER BY column_name)
		FROM information_schema.columns WHERE table_schema = current_schema() GROUP BY table_name`)
	if err != nil {
		t.Fatal(err)
	}
	type table struct {
		Name    string
		Columns []string
	}
	tables, err := pgx.CollectRows(rows, pgx.RowToStructByPos[table])
	if err != nil {
		t.Fatal(err)
	}
	seen := map[string]bool{}
	for _, table := range tables {
		seen[table.Name] = true
		rule, ok := erasureInventory[table.Name]
		if !ok {
			t.Errorf("table %s has no erasure rule", table.Name)
			continue
		}
		if rule.rowsDeleted {
			continue
		}
		decided := slices.Sorted(slices.Values(strings.Fields(rule.erase + " " + rule.unlessNameKept + " " + rule.keep)))
		slices.Sort(table.Columns)
		for _, column := range table.Columns {
			if !slices.Contains(decided, column) {
				t.Errorf("column %s.%s has no erasure rule", table.Name, column)
			}
		}
		if len(decided) != len(table.Columns) {
			t.Errorf("%s: the inventory lists %v, the schema has %v", table.Name, decided, table.Columns)
		}
	}
	for name := range erasureInventory {
		if !seen[name] {
			t.Errorf("the inventory names %s, which does not exist", name)
		}
	}
}
