package main

import apirouter "github.com/KarimMFadel/halaqaty/backend/internal/api"

const (
	routeCircleSessionsGet        = apirouter.RouteCircleSessionsGet
	routeCircleSessionsCreate     = apirouter.RouteCircleSessionsCreate
	routeSessionStart             = apirouter.RouteSessionStart
	routeSessionJoin              = apirouter.RouteSessionJoin
	routeSessionLeave             = apirouter.RouteSessionLeave
	routeSessionEnd               = apirouter.RouteSessionEnd
	routeSessionLock              = apirouter.RouteSessionLock
	routeSessionParticipantsGet   = apirouter.RouteSessionParticipantsGet
	routeSessionMuteAll           = apirouter.RouteSessionMuteAll
	routeSessionParticipantMute   = apirouter.RouteSessionParticipantMute
	routeSessionSpeakRequest      = apirouter.RouteSessionSpeakRequest
	routeSessionParticipantRemove = apirouter.RouteSessionParticipantRemove
	routeRealtimeTicketsCreate    = apirouter.RouteRealtimeTicketsCreate
	routeWebhookLiveKit           = apirouter.RouteWebhookLiveKit

	routeCircleMessagesGet    = apirouter.RouteCircleMessagesGet
	routeCircleMessagesSend   = apirouter.RouteCircleMessagesSend
	routeCircleMessagesSearch = apirouter.RouteCircleMessagesSearch
	routeCircleMessagesPinned = apirouter.RouteCircleMessagesPinned
	routeCircleMessagePin     = apirouter.RouteCircleMessagePin
	routeCircleMessageUnpin   = apirouter.RouteCircleMessageUnpin

	routeUploadsVoice    = apirouter.RouteUploadsVoice
	routeUploadsImage    = apirouter.RouteUploadsImage
	routeUploadsFile     = apirouter.RouteUploadsFile
	routeMessageMediaURL = apirouter.RouteMessageMediaURL

	routeCircleSchedulesGet          = apirouter.RouteCircleSchedulesGet
	routeCircleSchedulesCreate       = apirouter.RouteCircleSchedulesCreate
	routeCircleScheduleChange        = apirouter.RouteCircleScheduleChange
	routeScheduleOccurrenceChange    = apirouter.RouteScheduleOccurrenceChange
	routeScheduleOccurrenceStart     = apirouter.RouteScheduleOccurrenceStart
	routeCirclePlannedSessionsCreate = apirouter.RouteCirclePlannedSessionsCreate
	routeSessionPlannedDetailsChange = apirouter.RouteSessionPlannedDetailsChange
	routeCalendarMeGet               = apirouter.RouteCalendarMeGet
	routeHomeMeGet                   = apirouter.RouteHomeMeGet
	routeSessionAttendanceGet        = apirouter.RouteSessionAttendanceGet
	routeSessionAttendanceCorrect    = apirouter.RouteSessionAttendanceCorrect

	// F-007 student progress.
	routeMyProgressGet          = apirouter.RouteMyProgressGet
	routeMySurahProgressGet     = apirouter.RouteMySurahProgressGet
	routeMyRecitationGet        = apirouter.RouteMyRecitationGet
	routeMySessionsHistoryGet   = apirouter.RouteMySessionsHistoryGet
	routeMyCirclesHistoryGet    = apirouter.RouteMyCirclesHistoryGet
	routeMyProgressStatsGet     = apirouter.RouteMyProgressStatsGet
	routeMyDivisionProgressGet  = apirouter.RouteMyDivisionProgressGet
	routeQuranDivisionsList     = apirouter.RouteQuranDivisionsList
	routeFormerStaffCirclesGet  = apirouter.RouteFormerStaffCirclesGet
	routeCircleProgressGet      = apirouter.RouteCircleProgressGet
	routeCircleSurahInsightsGet = apirouter.RouteCircleSurahInsightsGet
	routeSessionRecitationsList = apirouter.RouteSessionRecitationsList
	routeCircleUserProgressGet  = apirouter.RouteCircleUserProgressGet
	routeCircleUserSessionsGet  = apirouter.RouteCircleUserSessionsGet
	routeCircleUserSurahGet     = apirouter.RouteCircleUserSurahGet
	routeCircleUserDivisionsGet = apirouter.RouteCircleUserDivisionsGet
	routeCircleUserStatsGet     = apirouter.RouteCircleUserStatsGet
	routeSurahAssessmentCreate  = apirouter.RouteSurahAssessmentCreate

	// F-021 next assignment.
	routeMyAssignmentsList       = apirouter.RouteMyAssignmentsList
	routeCircleAssignmentsList   = apirouter.RouteCircleAssignmentsList
	routeStudentAssignmentUpdate = apirouter.RouteStudentAssignmentUpdate

	// F-007 excuse requests.
	routeExcuseRequestsList  = apirouter.RouteExcuseRequestsList
	routeExcuseRequestCreate = apirouter.RouteExcuseRequestCreate
	routeExcuseRequestGet    = apirouter.RouteExcuseRequestGet
	routeExcuseRequestUpdate = apirouter.RouteExcuseRequestUpdate
	routeExcuseRequestDecide = apirouter.RouteExcuseRequestDecide
)
