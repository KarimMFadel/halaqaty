package api

const (
	routeHealth  = "GET /health"
	routeMetrics = "GET /metrics"
)

const (
	routeAuthRegister       = "POST /api/v1/auth/register"
	routeAuthSessions       = "POST /api/v1/auth/sessions"
	routeAuthReactivation   = "POST /api/v1/auth/reactivation"
	routeAuthClosedDeletion = "POST /api/v1/auth/closed-account/deletion"
	routeAuthLogout         = "POST /api/v1/auth/logout"
	routeAuthLogoutAll      = "POST /api/v1/auth/logout-all"
	routeAuthMeGet          = "GET /api/v1/auth/me"
	routeAuthMePut          = "PUT /api/v1/auth/me"
	routeAuthMeTermsPut     = "PUT /api/v1/auth/me/terms"
	routeAuthMeDelete       = "DELETE /api/v1/auth/me"
	routeAuthMeDeactivation = "POST /api/v1/auth/me/deactivation"
	routeAuthMeClosure      = "GET /api/v1/auth/me/closure"
	routeAuthFcmTokenPost   = "POST /api/v1/auth/fcm-token"
	routeAuthFcmTokenDelete = "DELETE /api/v1/auth/fcm-token"
)

const (
	routeCirclesCreate            = "POST /api/v1/circles"
	routeCirclesList              = "GET /api/v1/circles"
	routeCirclesJoin              = "POST /api/v1/circles/join"
	routeCirclesDiscover          = "GET /api/v1/circles/discover"
	routeCircleJoin               = "POST /api/v1/circles/{circleId}/join"
	routeCircleGet                = "GET /api/v1/circles/{circleId}"
	routeCircleUpdate             = "PUT /api/v1/circles/{circleId}"
	routeCircleMembersGet         = "GET /api/v1/circles/{circleId}/members"
	routeCircleAssignRole         = "PUT /api/v1/circles/{circleId}/members/{userId}/role"
	routeCircleInvitationsGet     = "GET /api/v1/circles/{circleId}/invitations"
	routeCircleInvitationsPost    = "POST /api/v1/circles/{circleId}/invitations"
	routeCircleInvitationDelete   = "DELETE /api/v1/circles/{circleId}/invitations/{invitationId}"
	routeCircleInvitationAccept   = "POST /api/v1/circle-invitations/{invitationId}/accept"
	routeUserCircleInvitationsGet = "GET /api/v1/users/me/circle-invitations"

	routeCircleJoinRequestsGet    = "GET /api/v1/circles/{circleId}/join-requests"
	routeCircleJoinRequestAccept  = "POST /api/v1/circles/{circleId}/join-requests/{requestId}/accept"
	routeCircleJoinRequestDecline = "POST /api/v1/circles/{circleId}/join-requests/{requestId}/decline"
	routeMyCircleJoinRequestDel   = "DELETE /api/v1/circles/{circleId}/join-requests/mine"
	routeUserJoinRequestsGet      = "GET /api/v1/users/me/join-requests"

	routeOwnershipTransferPost     = "POST /api/v1/circles/{circleId}/ownership-transfer"
	routeOwnershipTransferDelete   = "DELETE /api/v1/circles/{circleId}/ownership-transfer"
	routeUserOwnershipTransfersGet = "GET /api/v1/users/me/ownership-transfers"
	routeOwnershipTransferAccept   = "POST /api/v1/ownership-transfers/{transferId}/accept"
	routeOwnershipTransferRefuse   = "POST /api/v1/ownership-transfers/{transferId}/refuse"
	routeCircleRemoveMember        = "DELETE /api/v1/circles/{circleId}/members/{userId}"
	routeCircleRefreshInvite       = "POST /api/v1/circles/{circleId}/invite-code/refresh"
	routeCircleArchive             = "DELETE /api/v1/circles/{circleId}"
	routeCircleLeave               = "POST /api/v1/circles/{circleId}/leave"
	routeCircleTakeover            = "POST /api/v1/circles/{circleId}/takeover"
	routeUsersSearch               = "GET /api/v1/users/search"
)

// F-005 live-session route patterns. Handler wiring arrives with T021/T034;
// these constants are the single source for the route strings.
const (
	routeCircleSessionsGet        = "GET /api/v1/circles/{circleId}/sessions"
	routeCircleSessionsCreate     = "POST /api/v1/circles/{circleId}/sessions"
	routeSessionStart             = "POST /api/v1/sessions/{sessionId}/start"
	routeSessionJoin              = "POST /api/v1/sessions/{sessionId}/join"
	routeSessionLeave             = "POST /api/v1/sessions/{sessionId}/leave"
	routeSessionEnd               = "POST /api/v1/sessions/{sessionId}/end"
	routeSessionLock              = "POST /api/v1/sessions/{sessionId}/lock"
	routeSessionParticipantsGet   = "GET /api/v1/sessions/{sessionId}/participants"
	routeSessionMuteAll           = "POST /api/v1/sessions/{sessionId}/participants/mute-all"
	routeSessionParticipantMute   = "POST /api/v1/sessions/{sessionId}/participants/{userId}/mute"
	routeSessionSpeakRequest      = "POST /api/v1/sessions/{sessionId}/participants/{userId}/speak-request"
	routeSessionParticipantRemove = "POST /api/v1/sessions/{sessionId}/participants/{userId}/remove"
	routeRealtimeTicketsCreate    = "POST /api/v1/realtime/tickets"
	routeWebhookLiveKit           = "POST " + pathWebhookLiveKit
	pathWebhookLiveKit            = "/api/v1/webhooks/livekit"
	routeRealtimeWebSocketPath    = "/api/v1/ws"
	routeRealtimeWebSocket        = "GET " + routeRealtimeWebSocketPath
)

const (
	RouteCircleSessionsGet        = routeCircleSessionsGet
	RouteCircleSessionsCreate     = routeCircleSessionsCreate
	RouteSessionStart             = routeSessionStart
	RouteSessionJoin              = routeSessionJoin
	RouteSessionLeave             = routeSessionLeave
	RouteSessionEnd               = routeSessionEnd
	RouteSessionLock              = routeSessionLock
	RouteSessionParticipantsGet   = routeSessionParticipantsGet
	RouteSessionMuteAll           = routeSessionMuteAll
	RouteSessionParticipantMute   = routeSessionParticipantMute
	RouteSessionSpeakRequest      = routeSessionSpeakRequest
	RouteSessionParticipantRemove = routeSessionParticipantRemove
	RouteRealtimeTicketsCreate    = routeRealtimeTicketsCreate
	RouteWebhookLiveKit           = routeWebhookLiveKit
)

const (
	routeSessionQueueGet            = "GET /api/v1/sessions/{sessionId}/queue"
	routeSessionQueueRoundsCreate   = "POST /api/v1/sessions/{sessionId}/queue/rounds"
	routeSessionQueueReset          = "POST /api/v1/sessions/{sessionId}/queue/reset"
	routeSessionQueueRoundFinish    = "POST /api/v1/sessions/{sessionId}/queue/rounds/{roundId}/finish"
	routeSessionQueueAdvance        = "POST /api/v1/sessions/{sessionId}/queue/advance"
	routeSessionQueueOrder          = "PUT /api/v1/sessions/{sessionId}/queue/order"
	routeSessionQueueEntryMove      = "POST /api/v1/sessions/{sessionId}/queue/entries/{entryId}/move"
	routeSessionQueueEntryStatus    = "PUT /api/v1/sessions/{sessionId}/queue/entries/{entryId}/status"
	routeSessionQueueEntryGrade     = "POST /api/v1/sessions/{sessionId}/queue/entries/{entryId}/grade"
	routeSessionQueuePolicy         = "PATCH /api/v1/sessions/{sessionId}/queue/policy"
	routeSessionQueueOptOut         = "POST /api/v1/sessions/{sessionId}/queue/opt-out"
	routeSessionQueueOptOutDecision = "POST /api/v1/sessions/{sessionId}/queue/opt-out-requests/{requestId}/decision"
)

// F-008 notification history/read-state route patterns. The read-all literal
// segment is more specific than {notificationId}/read, so the Go mux
// registers both without conflict.
const (
	routeNotificationPreferencesGet = "GET /api/v1/notifications/preferences"
	routeNotificationPreferencesPut = "PUT /api/v1/notifications/preferences"
	routeNotificationsGet           = "GET /api/v1/notifications"
	routeNotificationRead           = "PUT /api/v1/notifications/{notificationId}/read"
	routeNotificationsReadAll       = "PUT /api/v1/notifications/read-all"
)

// F-004 chat route patterns (US1 group list/send). The remaining F-004
// operations arrive with their own stories; these constants are the single
// source for the route strings.
const (
	routeCircleMessagesGet    = "GET /api/v1/circles/{circleId}/messages"
	routeCircleMessagesSend   = "POST /api/v1/circles/{circleId}/messages"
	routeCircleMessagesSearch = "GET /api/v1/circles/{circleId}/messages/search"
	routeCircleMessagesPinned = "GET /api/v1/circles/{circleId}/messages/pinned"
	routeCircleMessagePin     = "POST /api/v1/circles/{circleId}/messages/{messageId}/pin"
	routeCircleMessageUnpin   = "DELETE /api/v1/circles/{circleId}/messages/{messageId}/pin"
	routeCircleMessageDelete  = "DELETE /api/v1/circles/{circleId}/messages/{messageId}"
	routeCircleMessageRead    = "POST /api/v1/circles/{circleId}/messages/{messageId}/read"
	routeDirectMessageRead    = "POST /api/v1/dm/{userId}/messages/{messageId}/read"
	routeCircleMessagesRead   = "POST /api/v1/circles/{circleId}/messages/read"
	routeDirectMessagesRead   = "POST /api/v1/dm/{userId}/messages/read"
	routeDirectMessagesGet    = "GET /api/v1/dm/{userId}"
	routeDirectMessagesSend   = "POST /api/v1/dm/{userId}"
	routeDirectMessageDelete  = "DELETE /api/v1/dm/{userId}/messages/{messageId}"
)

// F-004 US3 chat-media route patterns. The bare upload paths select the
// route-specific 21 MB body-limit and 60-second timeout chain in
// Router.Handler; the method-scoped constants register the routes.
const (
	routeUploadsVoicePath = "/api/v1/uploads/voice"
	routeUploadsImagePath = "/api/v1/uploads/image"
	routeUploadsFilePath  = "/api/v1/uploads/file"
	routeUploadsVoice     = "POST " + routeUploadsVoicePath
	routeUploadsImage     = "POST " + routeUploadsImagePath
	routeUploadsFile      = "POST " + routeUploadsFilePath
	routeMessageMediaURL  = "POST /api/v1/messages/{messageId}/media-url"
)

// F-004 T102 report and block route patterns (ADR-042).
const (
	routeChatReportCreate = "POST /api/v1/reports"
	routeUserBlocksGet    = "GET /api/v1/users/me/blocks"
	routeUserBlockPut     = "PUT /api/v1/users/me/blocks/{userId}"
	routeUserBlockDelete  = "DELETE /api/v1/users/me/blocks/{userId}"
)

// F-022 report review, warnings, and closures.
const (
	routeStaffReportsGet      = "GET /api/v1/staff/reports"
	routeStaffReportGet       = "GET /api/v1/staff/reports/{reportId}"
	routeStaffReportDecide    = "POST /api/v1/staff/reports/{reportId}/decision"
	routeStaffActionReverse   = "POST /api/v1/staff/account-actions/{actionId}/reversal"
	routeMyWarningsGet        = "GET /api/v1/users/me/warnings"
	routeMyWarningAcknowledge = "POST /api/v1/users/me/warnings/{warningId}/acknowledgement"
)

// F-006 schedule/calendar/attendance route patterns. Handler wiring arrives
// with T021/T034/T045/T052; these constants are the single source for the
// route strings.
const (
	routeCircleSchedulesGet          = "GET /api/v1/circles/{circleId}/schedules"
	routeCircleSchedulesCreate       = "POST /api/v1/circles/{circleId}/schedules"
	routeCircleScheduleChange        = "PATCH /api/v1/circles/{circleId}/schedules/{scheduleId}"
	routeScheduleOccurrenceChange    = "PATCH /api/v1/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}"
	routeScheduleOccurrenceStart     = "POST /api/v1/circles/{circleId}/schedules/{scheduleId}/occurrences/{localDate}/start"
	routeCirclePlannedSessionsCreate = "POST /api/v1/circles/{circleId}/planned-sessions"
	routeSessionPlannedDetailsChange = "PATCH /api/v1/sessions/{sessionId}/planned-details"
	routeCalendarMeGet               = "GET /api/v1/calendar/me"
	routeHomeMeGet                   = "GET /api/v1/users/me/home"
	routeSessionAttendanceGet        = "GET /api/v1/sessions/{sessionId}/attendance"
	routeSessionAttendanceCorrect    = "PATCH /api/v1/sessions/{sessionId}/attendance/{userId}"
)

// F-007 excuse request routes.
const (
	routeExcuseRequestsList  = "GET /api/v1/circles/{circleId}/excuse-requests"
	routeExcuseRequestCreate = "POST /api/v1/circles/{circleId}/excuse-requests"
	routeExcuseRequestGet    = "GET /api/v1/excuse-requests/{requestId}"
	routeExcuseRequestUpdate = "PATCH /api/v1/excuse-requests/{requestId}"
	routeExcuseRequestDecide = "POST /api/v1/excuse-requests/{requestId}/decisions"
)

// Exported F-007 excuse route aliases consumed by the cmd/api route-parity
// composition tests.
const (
	RouteExcuseRequestsList  = routeExcuseRequestsList
	RouteExcuseRequestCreate = routeExcuseRequestCreate
	RouteExcuseRequestGet    = routeExcuseRequestGet
	RouteExcuseRequestUpdate = routeExcuseRequestUpdate
	RouteExcuseRequestDecide = routeExcuseRequestDecide
)

// F-007 student progress routes.
const (
	routeMyProgressGet          = "GET /api/v1/students/me/progress"
	routeMySurahProgressGet     = "GET /api/v1/students/me/progress/surahs/{surahId}"
	routeMyRecitationGet        = "GET /api/v1/students/me/recitations/{recitationId}"
	routeMySessionsHistoryGet   = "GET /api/v1/students/me/sessions/history"
	routeMyCirclesHistoryGet    = "GET /api/v1/students/me/circles/history"
	routeMyProgressStatsGet     = "GET /api/v1/students/me/progress/stats"
	routeMyDivisionProgressGet  = "GET /api/v1/students/me/progress/divisions"
	routeQuranDivisionsList     = "GET /api/v1/quran/divisions"
	routeFormerStaffCirclesGet  = "GET /api/v1/progress/former-circles"
	routeCircleProgressGet      = "GET /api/v1/circles/{circleId}/progress"
	routeCircleSurahInsightsGet = "GET /api/v1/circles/{circleId}/surah-insights"
	routeSessionRecitationsList = "GET /api/v1/circles/{circleId}/sessions/{sessionId}/recitations"
	routeCircleUserProgressGet  = "GET /api/v1/circles/{circleId}/progress/{userId}"
	routeCircleUserSessionsGet  = "GET /api/v1/circles/{circleId}/progress/{userId}/sessions"
	routeCircleUserSurahGet     = "GET /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}"
	routeCircleUserDivisionsGet = "GET /api/v1/circles/{circleId}/progress/{userId}/divisions"
	routeCircleUserStatsGet     = "GET /api/v1/circles/{circleId}/progress/{userId}/stats"
	routeSurahAssessmentCreate  = "POST /api/v1/circles/{circleId}/progress/{userId}/surahs/{surahId}/assessments"
)

// Exported F-007 progress route aliases consumed by the cmd/api route-parity
// composition tests.
const (
	RouteMyProgressGet          = routeMyProgressGet
	RouteMySurahProgressGet     = routeMySurahProgressGet
	RouteMyRecitationGet        = routeMyRecitationGet
	RouteMySessionsHistoryGet   = routeMySessionsHistoryGet
	RouteMyCirclesHistoryGet    = routeMyCirclesHistoryGet
	RouteMyProgressStatsGet     = routeMyProgressStatsGet
	RouteMyDivisionProgressGet  = routeMyDivisionProgressGet
	RouteQuranDivisionsList     = routeQuranDivisionsList
	RouteFormerStaffCirclesGet  = routeFormerStaffCirclesGet
	RouteCircleProgressGet      = routeCircleProgressGet
	RouteCircleSurahInsightsGet = routeCircleSurahInsightsGet
	RouteSessionRecitationsList = routeSessionRecitationsList
	RouteCircleUserProgressGet  = routeCircleUserProgressGet
	RouteCircleUserSessionsGet  = routeCircleUserSessionsGet
	RouteCircleUserSurahGet     = routeCircleUserSurahGet
	RouteCircleUserDivisionsGet = routeCircleUserDivisionsGet
	RouteCircleUserStatsGet     = routeCircleUserStatsGet
	RouteSurahAssessmentCreate  = routeSurahAssessmentCreate
)

// F-021 next assignment routes.
const (
	routeMyAssignmentsList       = "GET /api/v1/students/me/assignments"
	routeCircleAssignmentsList   = "GET /api/v1/circles/{circleId}/assignments"
	routeStudentAssignmentUpdate = "PATCH /api/v1/circles/{circleId}/assignments/{userId}"
)

// Exported F-021 route aliases consumed by the cmd/api route-parity composition
// tests.
const (
	RouteMyAssignmentsList       = routeMyAssignmentsList
	RouteCircleAssignmentsList   = routeCircleAssignmentsList
	RouteStudentAssignmentUpdate = routeStudentAssignmentUpdate
)

// Exported F-006 schedule/calendar/attendance route aliases consumed by the
// cmd/api route-parity composition tests.
const (
	RouteCircleSchedulesGet          = routeCircleSchedulesGet
	RouteCircleSchedulesCreate       = routeCircleSchedulesCreate
	RouteCircleScheduleChange        = routeCircleScheduleChange
	RouteScheduleOccurrenceChange    = routeScheduleOccurrenceChange
	RouteScheduleOccurrenceStart     = routeScheduleOccurrenceStart
	RouteCirclePlannedSessionsCreate = routeCirclePlannedSessionsCreate
	RouteSessionPlannedDetailsChange = routeSessionPlannedDetailsChange
	RouteCalendarMeGet               = routeCalendarMeGet
	RouteHomeMeGet                   = routeHomeMeGet
	RouteSessionAttendanceGet        = routeSessionAttendanceGet
	RouteSessionAttendanceCorrect    = routeSessionAttendanceCorrect
)

// Exported F-004 chat route aliases consumed by the cmd/api route-parity
// composition tests.
const (
	RouteCircleMessagesGet    = routeCircleMessagesGet
	RouteCircleMessagesSend   = routeCircleMessagesSend
	RouteCircleMessagesSearch = routeCircleMessagesSearch
	RouteCircleMessagesPinned = routeCircleMessagesPinned
	RouteCircleMessagePin     = routeCircleMessagePin
	RouteCircleMessageUnpin   = routeCircleMessageUnpin
	RouteCircleMessageDelete  = routeCircleMessageDelete
	RouteCircleMessageRead    = routeCircleMessageRead
	RouteDirectMessageRead    = routeDirectMessageRead
	RouteCircleMessagesRead   = routeCircleMessagesRead
	RouteDirectMessagesRead   = routeDirectMessagesRead
	RouteDirectMessagesGet    = routeDirectMessagesGet
	RouteDirectMessagesSend   = routeDirectMessagesSend
	RouteDirectMessageDelete  = routeDirectMessageDelete
	RouteUploadsVoice         = routeUploadsVoice
	RouteUploadsImage         = routeUploadsImage
	RouteUploadsFile          = routeUploadsFile
	RouteMessageMediaURL      = routeMessageMediaURL
	RouteChatReportCreate     = routeChatReportCreate
	RouteUserBlocksGet        = routeUserBlocksGet
	RouteUserBlockPut         = routeUserBlockPut
	RouteUserBlockDelete      = routeUserBlockDelete
)
