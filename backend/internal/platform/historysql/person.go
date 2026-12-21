// Package historysql holds the one rule for naming people in history (FR-055,
// FR-056). A person erased without a kept name has no identity: history shows
// null for them, and lists of people leave them out.
//
// Every function takes the name of a user ID column, written as a literal in
// the calling query. A missing profile does not mean erased: open accounts may
// have none.
package historysql

// PersonShown is true while the person may be identified.
func PersonShown(column string) string {
	return `EXISTS (
    SELECT 1 FROM users person
    WHERE person.id = ` + column + ` AND (person.erased_at IS NULL OR person.keep_name))`
}

// PersonID is the user ID, or null when the person may not be identified.
func PersonID(column string) string {
	return `CASE WHEN ` + PersonShown(column) + ` THEN ` + column + ` END`
}

// PersonName is the display name, or null when the person may not be
// identified. A person who gave no name is a Member.
func PersonName(column string) string {
	return `CASE WHEN ` + PersonShown(column) + ` THEN COALESCE((
    SELECT COALESCE(NULLIF(BTRIM(named.display_name), ''), NULLIF(BTRIM(named.full_name), ''))
    FROM profiles named WHERE named.user_id = ` + column + `), 'Member') END`
}
