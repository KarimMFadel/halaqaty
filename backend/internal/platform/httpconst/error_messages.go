package httpconst

const (
	ErrorMessageAuthMiddlewareNotConfigured = "auth middleware not configured"
	ErrorMessageInternalServerError         = "internal server error"
	ErrorMessageServiceUnavailable          = "service temporarily unavailable"
	ErrorMessageForbidden                   = "forbidden"
	ErrorMessageInvalidSession              = "invalid session"
	ErrorMessageMissingCircleID             = "missing circle id"
	ErrorMessageMissingSessionID            = "missing session id"
	ErrorMessageMissingOrInvalidBearerToken = "missing or invalid bearer token"
	ErrorMessageRequestTimeout              = "request timeout"
	ErrorMessageSessionExpired              = "session expired"
	ErrorMessageSessionRevoked              = "session revoked"
	ErrorMessageSessionUserMismatch         = "session user mismatch"
	ErrorMessageUnauthorized                = "unauthorized"
	ErrorMessageUnsupportedContentType      = "content-type must be application/json"
	ErrorMessageWebSocketConnLimitExceeded  = "websocket connection limit exceeded"
	ErrorMessageRateLimitExceeded           = "rate limit exceeded"

	ErrorMessageAuthMeNotImplemented           = "auth me endpoint is not implemented yet"
	ErrorMessageCircleRoleAssignNotImplemented = "circle role assignment endpoint is not implemented yet"
	ErrorMessageRoleMiddlewareNotConfigured    = "role middleware not configured"

	ErrorMessageValidationFailed            = "validation failed"
	ErrorMessageRequestBodyInvalid          = "request body must be valid json"
	ErrorMessageRequestBodyUnknownFields    = "request body contains unknown fields"
	ErrorMessageDisplayNameRequired         = "display_name is required"
	ErrorMessageDisplayNameInvalid          = "display_name must be between 2 and 100 characters"
	ErrorMessagePreferredLanguageInvalid    = "preferred_language must be one of: ar, en"
	ErrorMessageDeviceNameTooLong           = "device_name must be at most 100 characters"
	ErrorMessageEmailAlreadyRegistered      = "email is already registered to another account"
	ErrorMessageAccountDeletionBlocked      = "account deletion is blocked until active responsibilities end"
	ErrorMessageAuthHandlerNotConfigured    = "auth handler not configured"
	ErrorMessageProfileHandlerNotConfigured = "profile handler not configured"

	// Notification messages (F-008). User-safe: unknown, foreign, and invalid
	// notification identifiers share one message so recipients cannot probe
	// other users' history (no disclosure).
	ErrorMessageNotificationHandlerNotConfigured = "notification handler not configured"
	ErrorMessageNotificationNotFound             = "notification not found"
	ErrorMessageNotificationCursorInvalid        = "cursor is not a valid notification cursor"
	ErrorMessageNotificationLimitInvalid         = "limit must be between 1 and 50"

	ErrorMessageCircleNameInvalid                = "name must be between 2 and 100 characters"
	ErrorMessageInviteCodeInvalid                = "invite_code must be a valid invite code"
	ErrorMessageCircleAlreadyMember              = "user is already a circle member"
	ErrorMessageCircleRoleInvalid                = "role must be one of: student, supervisor, teacher"
	ErrorMessageCircleAssigneeUnknown            = "circle assignees must be existing registered users"
	ErrorMessageCircleAssigneeConflict           = "circle assignees must be distinct and must not include the creator"
	ErrorMessageTeacherConsentRequired           = "teacher assignments require a named invitation and recipient acceptance"
	ErrorMessageCircleInvitationNotFound         = "circle invitation not found"
	ErrorMessageCircleInvitationConflict         = "circle invitation is no longer pending or eligible"
	ErrorMessageCircleInvitationRoleInvalid      = "invitation role must be student or teacher"
	ErrorMessageCircleInvitationRecipientInvalid = "invitation recipient must be another registered user"
	ErrorMessageCircleNotFound                   = "circle not found"
	ErrorMessageCircleMemberNotFound             = "circle member not found"
	ErrorMessageSelfRoleChangeForbidden          = "members cannot change their own role"
	ErrorMessageFinalTeacherRequired             = "circle must retain at least one teacher"
	ErrorMessageRBACHandlerNotConfigured         = "rbac handler not configured"
	ErrorMessageCircleDescriptionInvalid         = "description must be at most 500 characters"
	ErrorMessageCircleRulesInvalid               = "rules must be at most 1000 characters"
	ErrorMessageCircleCapacityInvalid            = "max_capacity must be between 2 and 200"
	ErrorMessageCircleGenderInvalid              = "gender_restriction must be one of: male, female, mixed, unspecified"
	ErrorMessageCircleLanguageInvalid            = "language must be at most 10 characters"
	ErrorMessageCircleGradingInvalid             = "grading_policy must be one of: required, optional"
	ErrorMessageCircleArchived                   = "circle is archived"
	ErrorMessageCircleFull                       = "circle has reached its maximum capacity"
	ErrorMessageCircleLimit                      = "user has reached the maximum of 5 circles"
	ErrorMessageUserSearchQueryInvalid           = "q must be between 2 and 100 characters"
	ErrorMessageCirclePrivate                    = "circle is private"
	ErrorMessageCircleIDInvalid                  = "circle_id must be a valid UUID"
	ErrorMessageDiscoverQueryInvalid             = "query must be at most 100 characters"
	ErrorMessageCursorInvalid                    = "cursor must be a valid UUID"

	ErrorMessageFullNameRequired   = "full_name is required for first profile completion"
	ErrorMessageFullNameInvalid    = "full_name must be between 2 and 150 characters"
	ErrorMessageCountryRequired    = "country is required for first profile completion"
	ErrorMessageCountryInvalid     = "country must be a 2-letter ISO country code"
	ErrorMessageDisplayNameTooLong = "display_name must be at most 100 characters"
	ErrorMessageBioTooLong         = "bio must be at most 500 characters"
	ErrorMessageAvatarURLInvalid   = "avatar_url must be a valid URI"
	ErrorMessagePhoneTooLong       = "phone must be at most 50 characters"
	ErrorMessageTimezoneInvalid    = "timezone must be a valid IANA timezone"

	// Queue messages (F-003). User-safe: no internal, media, provider, or
	// room detail ever appears in these strings.
	ErrorMessageQueueVersionConflict   = "queue state has changed; refresh and retry with the current version"
	ErrorMessageQueueInvalidTransition = "queue entry cannot move to the requested state"
	ErrorMessageQueueNoWaitingEntry    = "no waiting entries remain in this round"
	ErrorMessageQueueEntryReciting     = "entry is currently reciting"
	ErrorMessageQueueEntryTerminal     = "entry has already reached a final state"
	ErrorMessageQueueRoundFinalized    = "round is finalized and no longer accepts changes"
	ErrorMessageQueueDuplicateCommand  = "idempotency key was already used for a different command"
	ErrorMessageQueueInvalidEnum       = "value must be one of the supported options"
	ErrorMessageQueueInvalidRange      = "surah and ayah range must be a valid Quran range"
	ErrorMessageQueueInvalidOrder      = "ordered_ids must list every candidate exactly once"
	ErrorMessageQueueInvalidGrade      = "grade must be one of the five accepted grades"
	ErrorMessageQueueInvalidNote       = "note must be at most 500 characters"

	// Chat messages (F-004 US1/US3). User-safe: no content, keys, URLs, or
	// identifiers appear in these strings.
	ErrorMessageChatIdempotencyKeyInvalid  = "Idempotency-Key header is required and must be at most 128 characters"
	ErrorMessageChatTextInvalid            = "content must be between 1 and 4000 characters"
	ErrorMessageChatMessageTypeInvalid     = "message_type must be one of: text, image, file, voice"
	ErrorMessageChatUploadIDNotAllowed     = "text messages must not include upload_id"
	ErrorMessageChatUploadIDRequired       = "upload_id is required for image, file, and voice messages"
	ErrorMessageChatUploadIDInvalid        = "upload_id must be a valid UUID"
	ErrorMessageChatMediaContentNotAllowed = "media messages must not include content"
	ErrorMessageChatUploadNotAttachable    = "upload cannot be attached to this message"
	ErrorMessageChatMediaKeyUnsupported    = "media_key is not supported"
	ErrorMessageChatReplyUnsupported       = "reply_to_id is not supported yet"
	ErrorMessageChatLimitInvalid           = "limit must be between 1 and 100"
	ErrorMessageChatSearchInvalid          = "q must be between 2 and 200 characters"
	ErrorMessageChatPinLimit               = "circle has reached the maximum of five pinned messages"

	// Schedule messages (F-006 US1). User-safe: no internal detail, circle
	// data, or identifiers appear in these strings.
	ErrorMessageScheduleNotFound             = "schedule not found"
	ErrorMessageScheduleOccurrenceNotFound   = "schedule occurrence not found"
	ErrorMessageScheduleConflict             = "schedule has changed; refresh and retry with the current version"
	ErrorMessageScheduleOccurrenceStarted    = "occurrence has already started"
	ErrorMessageSchedulePlanInvalid          = "schedule plan is invalid"
	ErrorMessageSchedulePastPlannedTime      = "planned time must be in the present or future"
	ErrorMessageScheduleIdempotencyConflict  = "idempotency key was already used for a different command"
	ErrorMessageScheduleIdempotencyKeyNeeded = "Idempotency-Key header is required and must be at most 128 characters"

	// Chat media (F-004 US3). User-safe: no filenames, object keys, URLs, or
	// identifiers appear in these strings.
	ErrorMessageUploadTooLarge          = "file exceeds its size limit"
	ErrorMessageUnsupportedMediaType    = "detected media type is not supported"
	ErrorMessageChatFileRequired        = "a multipart file field is required"
	ErrorMessageChatDMPeerIDInvalid     = "dm_peer_id must be a valid UUID"
	ErrorMessageChatDurationInvalid     = "duration_seconds must be between 1 and 300 for voice"
	ErrorMessageChatDurationMalformed   = "duration_seconds must be an integer"
	ErrorMessageChatUploadTargetInvalid = "exactly one of circle_id or dm_peer_id is required"
	ErrorMessageChatMessageIDInvalid    = "message_id must be a valid UUID"

	// Progress messages (F-007). User-safe: no grade, note, or identifier
	// appears in these strings.
	ErrorMessageProgressNotFound         = "progress record not found"
	ErrorMessageProgressSurahIDInvalid   = "surah_id must be between 1 and 114"
	ErrorMessageProgressLimitInvalid     = "limit must be between 1 and 100"
	ErrorMessageProgressCursorInvalid    = "cursor is not a valid progress cursor"
	ErrorMessageProgressBooleanInvalid   = "must be true or false"
	ErrorMessageProgressDateInvalid      = "must be a date in YYYY-MM-DD format"
	ErrorMessageProgressDateRangeInvalid = "from_date must not be after to_date"
)

// ErrorMessageChatIdempotencyConflict describes a conflicting chat retry.
const ErrorMessageChatIdempotencyConflict = "idempotency key was already used for different input"

// ErrorMessageChatMalformedMedia describes supported media that cannot be parsed.
const ErrorMessageChatMalformedMedia = "media content is malformed"
