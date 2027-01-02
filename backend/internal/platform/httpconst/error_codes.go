package httpconst

const (
	// ErrorCodeUnauthorized is returned when credentials are missing or invalid.
	ErrorCodeUnauthorized = "ERR_UNAUTHORIZED"
	// ErrorCodeSessionMissing is returned when the X-Halaqaty-Session-ID header is missing.
	ErrorCodeSessionMissing = "ERR_SESSION_MISSING"
	// ErrorCodeSessionNotFound is returned when the supplied session ID does not exist.
	ErrorCodeSessionNotFound = "ERR_SESSION_NOT_FOUND"
	// ErrorCodeSessionExpired is returned when the session absolute or inactivity expiry has passed.
	ErrorCodeSessionExpired = "ERR_SESSION_EXPIRED"
	// ErrorCodeSessionRevoked is returned when the session has been explicitly revoked.
	ErrorCodeSessionRevoked = "ERR_SESSION_REVOKED"
	// ErrorCodeSessionUserMismatch is returned when the session does not belong to the bearer-derived user.
	ErrorCodeSessionUserMismatch = "ERR_SESSION_USER_MISMATCH"
	// ErrorCodeForbidden is returned when the caller lacks permission for the action.
	ErrorCodeForbidden = "ERR_FORBIDDEN"
	// ErrorCodeRateLimitExceeded is returned when a request or websocket budget is exhausted.
	ErrorCodeRateLimitExceeded = "ERR_RATE_LIMIT_EXCEEDED"
	// ErrorCodeRequestTimeout is returned when a request exceeds the configured timeout.
	ErrorCodeRequestTimeout = "ERR_REQUEST_TIMEOUT"
	// ErrorCodeNotImplemented is returned by stub endpoints.
	ErrorCodeNotImplemented = "ERR_NOT_IMPLEMENTED"
	// ErrorCodeValidationFailed is returned when the request body or parameters fail validation.
	ErrorCodeValidationFailed = "ERR_VALIDATION_FAILED"
	// ErrorCodeConflict is returned when a request conflicts with an existing resource.
	ErrorCodeConflict = "ERR_CONFLICT"
	// ErrorCodeCircleSessionActive is returned when archiving a circle that still has an active session (409).
	ErrorCodeCircleSessionActive = "ERR_CIRCLE_SESSION_ACTIVE"
	// ErrorCodeCircleLastTeacher is returned when the circle's last teacher tries to leave (409).
	ErrorCodeCircleLastTeacher = "ERR_CIRCLE_LAST_TEACHER"
	// ErrorCodeCircleOwnerLeave is returned when the circle's owner tries to leave (409).
	ErrorCodeCircleOwnerLeave = "ERR_CIRCLE_OWNER_LEAVE"
	// ErrorCodeCircleTakeoverUnavailable is returned when an archived circle
	// can no longer be taken over, or not yet (409).
	ErrorCodeCircleTakeoverUnavailable = "ERR_CIRCLE_TAKEOVER_UNAVAILABLE"
	// ErrorCodeCircleOwnerProtected is returned when someone tries to demote or remove the circle's owner (409).
	ErrorCodeCircleOwnerProtected = "ERR_CIRCLE_OWNER_PROTECTED"
	// ErrorCodeJoinRequestTooSoon is returned when someone asks to join again
	// within 24 hours of a decline (409, ADR-039).
	ErrorCodeJoinRequestTooSoon = "ERR_JOIN_REQUEST_TOO_SOON"
	// ErrorCodeSessionTooEarly is returned when a planned session is started
	// before its planned start time (409).
	ErrorCodeSessionTooEarly = "ERR_SESSION_TOO_EARLY"
	// ErrorCodeAccountClosedByStaff is returned when a sign-in or a staff
	// decision reaches an account that app staff closed (403, 409, F-022).
	ErrorCodeAccountClosedByStaff = "ERR_ACCOUNT_CLOSED_BY_STAFF"
	// ErrorCodeReportReviewed is returned when a report already has a decision (409).
	ErrorCodeReportReviewed = "ERR_REPORT_REVIEWED"
	// ErrorCodeClosureNeedsWarning is returned when closing an account needs an
	// earlier warning or a serious reason (409).
	ErrorCodeClosureNeedsWarning = "ERR_CLOSURE_NEEDS_WARNING"
	// ErrorCodeStaffAccount is returned when a decision is about an app staff account (409).
	ErrorCodeStaffAccount = "ERR_STAFF_ACCOUNT"
	// ErrorCodeActionNotReversible is returned when a warning or closure can no
	// longer be reversed (409).
	ErrorCodeActionNotReversible = "ERR_ACTION_NOT_REVERSIBLE"
	// ErrorCodeAccountNotRegistered is returned when a valid sign-in has no account yet (404, F-025).
	ErrorCodeAccountNotRegistered = "ERR_ACCOUNT_NOT_REGISTERED"
	// ErrorCodeGoogleEmailChanged is returned when the email of the Google account
	// used is no longer the email of the sign-in identity (403, F-025).
	ErrorCodeGoogleEmailChanged = "ERR_GOOGLE_EMAIL_CHANGED"
	// ErrorCodeAccountPendingDeletion is returned when a fresh sign-in reaches an account waiting for erasure (403).
	ErrorCodeAccountPendingDeletion = "ERR_ACCOUNT_PENDING_DELETION"
	// ErrorCodeAccountInSession is returned when closing an account whose owner is in a live session (409).
	ErrorCodeAccountInSession = "ERR_ACCOUNT_IN_SESSION"
	// ErrorCodeCirclesUnsettled is returned when the circles to archive differ from the active circles still owned (409).
	ErrorCodeCirclesUnsettled = "ERR_CIRCLES_UNSETTLED"
	// ErrorCodeBelowMinimumAge is returned when a date of birth makes the person younger than 13 on the current UTC day (422, OQ-069).
	ErrorCodeBelowMinimumAge = "ERR_BELOW_MINIMUM_AGE"
	// ErrorCodeTermsVersionUnknown is returned when a person accepts terms of use other than the current version (422, OQ-078).
	ErrorCodeTermsVersionUnknown = "ERR_TERMS_VERSION_UNKNOWN"
	// ErrorCodeProfileIncomplete is returned when a person whose profile and date of birth are not complete tries to create, join or accept a place in a circle (403, ADR-040).
	ErrorCodeProfileIncomplete = "ERR_PROFILE_INCOMPLETE"
	// ErrorCodeNotFound is returned when a referenced resource does not exist.
	ErrorCodeNotFound = "ERR_NOT_FOUND"
	// ErrorCodeInternalServerError is returned when an unexpected server error occurs.
	ErrorCodeInternalServerError = "ERR_INTERNAL_SERVER_ERROR"
	// ErrorCodeServiceUnavailable is returned for a temporary dependency failure.
	ErrorCodeServiceUnavailable = "ERR_SERVICE_UNAVAILABLE"
	ErrorCodeMediaUnavailable   = "ERR_MEDIA_UNAVAILABLE"
	// ErrorCodeUploadTooLarge is returned when an upload body or file exceeds its limit (413).
	ErrorCodeUploadTooLarge = "ERR_UPLOAD_TOO_LARGE"
	// ErrorCodeUnsupportedMediaType is returned when the detected upload media type is outside the approved allowlist (415).
	ErrorCodeUnsupportedMediaType = "ERR_UNSUPPORTED_MEDIA_TYPE"
)

// Queue error codes for the F-003 recitation queue. Conflict codes map to
// 409, validation codes to 422, and the audio-convergence code to 503 with
// the committed queue truth intact (spec §Security map).
const (
	// ErrorCodeQueueVersionConflict is returned when expected_version does not match the current queue version (409).
	ErrorCodeQueueVersionConflict = "ERR_QUEUE_VERSION_CONFLICT"
	// ErrorCodeQueueInvalidTransition is returned when the requested entry state transition is not permitted (409).
	ErrorCodeQueueInvalidTransition = "ERR_QUEUE_INVALID_TRANSITION"
	// ErrorCodeQueueNoWaitingEntry is returned when advance finds no waiting entry to select (409).
	ErrorCodeQueueNoWaitingEntry = "ERR_QUEUE_NO_WAITING_ENTRY"
	// ErrorCodeQueueEntryReciting is returned when the operation targets an entry that is currently reciting (409).
	ErrorCodeQueueEntryReciting = "ERR_QUEUE_ENTRY_RECITING"
	// ErrorCodeQueueEntryTerminal is returned when the operation targets an entry already in a terminal state (409).
	ErrorCodeQueueEntryTerminal = "ERR_QUEUE_ENTRY_TERMINAL"
	// ErrorCodeQueueRoundFinalized is returned when the round is finalized or permanently inert and accepts no changes (409).
	ErrorCodeQueueRoundFinalized = "ERR_QUEUE_ROUND_FINALIZED"
	// ErrorCodeQueueDuplicateCommand is returned when an idempotency key is reused with a different command (409).
	ErrorCodeQueueDuplicateCommand = "ERR_QUEUE_DUPLICATE_COMMAND"
	// ErrorCodeQueueInvalidEnum is returned when a queue enum value is not one of the supported options (422).
	ErrorCodeQueueInvalidEnum = "ERR_QUEUE_INVALID_ENUM"
	// ErrorCodeQueueInvalidRange is returned when a surah/ayah range is not a valid Quran range (422).
	ErrorCodeQueueInvalidRange = "ERR_QUEUE_INVALID_RANGE"
	// ErrorCodeQueueInvalidOrder is returned when an ordered-ids list is not a permutation of the candidates (422).
	ErrorCodeQueueInvalidOrder = "ERR_QUEUE_INVALID_ORDER"
	// ErrorCodeQueueInvalidGrade is returned when a grade is not one of the five accepted grades (422).
	ErrorCodeQueueInvalidGrade = "ERR_QUEUE_INVALID_GRADE"
	// ErrorCodeQueueInvalidNote is returned when a note exceeds the 500-character limit (422).
	ErrorCodeQueueInvalidNote = "ERR_QUEUE_INVALID_NOTE"
)

// ValidationField names are used in the error envelope field map.
const (
	FieldAuthorization     = "authorization"
	FieldSessionID         = "session_id"
	FieldBody              = "body"
	FieldDisplayName       = "display_name"
	FieldPreferredLanguage = "preferred_language"
	FieldDeviceName        = "device_name"
	FieldFullName          = "full_name"
	FieldCountry           = "country"
	FieldBio               = "bio"
	FieldAvatarURL         = "avatar_url"
	FieldPhone             = "phone"
	FieldTimezone          = "timezone"
	FieldBirthDate         = "birth_date"
	FieldTermsVersion      = "terms_version"
	FieldCircleID          = "circle_id"
	FieldUserID            = "user_id"
	FieldRole              = "role"
	FieldRecipientUserID   = "recipient_user_id"
	FieldName              = "name"
	FieldTeacherUserIDs    = "teacher_user_ids"
	FieldBackupSupervisor  = "backup_supervisor_user_id"
	FieldInviteCode        = "invite_code"
	FieldDescription       = "description"
	FieldRules             = "rules"
	FieldMaxCapacity       = "max_capacity"
	FieldIsPrivate         = "is_private"
	FieldGenderRestriction = "gender_restriction"
	FieldLanguage          = "language"
	FieldGradingPolicy     = "grading_policy"
	FieldJoinPolicy        = "join_policy"
	FieldQuery             = "q"
	FieldDiscoverQuery     = "query"
	FieldCursor            = "cursor"
	// Queue request fields (F-003), including the five session policy fields
	// named as in the canonical queue contracts.
	FieldRoundType            = "round_type"
	FieldSurahID              = "surah_id"
	FieldFromAyah             = "from_ayah"
	FieldToAyah               = "to_ayah"
	FieldRecitedRange         = "recited_range"
	FieldGradingRequired      = "grading_required"
	FieldOrderedIDs           = "ordered_ids"
	FieldRoundID              = "round_id"
	FieldNewPosition          = "new_position"
	FieldExpectedVersion      = "expected_version"
	FieldStatus               = "status"
	FieldGrade                = "grade"
	FieldNote                 = "note"
	FieldIdempotencyKey       = "idempotency_key"
	FieldDecision             = "decision"
	FieldQueuePopulation      = "population"
	FieldQueueFinalization    = "unfinished_finalization"
	FieldQueueOptOut          = "opt_out"
	FieldQueueGradeVisibility = "grade_visibility"
	FieldQueueGradeCorrection = "grade_correction"

	// Chat request fields (F-004), named as in the canonical chat contracts.
	FieldLimit           = "limit"
	FieldBefore          = "before"
	FieldMessageType     = "message_type"
	FieldContent         = "content"
	FieldUploadID        = "upload_id"
	FieldMediaKey        = "media_key"
	FieldReplyToID       = "reply_to_id"
	FieldFile            = "file"
	FieldDMPeerID        = "dm_peer_id"
	FieldDurationSeconds = "duration_seconds"
	FieldMessageID       = "message_id"
	FieldMessageIDs      = "message_ids"

	// Schedule request fields (F-006 US1), named as in the canonical schedule
	// contracts.
	FieldScheduleID         = "schedule_id"
	FieldLocalDate          = "local_date"
	FieldPlan               = "plan"
	FieldEffectiveLocalDate = "effective_local_date"
	FieldConfirmOverlaps    = "confirm_overlaps"

	// Progress parameters (F-007), named as in the canonical contract.
	FieldActiveOnly    = "active_only"
	FieldPracticedOnly = "practiced_only"
	FieldFromDate      = "from_date"
	FieldToDate        = "to_date"
	FieldScope         = "scope"
	FieldPeriod        = "period"
	FieldLevel         = "level"
	FieldOutcome       = "outcome"
	FieldRange         = "range"

	// Excuse request fields (F-007), named as in the canonical contract.
	FieldReason            = "reason"
	FieldTarget            = "target"
	FieldOriginalLocalDate = "original_local_date"
)
