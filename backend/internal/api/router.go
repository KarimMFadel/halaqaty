package api

import (
	"context"
	"crypto/subtle"
	"errors"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/moderation"
	"github.com/KarimMFadel/halaqaty/backend/internal/notifications"
	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/KarimMFadel/halaqaty/backend/internal/profile"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/realtime"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
)

// DefaultChatUploadTimeout is the F-004 US3 upload-route timeout budget
// (plan §Phase 1: 60-second upload timeout), applied in place of the global
// request timeout because a 21 MB multipart body can legitimately take
// longer than the 15-second default.
const DefaultChatUploadTimeout = 60 * time.Second

// defaultRequestTimeout is the global request timeout when MiddlewareSet
// carries none.
const defaultRequestTimeout = 15 * time.Second

// defaultMaxRequestBodyBytes is the global request-body cap for the
// JSON-based routes (1 MiB).
const defaultMaxRequestBodyBytes = 1 << 20

// healthCheckTimeout is how long the health check waits for the database.
const healthCheckTimeout = 2 * time.Second

// MiddlewareSet defines all cross-cutting middleware dependencies.
type MiddlewareSet struct {
	Auth                  *middleware.AuthMiddleware
	Role                  *middleware.RoleMiddleware
	RateLimit             *middleware.RateLimitMiddleware
	AuthHandler           *auth.Handler
	ProfileHandler        *profile.Handler
	RBACHandler           *rbac.Handler
	SessionHandler        *sessions.Handler
	RealtimeHandler       *realtime.Handler
	RealtimeHub           *realtime.Hub
	QueueHandler          *queue.Handler
	ChatHandler           *chat.GroupHandler
	ChatModerationHandler *chat.ModerationHandler
	DirectChatHandler     *chat.DirectHandler
	ChatPresenceHandler   *chat.PresenceHandler
	ChatSendLimiter       *chat.ChatSendLimiter
	ChatUploadHandler     *chat.UploadHandler
	ChatMediaHandler      *chat.MediaHandler
	ChatSafetyHandler     *chat.SafetyHandler
	ModerationHandler     *moderation.Handler
	ScheduleHandler       *scheduling.ScheduleHandler
	CalendarHandler       *scheduling.CalendarHandler
	HomeHandler           *home.Handler
	AttendanceHandler     *attendance.Handler
	ExcuseHandler         *attendance.ExcuseHandler
	ProgressHandler       *progress.Handler
	NotificationHandler   *notifications.Handler
	// PingDatabase reports whether the database answers. The health check fails
	// without it.
	PingDatabase func(context.Context) error
	Timeout      time.Duration
	// ChatUploadTimeout overrides Timeout on the upload routes; zero selects
	// DefaultChatUploadTimeout.
	ChatUploadTimeout time.Duration
	Logger            *slog.Logger
	Metrics           *metrics.AuthMetrics
	QueueMetrics      *metrics.QueueMetrics
	ChatMetrics       *metrics.ChatMetrics
	// NotificationMetrics exposes dispatcher/retention counters (including
	// parked device attempts) on the metrics route; nil-safe like the others.
	NotificationMetrics *notifications.NotificationMetrics
	ErasureMetrics      *metrics.ErasureMetrics
	// ReportMetrics says how long open chat reports have waited (OQ-073).
	ReportMetrics *metrics.ReportMetrics
	MetricsToken  string
	// MinAppBuild is announced on every answer. No request is refused for it, so
	// a person with an old app can still sign out and close the account.
	MinAppBuild int
}

// Router wires API routes and middleware in one place.
type Router struct {
	mux *http.ServeMux
	mw  MiddlewareSet
}

// NewRouter returns a fully wired router.
func NewRouter(mw MiddlewareSet) *Router {
	router := &Router{
		mux: http.NewServeMux(),
		mw:  mw,
	}
	router.registerRoutes()
	return router
}

// Handler returns the fully wrapped HTTP handler chain.
// RateLimit.LimitByIP enforces IP budgets here (no principal yet).
// Per-user rate limiting is applied per-route inside registerRoutes, after
// auth middleware sets the principal in context.
//
// Two chains share the same core (mux + IP limiting + logging + request IDs
// + recovery): the standard chain adds the JSON content-type gate and the
// global 1 MiB body cap, while the upload chain (F-004 US3) carries the
// route-specific 21 MB multipart cap and its own timeout budget. A nested
// http.MaxBytesReader or context timeout inside the standard chain cannot
// raise the outer caps, so upload routes take their own chain.
//
// Outermost first, each chain is: request ID, log line, timeout, panic recovery,
// body cap, content type, IP limit, then the route's own auth, per-user limit and
// role checks.
func (r *Router) Handler() http.Handler {
	core := http.Handler(r.mux)
	// Apply IP-only rate limiting globally; per-user limiting is wired per-route.
	if r.mw.RateLimit != nil {
		core = r.mw.RateLimit.LimitByIP(core)
	}

	logger := r.mw.Logger
	if logger == nil {
		logger = slog.Default()
	}
	recovered := func(bodyLimited http.Handler) http.Handler {
		return phttp.RecoveryMiddleware(logger, bodyLimited)
	}
	logged := func(handler http.Handler) http.Handler {
		return phttp.RequestIDMiddleware(phttp.LoggerMiddleware(logger, handler))
	}

	standard := recovered(phttp.MaxBytesMiddleware(defaultMaxRequestBodyBytes, validationMiddleware(core)))
	upload := recovered(phttp.MaxBytesMiddleware(chat.ChatUploadMaxBodyBytes, core))

	timeout := r.mw.Timeout
	if timeout <= 0 {
		timeout = defaultRequestTimeout
	}
	timedStandard := logged(phttp.TimeoutMiddleware(timeout, standard))

	uploadTimeout := r.mw.ChatUploadTimeout
	if uploadTimeout <= 0 {
		uploadTimeout = DefaultChatUploadTimeout
	}
	timedUpload := logged(phttp.TimeoutMiddleware(uploadTimeout, upload))
	realtimeUpgrade := logged(standard)

	minAppBuild := strconv.Itoa(r.mw.MinAppBuild)
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		w.Header().Set(httpconst.HeaderMinAppBuild, minAppBuild)
		switch {
		case isRealtimeWebSocketUpgrade(req):
			realtimeUpgrade.ServeHTTP(w, req)
		case isChatUploadRequest(req):
			timedUpload.ServeHTTP(w, req)
		default:
			timedStandard.ServeHTTP(w, req)
		}
	})
}

func isRealtimeWebSocketUpgrade(req *http.Request) bool {
	return req.Method == http.MethodGet &&
		req.URL.Path == routeRealtimeWebSocketPath &&
		strings.EqualFold(req.Header.Get("Upgrade"), "websocket")
}

// isChatUploadRequest reports whether the request targets an F-004 upload
// route and therefore carries the 21 MB body cap and 60-second timeout. It
// matches the path only: unregistered methods still take the upload chain
// and fail routing, and no other route family is affected.
func isChatUploadRequest(req *http.Request) bool {
	switch req.URL.Path {
	case routeUploadsVoicePath, routeUploadsImagePath, routeUploadsFilePath:
		return true
	default:
		return false
	}
}

// requireWithUserLimit chains: auth (sets principal) → per-user rate limit → handler.
// Use this instead of Auth.Require for every protected endpoint so that the
// per-user budget is checked after the principal is known.
func (r *Router) requireWithUserLimit(next http.Handler) http.Handler {
	if r.mw.Auth == nil {
		return next
	}
	if r.mw.RateLimit == nil {
		return r.mw.Auth.Require(next)
	}
	return r.mw.Auth.Require(r.mw.RateLimit.Limit(next))
}

// revocationCheckedRoute asks Firebase whether the token was revoked. Closing an
// account needs a fresh sign-in, and a push token must not outlive a password
// reset (FR-064).
func (r *Router) revocationCheckedRoute(next http.Handler) http.Handler {
	if r.mw.RateLimit != nil {
		next = r.mw.RateLimit.Limit(next)
	}
	return r.mw.Auth.RequireRevocationChecked(next)
}

// health answers 200 when the API can use its database and 503 when it cannot.
// The reason goes to the log only, because the address is public. Do not let it
// restart the API: a restart does not repair the database.
func (r *Router) health(w http.ResponseWriter, req *http.Request) {
	err := errors.New("database check is not configured")
	if r.mw.PingDatabase != nil {
		ctx, cancel := context.WithTimeout(req.Context(), healthCheckTimeout)
		defer cancel()
		err = r.mw.PingDatabase(ctx)
	}
	if err != nil {
		phttp.RecordError(w, err)
		phttp.WriteError(w, httpconst.ErrorCodeServiceUnavailable, httpconst.ErrorMessageServiceUnavailable, http.StatusServiceUnavailable)
		return
	}
	w.WriteHeader(http.StatusOK)
}

func (r *Router) registerRoutes() {
	r.mux.Handle(routeHealth, http.HandlerFunc(r.health))
	if r.mw.Metrics != nil && r.mw.MetricsToken != "" {
		r.mux.Handle(routeMetrics, r.metricsHandler())
	}

	if r.mw.Auth != nil {
		authH := r.mw.AuthHandler

		// Registration only needs a verified Firebase token; the local user row
		// does not exist until the handler provisions it.
		var registerHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		if authH != nil {
			registerHandler = http.HandlerFunc(authH.Register)
		}
		r.mux.Handle(routeAuthRegister, r.mw.Auth.RequireVerifiedFirebase(registerHandler))

		// Sign-in and restore resolve the account themselves, because the
		// bearer middleware does not see a closed account. Both check
		// revocation, and share the per-IP limit.
		notConfigured := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		var sessionsHandler, reactivationHandler, closedDeletionHandler http.Handler = notConfigured, notConfigured, notConfigured
		if authH != nil {
			sessionsHandler, reactivationHandler = http.HandlerFunc(authH.CreateSession), http.HandlerFunc(authH.Reactivate)
			closedDeletionHandler = http.HandlerFunc(authH.DeleteClosedAccount)
		}
		r.mux.Handle(routeAuthSessions, r.mw.Auth.RequireVerifiedFirebase(sessionsHandler))
		r.mux.Handle(routeAuthReactivation, r.mw.Auth.RequireVerifiedFirebase(reactivationHandler))
		r.mux.Handle(routeAuthClosedDeletion, r.mw.Auth.RequireVerifiedFirebase(closedDeletionHandler))

		// Backend-session-scoped endpoints.
		var logoutHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		logoutAllHandler := logoutHandler
		if authH != nil {
			logoutHandler, logoutAllHandler = http.HandlerFunc(authH.Logout), http.HandlerFunc(authH.LogoutAll)
		}
		r.mux.Handle(routeAuthLogout, r.requireWithUserLimit(logoutHandler))
		// The plain check, not the revocation check: a repeat after a partial
		// failure comes with a token that Firebase has already ended.
		r.mux.Handle(routeAuthLogoutAll, r.requireWithUserLimit(logoutAllHandler))
		var fcmTokenHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		if authH != nil {
			fcmTokenHandler = http.HandlerFunc(authH.RegisterFcmToken)
		}
		r.mux.Handle(routeAuthFcmTokenPost, r.revocationCheckedRoute(fcmTokenHandler))
		var fcmTokenDeleteHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		if authH != nil {
			fcmTokenDeleteHandler = http.HandlerFunc(authH.UnregisterFcmToken)
		}
		r.mux.Handle(routeAuthFcmTokenDelete, r.requireWithUserLimit(fcmTokenDeleteHandler))
		var profileGetHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageProfileHandlerNotConfigured, http.StatusInternalServerError)
		})
		profilePutHandler, termsPutHandler := profileGetHandler, profileGetHandler
		if r.mw.ProfileHandler != nil {
			profileGetHandler = http.HandlerFunc(r.mw.ProfileHandler.GetMe)
			profilePutHandler = http.HandlerFunc(r.mw.ProfileHandler.UpdateMe)
			termsPutHandler = http.HandlerFunc(r.mw.ProfileHandler.AcceptTerms)
		}
		r.mux.Handle(routeAuthMeGet, r.requireWithUserLimit(profileGetHandler))
		r.mux.Handle(routeAuthMePut, r.requireWithUserLimit(profilePutHandler))
		r.mux.Handle(routeAuthMeTermsPut, r.requireWithUserLimit(termsPutHandler))
		closureUnavailable := http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageAuthHandlerNotConfigured, http.StatusInternalServerError)
		})
		deleteAccountHandler, deactivateAccountHandler, closureStatusHandler := closureUnavailable, closureUnavailable, closureUnavailable
		if authH != nil {
			deleteAccountHandler, deactivateAccountHandler, closureStatusHandler = authH.DeleteMe, authH.DeactivateMe, authH.ClosureStatus
		}
		r.mux.Handle(routeAuthMeDelete, r.revocationCheckedRoute(deleteAccountHandler))
		r.mux.Handle(routeAuthMeDeactivation, r.revocationCheckedRoute(deactivateAccountHandler))
		r.mux.Handle(routeAuthMeClosure, r.requireWithUserLimit(closureStatusHandler))
	}

	if r.mw.Auth != nil {
		rbacH := r.mw.RBACHandler
		var listCirclesHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			listCirclesHandler = http.HandlerFunc(rbacH.ListCircles)
		}
		r.mux.Handle(routeCirclesList, r.requireWithUserLimit(listCirclesHandler))
		var createCircleHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			createCircleHandler = http.HandlerFunc(rbacH.CreateCircle)
		}
		r.mux.Handle(routeCirclesCreate, r.requireWithUserLimit(createCircleHandler))

		var joinCircleHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			joinCircleHandler = http.HandlerFunc(rbacH.JoinCircle)
		}
		r.mux.Handle(routeCirclesJoin, r.requireWithUserLimit(joinCircleHandler))

		var joinPublicCircleHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			joinPublicCircleHandler = http.HandlerFunc(rbacH.JoinPublicCircle)
		}
		r.mux.Handle(routeCircleJoin, r.requireWithUserLimit(joinPublicCircleHandler))

		var getCircleHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			getCircleHandler = http.HandlerFunc(rbacH.GetCircle)
		}
		r.mux.Handle(routeCircleGet, r.requireWithUserLimit(getCircleHandler))

		var getCircleMembersHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			getCircleMembersHandler = http.HandlerFunc(rbacH.ListMembers)
		}
		r.mux.Handle(routeCircleMembersGet, r.requireWithUserLimit(getCircleMembersHandler))

		var discoverCirclesHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			discoverCirclesHandler = http.HandlerFunc(rbacH.DiscoverPublicCircles)
		}
		r.mux.Handle(routeCirclesDiscover, r.requireWithUserLimit(discoverCirclesHandler))

		var searchUsersHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			searchUsersHandler = http.HandlerFunc(rbacH.SearchUsers)
		}
		r.mux.Handle(routeUsersSearch, r.requireWithUserLimit(searchUsersHandler))

		var myCircleInvitationsHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		acceptCircleInvitationHandler := myCircleInvitationsHandler
		if rbacH != nil {
			myCircleInvitationsHandler = http.HandlerFunc(rbacH.ListMyCircleInvitations)
			acceptCircleInvitationHandler = http.HandlerFunc(rbacH.AcceptCircleInvitation)
		}
		r.mux.Handle(routeUserCircleInvitationsGet, r.requireWithUserLimit(myCircleInvitationsHandler))
		r.mux.Handle(routeCircleInvitationAccept, r.requireWithUserLimit(acceptCircleInvitationHandler))

		// The person who asks is not a member yet, so these have no circle role guard.
		var myJoinRequestsHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		cancelMyJoinRequestHandler := myJoinRequestsHandler
		if rbacH != nil {
			myJoinRequestsHandler = http.HandlerFunc(rbacH.ListMyJoinRequests)
			cancelMyJoinRequestHandler = http.HandlerFunc(rbacH.CancelMyJoinRequest)
		}
		r.mux.Handle(routeUserJoinRequestsGet, r.requireWithUserLimit(myJoinRequestsHandler))
		r.mux.Handle(routeMyCircleJoinRequestDel, r.requireWithUserLimit(cancelMyJoinRequestHandler))

		var listOwnershipTransfersHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		acceptOwnershipTransferHandler, refuseOwnershipTransferHandler := listOwnershipTransfersHandler, listOwnershipTransfersHandler
		if rbacH != nil {
			listOwnershipTransfersHandler = http.HandlerFunc(rbacH.ListMyOwnershipTransfers)
			acceptOwnershipTransferHandler = http.HandlerFunc(rbacH.AcceptOwnershipTransfer)
			refuseOwnershipTransferHandler = http.HandlerFunc(rbacH.RefuseOwnershipTransfer)
		}
		r.mux.Handle(routeUserOwnershipTransfersGet, r.requireWithUserLimit(listOwnershipTransfersHandler))
		r.mux.Handle(routeOwnershipTransferAccept, r.requireWithUserLimit(acceptOwnershipTransferHandler))
		r.mux.Handle(routeOwnershipTransferRefuse, r.requireWithUserLimit(refuseOwnershipTransferHandler))

		// F-008 notification history/read-state routes share one
		// not-configured fallback, mirroring the profile pair above.
		var listNotificationsHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageNotificationHandlerNotConfigured, http.StatusInternalServerError)
		})
		markNotificationReadHandler := listNotificationsHandler
		markAllNotificationsReadHandler := listNotificationsHandler
		getNotificationPreferencesHandler := listNotificationsHandler
		updateNotificationPreferencesHandler := listNotificationsHandler
		if r.mw.NotificationHandler != nil {
			listNotificationsHandler = http.HandlerFunc(r.mw.NotificationHandler.List)
			markNotificationReadHandler = http.HandlerFunc(r.mw.NotificationHandler.MarkRead)
			markAllNotificationsReadHandler = http.HandlerFunc(r.mw.NotificationHandler.MarkAllRead)
			getNotificationPreferencesHandler = http.HandlerFunc(r.mw.NotificationHandler.GetPreferences)
			updateNotificationPreferencesHandler = http.HandlerFunc(r.mw.NotificationHandler.UpdatePreferences)
		}
		r.mux.Handle(routeNotificationPreferencesGet, r.requireWithUserLimit(getNotificationPreferencesHandler))
		r.mux.Handle(routeNotificationPreferencesPut, r.requireWithUserLimit(updateNotificationPreferencesHandler))
		r.mux.Handle(routeNotificationsGet, r.requireWithUserLimit(listNotificationsHandler))
		r.mux.Handle(routeNotificationRead, r.requireWithUserLimit(markNotificationReadHandler))
		r.mux.Handle(routeNotificationsReadAll, r.requireWithUserLimit(markAllNotificationsReadHandler))
	}
	if r.mw.Auth != nil && r.mw.Role != nil {
		rbacH := r.mw.RBACHandler
		var assignRoleHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		if rbacH != nil {
			assignRoleHandler = http.HandlerFunc(rbacH.AssignRole)
		}
		// Auth runs first so the principal exists when the role guard reads it.
		r.mux.Handle(
			routeCircleAssignRole,
			r.requireWithUserLimit(r.mw.Role.RequireAny(rbac.RoleSupervisor, rbac.RoleTeacher)(assignRoleHandler)),
		)
		var circleInvitationsListHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		createCircleInvitationHandler := circleInvitationsListHandler
		revokeCircleInvitationHandler := circleInvitationsListHandler
		createOwnershipTransferHandler, cancelOwnershipTransferHandler := circleInvitationsListHandler, circleInvitationsListHandler
		listJoinRequestsHandler := circleInvitationsListHandler
		acceptJoinRequestHandler, declineJoinRequestHandler := circleInvitationsListHandler, circleInvitationsListHandler
		if rbacH != nil {
			listJoinRequestsHandler = http.HandlerFunc(rbacH.ListJoinRequests)
			acceptJoinRequestHandler = http.HandlerFunc(rbacH.AcceptJoinRequest)
			declineJoinRequestHandler = http.HandlerFunc(rbacH.DeclineJoinRequest)
			circleInvitationsListHandler = http.HandlerFunc(rbacH.ListCircleInvitations)
			createCircleInvitationHandler = http.HandlerFunc(rbacH.CreateCircleInvitation)
			revokeCircleInvitationHandler = http.HandlerFunc(rbacH.RevokeCircleInvitation)
			createOwnershipTransferHandler = http.HandlerFunc(rbacH.CreateOwnershipTransfer)
			cancelOwnershipTransferHandler = http.HandlerFunc(rbacH.CancelOwnershipTransfer)
		}
		memberCircleRoles := r.mw.Role.RequireAny(rbac.RoleStudent, rbac.RoleSupervisor, rbac.RoleTeacher)
		managerCircleRoles := r.mw.Role.RequireAny(rbac.RoleSupervisor, rbac.RoleTeacher)
		r.mux.Handle(routeCircleInvitationsGet, r.requireWithUserLimit(memberCircleRoles(circleInvitationsListHandler)))
		r.mux.Handle(routeCircleInvitationsPost, r.requireWithUserLimit(memberCircleRoles(createCircleInvitationHandler)))
		r.mux.Handle(routeCircleInvitationDelete, r.requireWithUserLimit(managerCircleRoles(revokeCircleInvitationHandler)))
		r.mux.Handle(routeCircleJoinRequestsGet, r.requireWithUserLimit(managerCircleRoles(listJoinRequestsHandler)))
		r.mux.Handle(routeCircleJoinRequestAccept, r.requireWithUserLimit(managerCircleRoles(acceptJoinRequestHandler)))
		r.mux.Handle(routeCircleJoinRequestDecline, r.requireWithUserLimit(managerCircleRoles(declineJoinRequestHandler)))
		// Only the owner, who is always a teacher, may use these; the service checks that.
		teacherCircleRole := r.mw.Role.RequireAny(rbac.RoleTeacher)
		r.mux.Handle(routeOwnershipTransferPost, r.requireWithUserLimit(teacherCircleRole(createOwnershipTransferHandler)))
		r.mux.Handle(routeOwnershipTransferDelete, r.requireWithUserLimit(teacherCircleRole(cancelOwnershipTransferHandler)))
		var refreshInviteHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageRBACHandlerNotConfigured, http.StatusInternalServerError)
		})
		removeMemberHandler := refreshInviteHandler
		archiveCircleHandler := refreshInviteHandler
		updateCircleHandler := refreshInviteHandler
		leaveCircleHandler := refreshInviteHandler
		takeOverCircleHandler := refreshInviteHandler
		if rbacH != nil {
			takeOverCircleHandler = http.HandlerFunc(rbacH.TakeOverCircle)
			refreshInviteHandler = http.HandlerFunc(rbacH.RefreshInviteCode)
			removeMemberHandler = http.HandlerFunc(rbacH.RemoveMember)
			archiveCircleHandler = http.HandlerFunc(rbacH.ArchiveCircle)
			updateCircleHandler = http.HandlerFunc(rbacH.UpdateCircle)
			leaveCircleHandler = http.HandlerFunc(rbacH.LeaveCircle)
		}
		r.mux.Handle(routeCircleRefreshInvite, r.requireWithUserLimit(r.mw.Role.RequireAny(rbac.RoleTeacher)(refreshInviteHandler)))
		r.mux.Handle(routeCircleRemoveMember, r.requireWithUserLimit(r.mw.Role.RequireAny(rbac.RoleTeacher)(removeMemberHandler)))
		r.mux.Handle(routeCircleArchive, r.requireWithUserLimit(r.mw.Role.RequireAny(rbac.RoleTeacher)(archiveCircleHandler)))
		// Supervisors may change only the join policy; the service checks that (ADR-039).
		r.mux.Handle(routeCircleUpdate, r.requireWithUserLimit(managerCircleRoles(updateCircleHandler)))
		r.mux.Handle(routeCircleLeave, r.requireWithUserLimit(memberCircleRoles(leaveCircleHandler)))
		// Only a current teacher or supervisor of an archived circle whose owner
		// is erased; the service checks that under its locks (F-001 T149).
		r.mux.Handle(routeCircleTakeover, r.requireWithUserLimit(managerCircleRoles(takeOverCircleHandler)))
	}

	if r.mw.Auth != nil {
		var sessionHandler http.Handler = http.HandlerFunc(func(w http.ResponseWriter, _ *http.Request) {
			phttp.RecordError(w, errors.New("session handler is not configured"))
			phttp.WriteError(w, httpconst.ErrorCodeInternalServerError, httpconst.ErrorMessageInternalServerError, http.StatusInternalServerError)
		})
		if r.mw.SessionHandler != nil {
			sessionHandler = r.mw.SessionHandler
		}
		r.mux.Handle(routeCircleSessionsCreate, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeCircleSessionsGet, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionStart, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionJoin, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionLeave, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionEnd, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionLock, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionParticipantsGet, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionMuteAll, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionParticipantMute, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionSpeakRequest, r.requireWithUserLimit(sessionHandler))
		r.mux.Handle(routeSessionParticipantRemove, r.requireWithUserLimit(sessionHandler))
		if r.mw.RealtimeHandler != nil {
			r.mux.Handle(routeRealtimeTicketsCreate, r.requireWithUserLimit(http.HandlerFunc(r.mw.RealtimeHandler.CreateTicket)))
		}
		if r.mw.QueueHandler != nil {
			queueHandler := r.mw.QueueHandler
			r.mux.Handle(routeSessionQueueGet, r.requireWithUserLimit(http.HandlerFunc(queueHandler.GetQueue)))
			r.mux.Handle(routeSessionQueueRoundsCreate, r.requireWithUserLimit(http.HandlerFunc(queueHandler.CreateRound)))
			r.mux.Handle(routeSessionQueueReset, r.requireWithUserLimit(http.HandlerFunc(queueHandler.ResetQueue)))
			r.mux.Handle(routeSessionQueueRoundFinish, r.requireWithUserLimit(http.HandlerFunc(queueHandler.FinishRound)))
			r.mux.Handle(routeSessionQueueAdvance, r.requireWithUserLimit(http.HandlerFunc(queueHandler.Advance)))
			r.mux.Handle(routeSessionQueueOrder, r.requireWithUserLimit(http.HandlerFunc(queueHandler.Reorder)))
			r.mux.Handle(routeSessionQueueEntryMove, r.requireWithUserLimit(http.HandlerFunc(queueHandler.MoveEntry)))
			r.mux.Handle(routeSessionQueueEntryStatus, r.requireWithUserLimit(http.HandlerFunc(queueHandler.UpdateEntryStatus)))
			r.mux.Handle(routeSessionQueueEntryGrade, r.requireWithUserLimit(http.HandlerFunc(queueHandler.GradeEntry)))
			r.mux.Handle(routeSessionQueuePolicy, r.requireWithUserLimit(http.HandlerFunc(queueHandler.UpdatePolicy)))
			r.mux.Handle(routeSessionQueueOptOut, r.requireWithUserLimit(http.HandlerFunc(queueHandler.RequestOptOut)))
			r.mux.Handle(routeSessionQueueOptOutDecision, r.requireWithUserLimit(http.HandlerFunc(queueHandler.DecideOptOutRequest)))
		}
		if r.mw.ChatHandler != nil {
			chatH := r.mw.ChatHandler
			r.mux.Handle(routeCircleMessagesGet, r.requireWithUserLimit(http.HandlerFunc(chatH.ListCircleMessages)))
			r.mux.Handle(routeCircleMessagesSearch, r.requireWithUserLimit(http.HandlerFunc(chatH.SearchCircleMessages)))
			r.mux.Handle(routeCircleMessagesPinned, r.requireWithUserLimit(http.HandlerFunc(chatH.ListPinnedCircleMessages)))
			pinHandler := http.Handler(http.HandlerFunc(chatH.PinCircleMessage))
			unpinHandler := http.Handler(http.HandlerFunc(chatH.UnpinCircleMessage))
			if r.mw.Role != nil {
				pinHandler = r.mw.Role.RequireAny(rbac.RoleTeacher, rbac.RoleSupervisor)(pinHandler)
				unpinHandler = r.mw.Role.RequireAny(rbac.RoleTeacher, rbac.RoleSupervisor)(unpinHandler)
			}
			r.mux.Handle(routeCircleMessagePin, r.requireWithUserLimit(pinHandler))
			r.mux.Handle(routeCircleMessageUnpin, r.requireWithUserLimit(unpinHandler))
			// Chat sends stack the FR-006 30-per-minute per-user-and-circle
			// fixed window on top of the generic per-user budget.
			var chatSend http.Handler = http.HandlerFunc(chatH.SendCircleMessage)
			if r.mw.ChatSendLimiter != nil {
				chatSend = r.mw.ChatSendLimiter.Limit(chatSend)
			}
			r.mux.Handle(routeCircleMessagesSend, r.requireWithUserLimit(chatSend))
			if r.mw.ChatPresenceHandler != nil {
				r.mux.Handle(routeCircleMessageRead, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatPresenceHandler.MarkCircleMessageRead)))
				r.mux.Handle(routeDirectMessageRead, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatPresenceHandler.MarkDirectMessageRead)))
				r.mux.Handle(routeCircleMessagesRead, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatPresenceHandler.MarkCircleMessagesRead)))
				r.mux.Handle(routeDirectMessagesRead, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatPresenceHandler.MarkDirectMessagesRead)))
			}
		}
		if r.mw.ChatModerationHandler != nil {
			r.mux.Handle(routeCircleMessageDelete, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatModerationHandler.DeleteCircleMessage)))
		}
		if r.mw.DirectChatHandler != nil {
			directH := r.mw.DirectChatHandler
			r.mux.Handle(routeDirectMessagesGet, r.requireWithUserLimit(http.HandlerFunc(directH.ListMessages)))
			var directSend http.Handler = http.HandlerFunc(directH.SendMessage)
			if r.mw.ChatSendLimiter != nil {
				directSend = r.mw.ChatSendLimiter.LimitDirect(directSend)
			}
			r.mux.Handle(routeDirectMessagesSend, r.requireWithUserLimit(directSend))
			r.mux.Handle(routeDirectMessageDelete, r.requireWithUserLimit(http.HandlerFunc(directH.DeleteMessage)))
		}
		// F-004 US3 chat media. The upload routes' 21 MB body cap and
		// 60-second timeout are selected by isChatUploadRequest in Handler;
		// the renewal route rides the standard chain.
		if r.mw.ChatUploadHandler != nil {
			uploadH := r.mw.ChatUploadHandler
			r.mux.Handle(routeUploadsVoice, r.requireWithUserLimit(http.HandlerFunc(uploadH.UploadVoice)))
			r.mux.Handle(routeUploadsImage, r.requireWithUserLimit(http.HandlerFunc(uploadH.UploadImage)))
			r.mux.Handle(routeUploadsFile, r.requireWithUserLimit(http.HandlerFunc(uploadH.UploadFile)))
		}
		if r.mw.ChatMediaHandler != nil {
			r.mux.Handle(routeMessageMediaURL, r.requireWithUserLimit(http.HandlerFunc(r.mw.ChatMediaHandler.RenewMessageMediaURL)))
		}
		// F-004 T102 report and block (ADR-042). The service checks what the
		// caller can see, so the routes need only authentication and the
		// per-user budget.
		if r.mw.ChatSafetyHandler != nil {
			safetyH := r.mw.ChatSafetyHandler
			r.mux.Handle(routeChatReportCreate, r.requireWithUserLimit(http.HandlerFunc(safetyH.CreateReport)))
			r.mux.Handle(routeUserBlocksGet, r.requireWithUserLimit(http.HandlerFunc(safetyH.ListBlocks)))
			r.mux.Handle(routeUserBlockPut, r.requireWithUserLimit(http.HandlerFunc(safetyH.Block)))
			r.mux.Handle(routeUserBlockDelete, r.requireWithUserLimit(http.HandlerFunc(safetyH.Unblock)))
		}
		// F-022: the handler checks the app staff mark on every staff route.
		if r.mw.ModerationHandler != nil {
			moderationH := r.mw.ModerationHandler
			r.mux.Handle(routeStaffReportsGet, r.requireWithUserLimit(moderationH.StaffOnly(moderationH.ListReports)))
			r.mux.Handle(routeStaffReportGet, r.requireWithUserLimit(moderationH.StaffOnly(moderationH.GetReport)))
			r.mux.Handle(routeStaffReportDecide, r.revocationCheckedRoute(moderationH.StaffOnly(moderationH.DecideReport)))
			r.mux.Handle(routeStaffActionReverse, r.revocationCheckedRoute(moderationH.StaffOnly(moderationH.ReverseAction)))
			r.mux.Handle(routeMyWarningsGet, r.requireWithUserLimit(http.HandlerFunc(moderationH.ListMyWarnings)))
			r.mux.Handle(routeMyWarningAcknowledge, r.requireWithUserLimit(http.HandlerFunc(moderationH.AcknowledgeWarning)))
		}
		// F-006 US1 schedule management. The service enforces circle
		// membership/role inside each command transaction, so the routes need
		// only authentication and the per-user budget.
		if r.mw.ScheduleHandler != nil {
			scheduleH := r.mw.ScheduleHandler
			r.mux.Handle(routeCircleSchedulesGet, r.requireWithUserLimit(http.HandlerFunc(scheduleH.ListSchedules)))
			r.mux.Handle(routeCircleSchedulesCreate, r.requireWithUserLimit(http.HandlerFunc(scheduleH.CreateSchedule)))
			r.mux.Handle(routeCircleScheduleChange, r.requireWithUserLimit(http.HandlerFunc(scheduleH.ChangeSchedule)))
			r.mux.Handle(routeScheduleOccurrenceChange, r.requireWithUserLimit(http.HandlerFunc(scheduleH.ChangeScheduleOccurrence)))
		}
		if r.mw.CalendarHandler != nil {
			calendarH := r.mw.CalendarHandler
			r.mux.Handle(routeCirclePlannedSessionsCreate, r.requireWithUserLimit(http.HandlerFunc(calendarH.CreateOneOff)))
			r.mux.Handle(routeSessionPlannedDetailsChange, r.requireWithUserLimit(http.HandlerFunc(calendarH.ChangeOneOff)))
			r.mux.Handle(routeScheduleOccurrenceStart, r.requireWithUserLimit(http.HandlerFunc(calendarH.StartOccurrence)))
			r.mux.Handle(routeCalendarMeGet, r.requireWithUserLimit(http.HandlerFunc(calendarH.GetPersonalMonth)))
		}
		if r.mw.HomeHandler != nil {
			r.mux.Handle(routeHomeMeGet, r.requireWithUserLimit(http.HandlerFunc(r.mw.HomeHandler.GetMine)))
		}
		if r.mw.AttendanceHandler != nil {
			attendanceH := r.mw.AttendanceHandler
			r.mux.Handle(routeSessionAttendanceGet, r.requireWithUserLimit(http.HandlerFunc(attendanceH.GetAttendance)))
			r.mux.Handle(routeSessionAttendanceCorrect, r.requireWithUserLimit(http.HandlerFunc(attendanceH.CorrectAttendance)))
		}
		// Excuse routes need no role middleware: each command rechecks the
		// role in its own transaction, and former students keep their history.
		if r.mw.ExcuseHandler != nil {
			excuseH := r.mw.ExcuseHandler
			r.mux.Handle(routeExcuseRequestsList, r.requireWithUserLimit(http.HandlerFunc(excuseH.ListExcuseRequests)))
			r.mux.Handle(routeExcuseRequestCreate, r.requireWithUserLimit(http.HandlerFunc(excuseH.CreateExcuseRequest)))
			r.mux.Handle(routeExcuseRequestGet, r.requireWithUserLimit(http.HandlerFunc(excuseH.GetExcuseRequest)))
			r.mux.Handle(routeExcuseRequestUpdate, r.requireWithUserLimit(http.HandlerFunc(excuseH.UpdateExcuseRequest)))
			r.mux.Handle(routeExcuseRequestDecide, r.requireWithUserLimit(http.HandlerFunc(excuseH.DecideExcuseRequest)))
		}
		// Progress routes need no role middleware: the progress access resolver
		// also covers former staff, who have no membership row.
		if r.mw.ProgressHandler != nil {
			progressH := r.mw.ProgressHandler
			r.mux.Handle(routeMyProgressGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMyProgress)))
			r.mux.Handle(routeMySurahProgressGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMySurahProgress)))
			r.mux.Handle(routeMyRecitationGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMyRecitation)))
			r.mux.Handle(routeMySessionsHistoryGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMySessionsHistory)))
			r.mux.Handle(routeMyCirclesHistoryGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMyCirclesHistory)))
			r.mux.Handle(routeMyProgressStatsGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMyProgressStats)))
			r.mux.Handle(routeMyDivisionProgressGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetMyDivisionProgress)))
			r.mux.Handle(routeQuranDivisionsList, r.requireWithUserLimit(http.HandlerFunc(progressH.ListQuranDivisions)))
			r.mux.Handle(routeFormerStaffCirclesGet, r.requireWithUserLimit(http.HandlerFunc(progressH.ListFormerStaffCircles)))
			r.mux.Handle(routeCircleProgressGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleProgress)))
			r.mux.Handle(routeCircleSurahInsightsGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleSurahInsights)))
			r.mux.Handle(routeSessionRecitationsList, r.requireWithUserLimit(http.HandlerFunc(progressH.ListSessionRecitations)))
			r.mux.Handle(routeCircleUserProgressGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleUserProgress)))
			r.mux.Handle(routeCircleUserSessionsGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleUserSessions)))
			r.mux.Handle(routeCircleUserSurahGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleUserSurahProgress)))
			r.mux.Handle(routeCircleUserDivisionsGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleUserDivisionProgress)))
			r.mux.Handle(routeCircleUserStatsGet, r.requireWithUserLimit(http.HandlerFunc(progressH.GetCircleUserStats)))
			r.mux.Handle(routeSurahAssessmentCreate, r.requireWithUserLimit(http.HandlerFunc(progressH.CreateSurahAssessment)))
			r.mux.Handle(routeMyAssignmentsList, r.requireWithUserLimit(http.HandlerFunc(progressH.ListMyAssignments)))
			r.mux.Handle(routeCircleAssignmentsList, r.requireWithUserLimit(http.HandlerFunc(progressH.ListCircleAssignments)))
			r.mux.Handle(routeStudentAssignmentUpdate, r.requireWithUserLimit(http.HandlerFunc(progressH.UpdateStudentAssignment)))
		}
	}
	if r.mw.SessionHandler != nil {
		r.mux.Handle(routeWebhookLiveKit, r.mw.SessionHandler)
	}
	if r.mw.RealtimeHub != nil {
		r.mux.Handle(routeRealtimeWebSocket, r.mw.RealtimeHub)
	}
}

func (r *Router) metricsHandler() http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		token := req.Header.Get(httpconst.HeaderAuthorization)
		want := httpconst.AuthSchemeBearer + " " + r.mw.MetricsToken
		if subtle.ConstantTimeCompare([]byte(token), []byte(want)) != 1 {
			phttp.WriteError(w, httpconst.ErrorCodeUnauthorized, httpconst.ErrorMessageUnauthorized, http.StatusUnauthorized)
			return
		}
		phttp.WriteJSON(w, http.StatusOK, metricsResponse{
			MetricsSummary: r.mw.Metrics.Summary(),
			Queue:          r.mw.QueueMetrics.Summary(),
			Chat:           r.mw.ChatMetrics.Summary(),
			Notifications:  r.mw.NotificationMetrics.Summary(),
			Erasure:        r.mw.ErasureMetrics.Summary(),
			Reports:        r.mw.ReportMetrics.Summary(),
		})
	})
}

type metricsResponse struct {
	metrics.MetricsSummary
	Queue         metrics.QueueMetricsSummary              `json:"queue"`
	Chat          metrics.ChatMetricsSummary               `json:"chat"`
	Notifications notifications.NotificationMetricsSummary `json:"notifications"`
	Erasure       metrics.ErasureMetricsSummary            `json:"erasure"`
	Reports       metrics.ReportMetricsSummary             `json:"reports"`
}

func validationMiddleware(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		switch r.Method {
		case http.MethodPost, http.MethodPut, http.MethodPatch:
			contentType := r.Header.Get(httpconst.HeaderContentType)
			isWebhook := r.URL.Path == pathWebhookLiveKit && contentType == httpconst.ContentTypeWebhookJSON
			if contentType == "" || isWebhook || httpconst.IsJSONContentType(contentType) {
				next.ServeHTTP(w, r)
				return
			}
			phttp.WriteError(
				w,
				httpconst.ErrorCodeValidationFailed,
				httpconst.ErrorMessageUnsupportedContentType,
				http.StatusUnsupportedMediaType,
			)
			return
		default:
			next.ServeHTTP(w, r)
		}
	})
}
