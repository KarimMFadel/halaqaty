package scheduling

import "time"

// ReminderEligibility is the stable occurrence and timing data F-008 can use
// to decide whether to deliver a configured reminder. Series occurrences set
// ScheduleID, OriginalLocalDate and Version; one-off planned sessions set
// SessionID only.
type ReminderEligibility struct {
	SessionID         string
	ScheduleID        string
	OriginalLocalDate time.Time
	Version           int
	StartsAt          time.Time
	Offset            time.Duration
	NotifyAt          time.Time
}

// EligibleReminders derives reminder times for a current, uncancelled
// occurrence. Delivery, preferences, and reminder history belong to F-008.
func EligibleReminders(revisions []RevisionRecord, occurrence Occurrence, cancelled bool, offsets []time.Duration) ([]ReminderEligibility, error) {
	if cancelled {
		return nil, nil
	}
	date := civilOf(occurrence.OriginalLocalDate)
	revision, ok := reminderRevision(revisions, occurrence.ScheduleID, occurrence.Version, date)
	if !ok {
		return nil, nil
	}
	zone, err := LoadLocation(revision.Timezone)
	if err != nil {
		return nil, err
	}
	startsAt, _, err := ResolveIntervalUTC(zone, date, revision.StartLocalTime, revision.DurationMinutes)
	if err != nil {
		return nil, err
	}

	result := make([]ReminderEligibility, 0, len(offsets))
	for _, offset := range offsets {
		if offset <= 0 {
			continue
		}
		result = append(result, ReminderEligibility{
			ScheduleID:        occurrence.ScheduleID,
			OriginalLocalDate: date,
			Version:           occurrence.Version,
			StartsAt:          startsAt,
			Offset:            offset,
			NotifyAt:          startsAt.Add(-offset),
		})
	}
	return result, nil
}

func reminderRevision(revisions []RevisionRecord, scheduleID string, version int, date time.Time) (RevisionRecord, bool) {
	var selectedRecords []RevisionRecord
	for _, revision := range revisions {
		if revision.ScheduleID == scheduleID {
			selectedRecords = append(selectedRecords, revision)
		}
	}
	values := revisionValues(selectedRecords)
	current, ok := SelectRevision(values, date)
	if !ok || current.Version != version || len(current.OccurrenceDates(date, date)) == 0 {
		return RevisionRecord{}, false
	}
	return revisionFor(selectedRecords, version)
}

// OneOffPlannedState is the reminder-relevant state of one one-off planned
// session: its planned start, F-005 lifecycle status and F-006 cancellation.
type OneOffPlannedState struct {
	SessionID string
	StartsAt  time.Time
	Status    string
	Started   bool
	Cancelled bool
}

// EligibleOneOffReminders derives reminder times for a one-off planned
// session that is still scheduled, not started and not cancelled.
func EligibleOneOffReminders(state OneOffPlannedState, offsets []time.Duration) []ReminderEligibility {
	if state.Status != "scheduled" || state.Started || state.Cancelled {
		return nil
	}
	result := make([]ReminderEligibility, 0, len(offsets))
	for _, offset := range offsets {
		if offset <= 0 {
			continue
		}
		result = append(result, ReminderEligibility{
			SessionID: state.SessionID,
			StartsAt:  state.StartsAt,
			Offset:    offset,
			NotifyAt:  state.StartsAt.Add(-offset),
		})
	}
	return result
}

// OneOffReminderStillEligible reanswers eligibility for one stored one-off
// reminder: the plan must still start at plannedStart (a moved plan
// supersedes the reminder) and must still be unstarted and uncancelled.
func OneOffReminderStillEligible(state OneOffPlannedState, plannedStart time.Time, offset time.Duration) bool {
	return state.StartsAt.Equal(plannedStart) && len(EligibleOneOffReminders(state, []time.Duration{offset})) == 1
}
