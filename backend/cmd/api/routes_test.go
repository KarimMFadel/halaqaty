package main

import "testing"

// TestF005RouteConstantsMatchContract pins every F-005 route constant to the
// method and path of its operation in the canonical OpenAPI contract
// (docs/contracts/openapi.yaml, server base /api/v1 — not the feature-local
// specs/ copy, which may lag until T055 syncs it). Wiring is T021/T034.
func TestF005RouteConstantsMatchContract(t *testing.T) {
	tests := []struct {
		operationID string
		route       string
		want        string
	}{
		{operationID: "listCircleSessions", route: routeCircleSessionsGet, want: "GET /api/v1/circles/{circleId}/sessions"},
		{operationID: "createCircleSession", route: routeCircleSessionsCreate, want: "POST /api/v1/circles/{circleId}/sessions"},
		{operationID: "startSession", route: routeSessionStart, want: "POST /api/v1/sessions/{sessionId}/start"},
		{operationID: "joinSession", route: routeSessionJoin, want: "POST /api/v1/sessions/{sessionId}/join"},
		{operationID: "leaveSession", route: routeSessionLeave, want: "POST /api/v1/sessions/{sessionId}/leave"},
		{operationID: "endSession", route: routeSessionEnd, want: "POST /api/v1/sessions/{sessionId}/end"},
		{operationID: "setSessionLock", route: routeSessionLock, want: "POST /api/v1/sessions/{sessionId}/lock"},
		{operationID: "listSessionParticipants", route: routeSessionParticipantsGet, want: "GET /api/v1/sessions/{sessionId}/participants"},
		{operationID: "muteAllSessionParticipants", route: routeSessionMuteAll, want: "POST /api/v1/sessions/{sessionId}/participants/mute-all"},
		{operationID: "muteSessionParticipant", route: routeSessionParticipantMute, want: "POST /api/v1/sessions/{sessionId}/participants/{userId}/mute"},
		{operationID: "requestParticipantToSpeak", route: routeSessionSpeakRequest, want: "POST /api/v1/sessions/{sessionId}/participants/{userId}/speak-request"},
		{operationID: "removeSessionParticipant", route: routeSessionParticipantRemove, want: "POST /api/v1/sessions/{sessionId}/participants/{userId}/remove"},
		{operationID: "createRealtimeTicket", route: routeRealtimeTicketsCreate, want: "POST /api/v1/realtime/tickets"},
		{operationID: "receiveLiveKitWebhook", route: routeWebhookLiveKit, want: "POST /api/v1/webhooks/livekit"},
	}

	seen := make(map[string]string, len(tests))
	for _, tt := range tests {
		if tt.route != tt.want {
			t.Errorf("%s: got %q, want %q", tt.operationID, tt.route, tt.want)
		}
		if prev, dup := seen[tt.route]; dup {
			t.Errorf("duplicate route constant %q used by %s and %s", tt.route, prev, tt.operationID)
		}
		seen[tt.route] = tt.operationID
	}
	if len(tests) != 14 {
		t.Fatalf("contract coverage: got %d F-005 operations, want 14", len(tests))
	}
}

// TestF004RouteConstantsMatchContract pins every wired F-004 US1/US3 route
// constant to the method and path of its operation in the canonical OpenAPI
// contract (docs/contracts/openapi.yaml, server base /api/v1). Remaining
// F-004 operations are wired with their own stories.
func TestF004RouteConstantsMatchContract(t *testing.T) {
	tests := []struct {
		operationID string
		route       string
		want        string
	}{
		{operationID: "listCircleMessages", route: routeCircleMessagesGet, want: "GET /api/v1/circles/{circleId}/messages"},
		{operationID: "sendCircleMessage", route: routeCircleMessagesSend, want: "POST /api/v1/circles/{circleId}/messages"},
		{operationID: "uploadVoice", route: routeUploadsVoice, want: "POST /api/v1/uploads/voice"},
		{operationID: "uploadImage", route: routeUploadsImage, want: "POST /api/v1/uploads/image"},
		{operationID: "uploadFile", route: routeUploadsFile, want: "POST /api/v1/uploads/file"},
		{operationID: "renewMessageMediaUrl", route: routeMessageMediaURL, want: "POST /api/v1/messages/{messageId}/media-url"},
	}

	seen := make(map[string]string, len(tests))
	for _, tt := range tests {
		if tt.route != tt.want {
			t.Errorf("%s: got %q, want %q", tt.operationID, tt.route, tt.want)
		}
		if prev, dup := seen[tt.route]; dup {
			t.Errorf("duplicate route constant %q used by %s and %s", tt.route, prev, tt.operationID)
		}
		seen[tt.route] = tt.operationID
	}
	if len(tests) != 6 {
		t.Fatalf("contract coverage: got %d F-004 US1/US3 operations, want 6", len(tests))
	}
}

func TestF021RouteConstantsMatchContract(t *testing.T) {
	tests := []struct{ operationID, route, want string }{
		{"listMyAssignments", routeMyAssignmentsList, "GET /api/v1/students/me/assignments"},
		{"listCircleAssignments", routeCircleAssignmentsList, "GET /api/v1/circles/{circleId}/assignments"},
		{"updateStudentAssignment", routeStudentAssignmentUpdate, "PATCH /api/v1/circles/{circleId}/assignments/{userId}"},
	}
	for _, tt := range tests {
		if tt.route != tt.want {
			t.Errorf("%s route = %q, want %q", tt.operationID, tt.route, tt.want)
		}
	}
}

func TestF007RouteConstantsMatchContract(t *testing.T) {
	tests := []struct{ operationID, route, want string }{
		{"getMyProgress", routeMyProgressGet, "GET /api/v1/students/me/progress"},
		{"getMySurahProgress", routeMySurahProgressGet, "GET /api/v1/students/me/progress/surahs/{surahId}"},
		{"getMyRecitation", routeMyRecitationGet, "GET /api/v1/students/me/recitations/{recitationId}"},
		{"getMySessionsHistory", routeMySessionsHistoryGet, "GET /api/v1/students/me/sessions/history"},
		{"getMyCirclesHistory", routeMyCirclesHistoryGet, "GET /api/v1/students/me/circles/history"},
		{"getMyProgressStats", routeMyProgressStatsGet, "GET /api/v1/students/me/progress/stats"},
		{"getMyDivisionProgress", routeMyDivisionProgressGet, "GET /api/v1/students/me/progress/divisions"},
		{"getCircleUserDivisionProgress", routeCircleUserDivisionsGet, "GET /api/v1/circles/{circleId}/progress/{userId}/divisions"},
		{"listQuranDivisions", routeQuranDivisionsList, "GET /api/v1/quran/divisions"},
		{"listFormerStaffCircles", routeFormerStaffCirclesGet, "GET /api/v1/progress/former-circles"},
		{"getCircleProgress", routeCircleProgressGet, "GET /api/v1/circles/{circleId}/progress"},
		{"getCircleSurahInsights", routeCircleSurahInsightsGet, "GET /api/v1/circles/{circleId}/surah-insights"},
		{"listSessionRecitations", routeSessionRecitationsList, "GET /api/v1/circles/{circleId}/sessions/{sessionId}/recitations"},
		{"getCircleUserProgress", routeCircleUserProgressGet, "GET /api/v1/circles/{circleId}/progress/{userId}"},
		{"getCircleUserSessions", routeCircleUserSessionsGet, "GET /api/v1/circles/{circleId}/progress/{userId}/sessions"},
		{"getCircleUserSurahProgress", routeCircleUserSurahGet, "GET /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}"},
		{"getCircleUserStats", routeCircleUserStatsGet, "GET /api/v1/circles/{circleId}/progress/{userId}/stats"},
		{"createSurahAssessment", routeSurahAssessmentCreate, "POST /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}/assessments"},
		{"listExcuseRequests", routeExcuseRequestsList, "GET /api/v1/circles/{circleId}/excuse-requests"},
		{"createExcuseRequest", routeExcuseRequestCreate, "POST /api/v1/circles/{circleId}/excuse-requests"},
		{"getExcuseRequest", routeExcuseRequestGet, "GET /api/v1/excuse-requests/{requestId}"},
		{"updateExcuseRequest", routeExcuseRequestUpdate, "PATCH /api/v1/excuse-requests/{requestId}"},
		{"decideExcuseRequest", routeExcuseRequestDecide, "POST /api/v1/excuse-requests/{requestId}/decisions"},
	}
	for _, tt := range tests {
		if tt.route != tt.want {
			t.Errorf("%s: got %q, want %q", tt.operationID, tt.route, tt.want)
		}
	}
}

// TestF006RouteConstantsMatchContract pins every F-006 route constant to the
// method and path of its operation in the canonical OpenAPI contract
// (docs/contracts/openapi.yaml, server base /api/v1 — the feature-local
// specs/ copy is synchronized at path/method parity by T004). Wiring arrives
// with T021/T034/T045/T052; Phase 2 registers no F-006 handlers.
func TestF006RouteConstantsMatchContract(t *testing.T) {
	tests := []struct {
		operationID string
		route       string
		want        string
	}{
		{operationID: "listCircleSchedules", route: routeCircleSchedulesGet, want: "GET /api/v1/circles/{circleId}/schedules"},
		{operationID: "createCircleSchedule", route: routeCircleSchedulesCreate, want: "POST /api/v1/circles/{circleId}/schedules"},
		{operationID: "changeCircleSchedule", route: routeCircleScheduleChange, want: "PATCH /api/v1/circles/{circleId}/schedules/{scheduleId}"},
		{operationID: "changeScheduleOccurrence", route: routeScheduleOccurrenceChange, want: "PATCH /api/v1/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}"},
		{operationID: "startPlannedOccurrence", route: routeScheduleOccurrenceStart, want: "POST /api/v1/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}/start"},
		{operationID: "createOneOffPlannedSession", route: routeCirclePlannedSessionsCreate, want: "POST /api/v1/circles/{circleId}/planned-sessions"},
		{operationID: "changeOneOffPlannedSession", route: routeSessionPlannedDetailsChange, want: "PATCH /api/v1/sessions/{sessionId}/planned-details"},
		{operationID: "getMyCalendarMonth", route: routeCalendarMeGet, want: "GET /api/v1/calendar/me"},
		{operationID: "getSessionAttendance", route: routeSessionAttendanceGet, want: "GET /api/v1/sessions/{sessionId}/attendance"},
		{operationID: "correctSessionAttendance", route: routeSessionAttendanceCorrect, want: "PATCH /api/v1/sessions/{sessionId}/attendance/{userId}"},
	}

	seen := make(map[string]string, len(tests))
	for _, tt := range tests {
		if tt.route != tt.want {
			t.Errorf("%s: got %q, want %q", tt.operationID, tt.route, tt.want)
		}
		if prev, dup := seen[tt.route]; dup {
			t.Errorf("duplicate route constant %q used by %s and %s", tt.route, prev, tt.operationID)
		}
		seen[tt.route] = tt.operationID
	}
	if len(tests) != 10 {
		t.Fatalf("contract coverage: got %d F-006 operations, want 10", len(tests))
	}
}

func TestF024RouteConstantsMatchContract(t *testing.T) {
	if want := "GET /api/v1/users/me/home"; routeHomeMeGet != want {
		t.Fatalf("getMyHome = %q, want %q", routeHomeMeGet, want)
	}
}
