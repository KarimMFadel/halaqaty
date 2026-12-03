package queue

import "testing"

func TestProjectedEventID_PromptTypes_MatchesUUIDv5Vectors(t *testing.T) {
	const parentID = "12345678-1234-5678-9abc-def012345678"
	const recipientID = "87654321-4321-8765-abcd-0123456789ab"

	tests := []struct {
		eventType string
		want      string
	}{
		{"queue.next_soon", "9b07ecd4-5ae6-57f3-acab-ded9fe4aa065"},
		{"queue.your_turn", "7d745f48-9d40-55f5-b837-f6547e44e200"},
	}
	for _, tt := range tests {
		t.Run(tt.eventType, func(t *testing.T) {
			if got := projectedEventID(parentID, tt.eventType, recipientID); got != tt.want {
				t.Fatalf("projectedEventID() = %q, want %q", got, tt.want)
			}
		})
	}
}
