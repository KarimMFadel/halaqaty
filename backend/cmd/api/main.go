package main

import (
	"context"
	"errors"
	"log/slog"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/google/uuid"

	firebaseAdmin "firebase.google.com/go/v4"
	"github.com/jackc/pgx/v5/pgxpool"

	apirouter "github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	chatminio "github.com/KarimMFadel/halaqaty/backend/internal/chat/minio"
	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/moderation"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/config"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions/livekit"
)

const (
	queueOutboxPollInterval = 100 * time.Millisecond
	queueOutboxBatchSize    = 100

	chatOutboxDispatchInterval = 100 * time.Millisecond
	chatOutboxBatchSize        = 100
)

type slogOutboxParkedAlerter struct {
	logger *slog.Logger
}

func (a slogOutboxParkedAlerter) AlertOutboxParked(_ context.Context, event queue.OutboxEvent) {
	if a.logger == nil {
		return
	}
	a.logger.Error(
		"queue outbox event parked",
		"event_id", event.EventID,
		"event_type", event.EventType,
		"attempt_count", event.AttemptCount,
	)
}

func main() {
	logger := slog.New(phttp.NewContextHandler(slog.NewJSONHandler(os.Stdout, nil)))
	// Route package-level structured logs (dispatcher, retention cleaner)
	// through the same JSON logger.
	slog.SetDefault(logger)
	if len(os.Args) > 1 && os.Args[1] == reapplyErasedListCommand {
		os.Exit(runReapplyErasedList(logger))
	}

	cfg, err := config.LoadAuthConfig()
	if err != nil {
		logger.Error("failed to load config", "error", err)
		os.Exit(1)
	}

	// ── Database ──────────────────────────────────────────────────────────────
	dbURL := os.Getenv("DATABASE_URL")
	if dbURL == "" {
		logger.Error("DATABASE_URL is required")
		os.Exit(1)
	}

	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()

	pool, err := pgxpool.New(ctx, dbURL)
	if err != nil {
		logger.Error("failed to connect to database", "error", err)
		os.Exit(1)
	}
	defer pool.Close()

	if err := pool.Ping(ctx); err != nil {
		logger.Error("database ping failed", "error", err)
		os.Exit(1)
	}

	// ── Firebase ──────────────────────────────────────────────────────────────
	firebaseApp, err := firebaseAdmin.NewApp(context.Background(), &firebaseAdmin.Config{
		ProjectID: cfg.FirebaseProjectID,
	})
	if err != nil {
		logger.Error("failed to init Firebase app", "error", err)
		os.Exit(1)
	}

	firebaseAuthClient, err := firebaseApp.Auth(context.Background())
	if err != nil {
		logger.Error("failed to init Firebase auth client", "error", err)
		os.Exit(1)
	}

	// FCM delivery reuses the same Firebase Admin app; a broken messaging
	// client is fatal exactly like the auth client, since notification
	// dispatch is a core durable-delivery dependency (ADR-027).
	firebaseMessagingClient, err := firebaseApp.Messaging(context.Background())
	if err != nil {
		logger.Error("failed to init Firebase messaging client", "error", err)
		os.Exit(1)
	}

	// ── Dependencies ──────────────────────────────────────────────────────────
	sessionRepo := auth.NewSessionRepository(pool)
	sessionService := auth.NewSessionService(cfg.SessionInactivityTTL)
	verifier := auth.NewFirebaseVerifier(firebaseAuthClient)

	auditLogger := logging.NewAuditLogger(logger)

	authService := auth.NewService(sessionRepo, auditLogger, cfg.SessionAbsoluteTTL)
	authHandler := auth.NewHandler(authService)
	authHandler.SetDeviceTokenStore(sessionRepo)
	sessionRepo.SetClosedEmailKey(cfg.ClosedEmailKey)
	if len(cfg.ClosedEmailKey) == 0 {
		logger.Warn("CLOSED_EMAIL_KEY is not set: after erasure, the email of an account closed by staff can register again")
	}
	authHandler.SetClosedAccountErasure(sessionRepo, auditLogger)
	accountDeletion := auth.NewAccountDeletionService(sessionRepo, firebaseAuthClient)
	accountDeletion.SetLogger(logger)
	accountDeletion.SetAuditLogger(auditLogger)
	authHandler.SetAccountDeletionService(accountDeletion)
	profileRepo := profile.NewRepository(pool)
	profileService := profile.NewService(profileRepo)
	profileService.SetAuditLogger(auditLogger)
	profileService.SetTermsStore(profileRepo)
	profileHandler := profile.NewHandler(profileService)
	rbacRepo := rbac.NewRepository(pool)
	rbacService := rbac.NewService(rbacRepo, auditLogger)
	rbacHandler := rbac.NewHandler(rbacService)
	queueRepo := queue.NewQueueRepository(pool)
	queueRounds := queue.NewRoundService(queueRepo)
	queueHandler := newQueueHandler(queueRepo, queueRounds, auditLogger)

	// F-006 schedule management and personal calendar share the ADR-026 persistence.
	scheduleRepo := scheduling.NewScheduleRepository(pool)
	scheduleHandler := scheduling.NewScheduleHandler(scheduling.NewScheduleService(scheduleRepo))
	attendanceRepo := attendance.NewRepository(pool)
	attendanceHandler := attendance.NewHandler(attendance.NewCorrectionService(attendanceRepo))
	excuseRepo := attendance.NewExcuseRepository(pool)

	var sessionHandler *sessions.Handler
	var liveSessionService *sessions.Service
	var liveSessionRepo *sessions.Repository
	var sessionReconciler *sessions.Reconciler
	ticketService := realtime.NewTicketService(rbacRepo)
	realtimeHandler := realtime.NewHandler(ticketService)
	var sessionTopicAuthorizer realtime.SessionTopicAuthorizer
	mediaCfg, err := config.LoadLiveKitConfig()
	if err != nil {
		logger.Error("failed to load LiveKit config", "error", err)
		os.Exit(1)
	}
	if mediaCfg != (config.LiveKitConfig{}) {
		roomKey, err := config.LoadSessionRoomKey()
		if err != nil {
			logger.Error("failed to load session room key", "error", err)
			os.Exit(1)
		}
		policy, err := config.LoadAudioPolicy()
		if err != nil {
			logger.Error("failed to load LiveKit audio policy", "error", err)
			os.Exit(1)
		}
		media := livekit.NewConfiguredAdapter(mediaCfg, policy)
		liveVerifier := livekit.NewHandlerVerifier(mediaCfg.APIKey, mediaCfg.APISecret)
		liveSessionRepo = sessions.NewSessionRepository(pool)
		liveSessionRepo.SetAttendanceLifecycle(attendanceRepo)
		liveSessionService, err = sessions.NewServiceWithRoomKey(liveSessionRepo, media, rbacRepo, roomKey)
		if err != nil {
			logger.Error("failed to initialize live session service", "error", err)
			os.Exit(1)
		}
		sessionReconciler, err = sessions.NewReconciler(liveSessionRepo, media, roomKey)
		if err != nil {
			logger.Error("failed to initialize session reconciler", "error", err)
			os.Exit(1)
		}
		sessionReconciler.SetAttendanceFinalizer(attendanceRepo)
		sessionReconciler.SetActiveSessionSettler(liveSessionService)
		sessionTopicAuthorizer = liveSessionService
		// A member who leaves or is removed is taken out of a live session (T100).
		rbacService.SetDepartureObserver(liveSessionService)
		sessionHandler = sessions.NewHandler(liveSessionService)
		sessionHandler.SetWebhookVerifier(liveVerifier)
	}
	var occurrenceStarts scheduling.OccurrenceStartCommands
	if liveSessionService != nil {
		occurrenceStarts = scheduling.NewOccurrenceStartService(scheduleRepo, liveSessionService)
	}
	calendarHandler := scheduling.NewCalendarHandler(
		scheduling.NewPlannedSessionService(scheduleRepo),
		occurrenceStarts,
		scheduling.NewCalendarService(scheduleRepo),
	)

	authMetrics := new(metrics.AuthMetrics)
	authMW := middleware.NewAuthMiddleware(verifier, sessionService, sessionRepo)
	authMW.SetMetrics(authMetrics)
	roleMW := middleware.NewRoleMiddleware(sessionRepo)
	rateLimitMW := middleware.NewRateLimitMiddleware(cfg.RateLimitPerIPPerMin, cfg.RateLimitPerUserPerMin)
	rateLimitMW.SetTrustedProxyCount(cfg.TrustedProxyCount)

	realtimeHub := realtime.NewHub(ticketService, sessionTopicAuthorizer)
	realtimeHub.SetLimits(cfg.WSMaxConnectionsPerUsr, cfg.WSMaxMessagesPerMin)
	queueProjector := queue.NewRealtimeOutboxProjector(queueRepo, realtimeHub)
	queueMetrics := new(metrics.QueueMetrics)
	queueConvergence := queue.NewConvergence(queueRepo, queueMetrics, logger)
	queueDispatcher := queue.NewOutboxDispatcher(
		queueRepo,
		queueProjector,
		queueMetrics,
		slogOutboxParkedAlerter{logger: logger},
		nil,
		nil,
	)
	realtimeHub.RegisterSessionEventProvider(queueProjector.QueueState)
	if liveSessionService != nil {
		liveSessionService.SetQueueObserver(sessions.NewBoundedQueueObserver(queue.NewSessionObserver(queueRounds, queueConvergence), 0))
		wireSessionRealtime(realtimeHub, liveSessionService, queueProjector)
		liveSessionService.SetSpeakRequestNotifier(speakRequestNotifier(realtimeHub, queueProjector.AuthorizeSessionRecipients))
		liveSessionService.SetSessionEventNotifier(sessionEventNotifier(realtimeHub, queueProjector.AuthorizeSessionRecipients))
		liveSessionService.SetAuditLogger(auditLogger)
	}

	// ── Chat (F-004 US1) ──────────────────────────────────────────────────────
	// Group chat reuses F-002 memberships (rbacRepo) and the F-005 realtime
	// transport; the outbox dispatcher projects committed chat events with
	// bounded retry and parking.
	chatRepo := chat.NewRepository(pool)
	chatMetrics := new(metrics.ChatMetrics)
	chatService := chat.NewGroupService(chatRepo, rbacRepo, chatMetrics, auditLogger)
	chatProjector := chat.NewRealtimeProjector(rbacRepo, realtimeHub, realtimeSessionValidator(sessionRepo, sessionService))
	chatProjector.SetDMEligibilityChecker(func(ctx context.Context, userA, userB uuid.UUID) (bool, error) {
		_, eligible, err := chatRepo.FindQualifyingDMCircle(ctx, userA, userB)
		return eligible, err
	})
	chatProjector.SetReadBatchLoader(chatRepo.FindReadBatch)
	chatProjector.SetBlockChecker(chatRepo.IsBlocked)
	chatDispatcher := chat.NewOutboxDispatcher(
		chat.NewPGOutboxStore(chatRepo),
		chatProjector,
		chatMetrics,
		auditLogger,
		nil,
		nil,
	)
	chatHandler := chat.NewGroupHandler(chatService)
	directService := chat.NewDirectService(chatRepo, nil)
	directHandler := chat.NewDirectHandler(directService)
	chatPresenceHandler := chat.NewPresenceHandler(chat.NewPresenceService(chatRepo, rbacRepo))
	realtimeHub.SetChatCommandHandler(chat.NewTypingCommandHandler(chatProjector))
	if liveSessionService != nil {
		// A session going live reaches its circle's members on the circle topic.
		liveSessionService.SetCircleEventNotifier(circleEventNotifier(realtimeHub, chatProjector.AuthorizeCircleMembers))
	}

	// ── Chat media (F-004 US3) ──────────────────────────────────────────────
	// Gated like LiveKit: an absent CHAT_MEDIA_* configuration leaves the
	// upload routes unregistered, but present-but-broken configuration must
	// stop startup — a misconfigured bucket would silently degrade the
	// delete-marker revocation guarantees (ADR-021).
	var chatUploadHandler *chat.UploadHandler
	var chatMediaHandler *chat.MediaHandler
	var chatCleaner *chat.Cleaner
	var chatMediaStore *chat.MediaStore
	var chatMediaReconciler *chat.MediaReconciler
	chatMediaCfg, err := config.LoadChatMediaConfig()
	if err != nil {
		logger.Error("failed to load chat media config", "error", err)
		os.Exit(1)
	}
	if chatMediaCfg != (config.ChatMediaConfig{}) {
		chatObjectStore, err := chatminio.NewAdapter(chatMediaCfg)
		if err != nil {
			logger.Error("failed to init chat media object-store client", "error", err)
			os.Exit(1)
		}
		chatMediaStore = chat.NewMediaStore(chatObjectStore, chatMediaCfg.OperationTimeout)
		if err := chatMediaStore.EnsureChatBucketVersioned(ctx); err != nil {
			logger.Error("chat media bucket is missing, unversioned, or unreachable", "error", err)
			os.Exit(1)
		}
		chatCleaner = chat.NewCleaner(chat.NewPoolStagedUploadSource(pool), chatMediaStore)
		chatMediaReconciler = chat.NewMediaReconciler(chatRepo, chatMediaStore)
		chatUploadService := chat.NewUploadService(
			chatRepo,
			rbacRepo,
			chatMediaStore,
			chatCleaner,
			chatMetrics,
			auditLogger,
		)
		chatHandler.SetMediaService(chatUploadService)
		directService.SetMediaService(chatUploadService)
		directHandler.SetMediaService(chatUploadService)
		chatUploadHandler = chat.NewUploadHandler(chatUploadService)
		chatMediaHandler = chat.NewMediaHandler(chatUploadService)
	}
	chatModerationService := chat.NewModerationService(chatRepo, chatMediaStore)
	chatModerationHandler := chat.NewModerationHandler(chatModerationService)
	chatSafetyService := chat.NewSafetyService(chatRepo, auditLogger)
	chatSafetyHandler := chat.NewSafetyHandler(chatSafetyService)
	// Staff are alerted when a report has waited a day; they handle every
	// report within 48 hours (OQ-073).
	reportMetrics := new(metrics.ReportMetrics)
	reportWatch := chat.NewReportWatch(chatRepo, reportMetrics)

	// ── Notifications (F-008) ─────────────────────────────────────────────────
	// The dispatcher projects durable intents to FCM with bounded retry and
	// invalid-token deletion through the F-001 seam; the retention cleaner
	// enforces the 30-day history window while preserving pending required
	// deletion intents (ADR-027 §6). Intervals/bounds follow the same constant
	// pattern as the queue/chat outbox dispatchers above.
	notificationRepo := notifications.NewRepository(pool)
	// sessionRepo.EnableStaffClosure stays uncalled until T140, so owners and
	// staff are refused with 409 (FR-044, ADR-035).
	accountDeletion.SetOwnedCircleTransfers(rbacRepo)
	// The store is nil when chat storage is off. Files left from before then are
	// reported as overdue.
	accountDeletion.SetErasedUploads(chat.NewUploadPurger(chatRepo, chatMediaStore))
	sessionRepo.SetChatErasure(chat.EraseMessagesAndUploads)
	sessionRepo.EnableOwnerErasedNotices(notifications.ProjectCircleOwnerErased)
	erasureMetrics := new(metrics.ErasureMetrics)
	accountDeletion.SetErasureMetrics(erasureMetrics)
	// Erasure stops until this account is found in the Firebase project, so a
	// wrong project cannot clear the UIDs of identities that stay (SP-005).
	// Startup and the API do not wait for it.
	accountDeletion.SetFirebaseProjectCheck(firebaseAuthClient, cfg.ErasureKnownFirebaseUID)
	// Each run writes the erased and pending list off the server when it
	// changed (SP-002, SP-003). Without a destination every run raises
	// erasure.ExportFailures.
	erasedListCfg, err := config.LoadErasedListExportConfig()
	if err != nil {
		logger.Error("failed to load erased-list export config", "error", err)
		os.Exit(1)
	}
	if erasedListCfg != (config.ErasedListExportConfig{}) {
		erasedListBucket, err := chatminio.NewErasedListBucket(erasedListCfg)
		if err != nil {
			logger.Error("failed to init erased-list object-store client", "error", err)
			os.Exit(1)
		}
		accountDeletion.SetErasedListExport(sessionRepo, erasedListBucket)
	} else {
		logger.Warn("erased-list export is not configured: a restore can lose recent deletion requests")
	}
	rbacRepo.SetNotificationRepository(notificationRepo)
	queueProjector.SetNotificationCreator(notificationRepo)
	chatProjector.SetNotificationProjection(notificationRepo, chatRepo.ListNotificationRecipients)
	if liveSessionRepo != nil {
		liveSessionRepo.SetNotificationRepository(notificationRepo)
	}
	notificationMetrics := new(notifications.NotificationMetrics)
	notificationDispatcher := notifications.NewDispatcher(
		notificationRepo,
		newFCMPushSender(firebaseMessagingClient),
		sessionRepo,
		notificationMetrics,
		nil,
		nil,
	)
	// Recheck volatile sources before every attempt while retaining history.
	reminderRecheck := scheduling.ReminderEligibilityRecheck(scheduleRepo)
	var lifecycle lifecycleEligibility
	if liveSessionRepo != nil {
		lifecycle = liveSessionRepo
	}
	notificationDispatcher.EligibilityRecheck = newPushEligibilityRecheck(queueRepo, chatRepo, rbacRepo, excuseRepo, lifecycle, reminderRecheck)
	notificationDispatcher.QueueWake = func(ctx context.Context) error {
		return notificationRepo.WakeQueueIntents(ctx, "", notificationDispatcher.EligibilityRecheck)
	}
	sessionRepo.SetDeviceTokenWake(func(ctx context.Context, userID string) {
		if err := notificationRepo.WakeQueueIntents(ctx, userID, notificationDispatcher.EligibilityRecheck); err != nil {
			logger.ErrorContext(ctx, "queue notification wake after device registration failed", "error", logging.SafeError(err))
		}
	})
	notificationCleaner := notifications.NewCleaner(notificationRepo, notificationMetrics)
	// The REST handler serves history/read-state; the notifier publishes
	// best-effort unread-count hints over the user-targeted hub seam while
	// REST stays authoritative (contracts/realtime.md).
	notificationNotifier := notifications.NewNotifier(realtimeHub, realtimeSessionValidator(sessionRepo, sessionService))
	creationSignals := notifications.NewCreationSignals(pool, notificationNotifier)
	notificationRepo.SetCreationSignals(creationSignals)
	scheduleRepo.SetNotificationTransactionWrapper(notificationRepo.WrapCreationTx)
	sessionRepo.SetNotificationTransactionWrapper(notificationRepo.WrapCreationTx)
	// ── Report review (F-022) ─────────────────────────────────────────────────
	chatSafetyService.SetStaffNotice(notifications.ProjectReportReceived, notificationRepo.WrapCreationTx)
	// Its own repository, because sessionRepo must not let owners close their
	// accounts themselves before T140.
	staffClosures := auth.NewSessionRepository(pool)
	staffClosures.EnableStaffClosure(notifications.ProjectAccountClosureNotice)
	staffClosures.EnableCircleTakeoverNotices(notifications.ProjectCircleTakeoverAvailable)
	moderationConfig := moderation.Config{
		Pool:           pool,
		Accounts:       staffClosures,
		Messages:       chatModerationService,
		WarningNotice:  notifications.ProjectAccountWarning,
		ReopenedNotice: notifications.ProjectCircleReopenedByStaff,
		WrapTx:         notificationRepo.WrapCreationTx,
		Audit:          auditLogger,
		Logger:         logger,
	}
	// Assigned only when configured: a nil pointer in an interface is not nil.
	if chatMediaStore != nil {
		moderationConfig.Media = chatMediaStore
	}
	if liveSessionService != nil {
		moderationConfig.Sessions = liveSessionService
	}
	moderationHandler := moderation.NewHandler(moderation.NewService(moderationConfig))
	excuseHandler := newExcuseHandler(excuseRepo, notificationRepo)
	notificationHandler := notifications.NewHandler(notificationRepo, notificationNotifier)

	mwSet := apirouter.MiddlewareSet{
		Auth:                  authMW,
		Role:                  roleMW,
		RateLimit:             rateLimitMW,
		AuthHandler:           authHandler,
		ProfileHandler:        profileHandler,
		RBACHandler:           rbacHandler,
		SessionHandler:        sessionHandler,
		RealtimeHandler:       realtimeHandler,
		RealtimeHub:           realtimeHub,
		QueueHandler:          queueHandler,
		ChatHandler:           chatHandler,
		ChatModerationHandler: chatModerationHandler,
		DirectChatHandler:     directHandler,
		ChatPresenceHandler:   chatPresenceHandler,
		ChatSendLimiter:       chat.NewChatSendLimiter(chat.MaxSendsPerMinute),
		// Nil when chat media is unconfigured; the router leaves the
		// upload/renewal routes unregistered in that case.
		ChatUploadHandler:   chatUploadHandler,
		ChatMediaHandler:    chatMediaHandler,
		ChatSafetyHandler:   chatSafetyHandler,
		ModerationHandler:   moderationHandler,
		ScheduleHandler:     scheduleHandler,
		CalendarHandler:     calendarHandler,
		AttendanceHandler:   attendanceHandler,
		ExcuseHandler:       excuseHandler,
		HomeHandler:         home.NewHandler(home.NewService(home.NewSources(pool))),
		ProgressHandler:     progress.NewHandler(progress.NewReader(pool), progress.NewResolver(pool), progress.NewAssessor(pool), progress.NewAssignments(pool)),
		NotificationHandler: notificationHandler,
		PingDatabase:        pool.Ping,
		Timeout:             cfg.RequestTimeout,
		Logger:              logger,
		Metrics:             authMetrics,
		QueueMetrics:        queueMetrics,
		ChatMetrics:         chatMetrics,
		NotificationMetrics: notificationMetrics,
		ErasureMetrics:      erasureMetrics,
		ReportMetrics:       reportMetrics,
		MetricsToken:        cfg.MetricsToken,
	}

	// ── Router ────────────────────────────────────────────────────────────────
	router := apirouter.NewRouter(mwSet)

	// ── Server ────────────────────────────────────────────────────────────────
	srv := &http.Server{
		Addr:         ":8080",
		Handler:      router.Handler(),
		ReadTimeout:  15 * time.Second,
		WriteTimeout: 15 * time.Second,
		IdleTimeout:  60 * time.Second,
	}

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGTERM, syscall.SIGINT)
	reconcilerCtx, stopReconciler := context.WithCancel(context.Background())
	go creationSignals.Run(reconcilerCtx)
	defer stopReconciler()
	// The first run starts at once but does not hold up startup: a page of files
	// can take minutes, and access to these accounts is already closed.
	go func() {
		ticker := time.NewTicker(time.Hour)
		defer ticker.Stop()
		for {
			if err := sessionRepo.DeleteExpiredClosedEmails(reconcilerCtx); err != nil {
				logger.Error("closed email cleanup failed", "error", err)
			}
			failed, err := accountDeletion.ReconcilePending(reconcilerCtx, 50)
			if err != nil {
				logger.Error("account erasure run failed", "error", err)
			}
			if failed > 0 {
				logger.Warn("account erasure steps will be retried", "count", failed)
			}
			select {
			case <-reconcilerCtx.Done():
				return
			case <-ticker.C:
			}
		}
	}()

	// F-003 startup reconciliation: finalize any rounds left active/prepared
	// after a previous crash or missed session-end observer callback.
	if err := queueConvergence.Reconcile(reconcilerCtx); err != nil {
		logger.Error("queue startup convergence failed", "error", err)
	}
	if err := queueDispatcher.Replay(reconcilerCtx, queueOutboxBatchSize); err != nil {
		logger.Error("queue outbox replay failed", "error", err)
	}

	go func() {
		ticker := time.NewTicker(queueOutboxPollInterval)
		defer ticker.Stop()
		for {
			select {
			case <-reconcilerCtx.Done():
				return
			case <-ticker.C:
				if err := queueDispatcher.DispatchDue(reconcilerCtx, queueOutboxBatchSize); err != nil {
					logger.Error("queue outbox dispatch failed", "error", err)
				}
			}
		}
	}()
	if sessionReconciler != nil {
		go func() {
			if err := sessionReconciler.Run(reconcilerCtx); err != nil && !errors.Is(err, context.Canceled) {
				logger.Error("session reconciliation stopped", "error", err)
			}
		}()
	}
	// Chat outbox lifecycle: startup replay of pending and parked events, then
	// periodic dispatch until shutdown; Run honors reconcilerCtx cancellation.
	go func() {
		if err := chatDispatcher.Run(reconcilerCtx, chatOutboxBatchSize, chatOutboxDispatchInterval); err != nil && !errors.Is(err, context.Canceled) {
			logger.Error("chat outbox dispatch stopped", "error", err)
		}
	}()
	// Notification lifecycle mirrors the account-deletion sweep and outbox
	// dispatchers: both runners share reconcilerCtx, so the shutdown signal
	// stops them cleanly alongside the HTTP server. Cleanup runs on its own
	// goroutine and never blocks dispatch.
	go func() {
		if err := notificationDispatcher.Run(reconcilerCtx, notifications.DefaultDispatchLimit, notifications.DefaultDispatchInterval); err != nil && !errors.Is(err, context.Canceled) {
			logger.Error("notification dispatch stopped", "error", err)
		}
	}()
	// Reminder scanner lifecycle: enqueues F-006 session reminders into the
	// notification store every scan interval so the dispatcher above delivers
	// them; shares reconcilerCtx for clean shutdown.
	go func() {
		reminderScanner := scheduling.NewReminderScanner(scheduleRepo, nil)
		reminderScanner.Run(reconcilerCtx, scheduling.DefaultReminderScanInterval)
	}()
	go func() {
		if err := notificationCleaner.Run(reconcilerCtx, notifications.DefaultCleanupLimit, notifications.DefaultCleanupInterval); err != nil && !errors.Is(err, context.Canceled) {
			logger.Error("notification retention cleanup stopped", "error", err)
		}
	}()
	go reportWatch.Run(reconcilerCtx, chat.DefaultReportWatchInterval, func(err error) {
		logger.Error("chat report watch failed", "error", err)
	})
	if chatCleaner != nil {
		go func() {
			ticker := time.NewTicker(time.Hour)
			defer ticker.Stop()
			for {
				select {
				case <-reconcilerCtx.Done():
					return
				case <-ticker.C:
					if err := chatCleaner.CleanStaged(reconcilerCtx, 100); err != nil {
						logger.Error("chat staged-upload cleanup failed", "error", err)
					}
				}
			}
		}()
	}
	if chatMediaReconciler != nil {
		if err := chatMediaReconciler.Sweep(reconcilerCtx, chat.DefaultMediaReconciliationLimit); err != nil {
			logger.Error("chat media startup reconciliation failed", "error", err)
		}
		go func() {
			ticker := time.NewTicker(chat.DefaultMediaReconciliationInterval)
			defer ticker.Stop()
			for {
				select {
				case <-reconcilerCtx.Done():
					return
				case <-ticker.C:
					if err := chatMediaReconciler.Sweep(reconcilerCtx, chat.DefaultMediaReconciliationLimit); err != nil {
						logger.Error("chat media reconciliation failed", "error", err)
					}
				}
			}
		}()
	}

	go func() {
		logger.Info("server starting", "addr", srv.Addr)
		if err := srv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Error("server error", "error", err)
			os.Exit(1)
		}
	}()

	<-quit
	logger.Info("shutting down...")
	stopReconciler()

	shutdownCtx, shutdownCancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer shutdownCancel()

	if err := srv.Shutdown(shutdownCtx); err != nil {
		logger.Error("shutdown error", "error", err)
	}
	logger.Info("server stopped")
}
