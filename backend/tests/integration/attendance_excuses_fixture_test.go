//go:build integration

package integration

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
	"github.com/KarimMFadel/halaqaty/backend/internal/rbac"
	"github.com/KarimMFadel/halaqaty/backend/internal/scheduling"
	"github.com/KarimMFadel/halaqaty/backend/internal/sessions"
	"github.com/KarimMFadel/halaqaty/backend/internal/testsupport"
	"github.com/jackc/pgx/v5/pgxpool"
)

// excuseMedia accepts every room. ensure lets a test stop a session start while
// its transaction holds its locks.
type excuseMedia struct {
	sessions.SessionMediaGateway
	ensure func()
}

func (m *excuseMedia) EnsureRoom(context.Context, sessions.MediaRoomRef, sessions.MediaMode) error {
	if m.ensure != nil {
		m.ensure()
	}
	return nil
}

func (m *excuseMedia) CloseRoom(context.Context, sessions.MediaRoomRef) error { return nil }

func (m *excuseMedia) IssueConnection(context.Context, sessions.MediaRoomRef, string, sessions.MediaGrants) (sessions.MediaConnection, error) {
	return sessions.MediaConnection{Endpoint: "wss://example.test", Credential: "test", ExpiresAt: time.Now().Add(time.Hour)}, nil
}

// excuseAPI is a circle with one teacher, one supervisor, and two students
// behind the real router, services, and database.
type excuseAPI struct {
	*progressAPI
	t                                       *testing.T
	teacher, supervisor, student, classmate string
	circle                                  string
	schedules                               *scheduling.ScheduleService
	planned                                 *scheduling.PlannedSessionService
	starts                                  *scheduling.OccurrenceStartService
	sessions                                *sessions.Repository
	live                                    *sessions.Service
	attendance                              *attendance.Repository
	excuses                                 *attendance.ExcuseRepository
	media                                   *excuseMedia
	logs                                    *bytes.Buffer
}

func newExcuseAPI(t *testing.T) *excuseAPI {
	t.Helper()
	return newExcuseAPIOn(t, testsupport.NewProgressFixture(t))
}

// newExcuseAPIWithDeadlockTimeout serves the API from a pool whose sessions
// look for a deadlock only after waiting this long. Only the side whose timeout
// passes first looks, and PostgreSQL cancels that side.
func newExcuseAPIWithDeadlockTimeout(t *testing.T, timeout string) *excuseAPI {
	t.Helper()
	f := testsupport.NewProgressFixture(t)
	config := f.Pool.Config()
	config.ConnConfig.RuntimeParams["deadlock_timeout"] = timeout
	pool, err := pgxpool.NewWithConfig(context.Background(), config)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(pool.Close)
	f.Pool = pool
	return newExcuseAPIOn(t, f)
}

func newExcuseAPIOn(t *testing.T, f *testsupport.ProgressFixture) *excuseAPI {
	t.Helper()
	a := &excuseAPI{
		t: t, media: &excuseMedia{}, logs: new(bytes.Buffer),
		attendance: attendance.NewRepository(f.Pool), excuses: attendance.NewExcuseRepository(f.Pool),
		sessions: sessions.NewSessionRepository(f.Pool),
	}
	a.sessions.SetAttendanceLifecycle(a.attendance)
	// The sessions here are planned in 2035; their start times have come.
	a.sessions.SetClock(func() time.Time { return time.Date(2100, 1, 1, 0, 0, 0, 0, time.UTC) })
	live, err := sessions.NewServiceWithRoomKey(a.sessions, a.media, rbac.NewRepository(f.Pool), []byte("excuse-test-room-key"))
	if err != nil {
		t.Fatal(err)
	}
	a.live = live
	schedules := scheduling.NewScheduleRepository(f.Pool)
	a.schedules, a.planned = scheduling.NewScheduleService(schedules), scheduling.NewPlannedSessionService(schedules)
	a.starts = scheduling.NewOccurrenceStartService(schedules, live)
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewJSONHandler(a.logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	members, chats, turns := rbac.NewRepository(f.Pool), chat.NewRepository(f.Pool), queue.NewQueueRepository(f.Pool)
	router := api.NewRouter(api.MiddlewareSet{
		Auth:              middleware.NewAuthMiddleware(tokenIsUser{}, auth.NewSessionService(time.Hour), tokenIsUser{}),
		SessionHandler:    sessions.NewHandler(live),
		QueueHandler:      queue.NewHandler(turns, queue.NewRoundService(turns), queue.NewTurnService(turns), queue.NewPolicyService(turns), queue.NewOptOutService(turns)),
		ChatHandler:       chat.NewGroupHandler(chat.NewGroupService(chats, members, nil, nil)),
		DirectChatHandler: chat.NewDirectHandler(chat.NewDirectService(chats, nil)),
		AttendanceHandler: attendance.NewHandler(attendance.NewCorrectionService(a.attendance)),
		ExcuseHandler:     attendance.NewExcuseHandler(attendance.NewExcuseService(a.excuses)),
		CalendarHandler:   scheduling.NewCalendarHandler(a.planned, a.starts, scheduling.NewCalendarService(schedules)),
		ScheduleHandler:   scheduling.NewScheduleHandler(a.schedules),
		ProgressHandler:   progress.NewHandler(progress.NewReader(f.Pool), progress.NewResolver(f.Pool), progress.NewAssessor(f.Pool), progress.NewAssignments(f.Pool)),
		Logger:            slog.New(slog.NewJSONHandler(a.logs, nil)),
	})
	a.progressAPI = &progressAPI{ProgressFixture: f, handler: router.Handler(), now: time.Now().UTC().Truncate(time.Second)}
	a.teacher, a.supervisor = f.User("Teacher"), f.User("Supervisor")
	a.student, a.classmate = f.User("Maryam"), f.User("Classmate")
	a.circle = f.Circle("Home", a.teacher)
	f.Join(a.circle, a.supervisor, "supervisor")
	f.Join(a.circle, a.student, "student")
	f.Join(a.circle, a.classmate, "student")
	return a
}

func (a *excuseAPI) send(caller, method, path string, body any) *httptest.ResponseRecorder {
	a.t.Helper()
	encoded, ok := body.(string)
	if !ok {
		raw, err := json.Marshal(body)
		if err != nil {
			a.t.Fatal(err)
		}
		encoded = string(raw)
	}
	req := httptest.NewRequest(method, "/api/v1"+path, strings.NewReader(encoded))
	req.Header.Set(httpconst.HeaderAuthorization, "Bearer "+caller)
	req.Header.Set(httpconst.HeaderSessionID, caller)
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	req.Header.Set(httpconst.HeaderIdempotencyKey, a.key())
	rec := httptest.NewRecorder()
	a.handler.ServeHTTP(rec, req)
	return rec
}

func (a *excuseAPI) key() string {
	return fmt.Sprintf("key-%d", time.Now().UnixNano())
}

func (a *excuseAPI) decode(rec *httptest.ResponseRecorder, want int) attendance.ExcuseRequest {
	a.t.Helper()
	var request attendance.ExcuseRequest
	if err := json.Unmarshal(rec.Body.Bytes(), &request); rec.Code != want || err != nil {
		a.t.Fatalf("status %d, want %d: %v, body %s", rec.Code, want, err, rec.Body.String())
	}
	return request
}

func (a *excuseAPI) expect(rec *httptest.ResponseRecorder, want int) {
	a.t.Helper()
	if rec.Code != want {
		a.t.Fatalf("status %d, want %d, body %s", rec.Code, want, rec.Body.String())
	}
}

func sessionTarget(id string) map[string]any { return map[string]any{"session_id": id} }

func dateTarget(schedule string, date time.Time) map[string]any {
	return map[string]any{"schedule_id": schedule, "original_local_date": date.Format(time.DateOnly)}
}

func (a *excuseAPI) trySubmit(caller string, target map[string]any, reason string) *httptest.ResponseRecorder {
	a.t.Helper()
	return a.send(caller, http.MethodPost, "/circles/"+a.circle+"/excuse-requests", map[string]any{"target": target, "reason": reason})
}

func (a *excuseAPI) submit(target map[string]any) attendance.ExcuseRequest {
	a.t.Helper()
	return a.decode(a.trySubmit(a.student, target, "PRIVATE-CANARY"), http.StatusCreated)
}

func (a *excuseAPI) tryDecide(caller, id, decision string, version int64) *httptest.ResponseRecorder {
	a.t.Helper()
	return a.send(caller, http.MethodPost, "/excuse-requests/"+id+"/decisions", map[string]any{"decision": decision, "expected_version": version})
}

func (a *excuseAPI) decide(request attendance.ExcuseRequest, decision string) attendance.ExcuseRequest {
	a.t.Helper()
	return a.decode(a.tryDecide(a.teacher, request.ID, decision, request.Version), http.StatusOK)
}

func (a *excuseAPI) tryEdit(caller, id, reason string, version int64) *httptest.ResponseRecorder {
	a.t.Helper()
	return a.send(caller, http.MethodPatch, "/excuse-requests/"+id, map[string]any{"reason": reason, "expected_version": version})
}

func (a *excuseAPI) read(caller, id string) attendance.ExcuseRequest {
	a.t.Helper()
	return a.decode(a.get(caller, "/excuse-requests/"+id), http.StatusOK)
}

func (a *excuseAPI) correct(session, student, status string) {
	a.t.Helper()
	a.expect(a.send(a.teacher, http.MethodPatch, "/sessions/"+session+"/attendance/"+student, map[string]any{"status": status, "reason": "Direct correction"}), http.StatusOK)
}

// startAdHoc starts a live session, so both students are on its roster.
func (a *excuseAPI) startAdHoc() string {
	a.t.Helper()
	session, err := a.sessions.CreateAdHocSession(context.Background(), a.circle, a.teacher)
	if err != nil {
		a.t.Fatal(err)
	}
	a.start(session.ID)
	return session.ID
}

func (a *excuseAPI) start(session string) {
	a.t.Helper()
	if _, _, err := a.live.StartSession(context.Background(), a.teacher, session); err != nil {
		a.t.Fatalf("start session: %v", err)
	}
}

func (a *excuseAPI) join(session, user string) {
	a.t.Helper()
	if _, _, err := a.live.JoinSession(context.Background(), user, session); err != nil {
		a.t.Fatalf("join session: %v", err)
	}
}

func (a *excuseAPI) end(session string) {
	a.t.Helper()
	if _, err := a.sessions.EndSession(context.Background(), session, sessions.EndReasonManual); err != nil {
		a.t.Fatalf("end session: %v", err)
	}
}

// endedSession is a finished session that both students missed.
func (a *excuseAPI) endedSession() string {
	a.t.Helper()
	session := a.startAdHoc()
	a.end(session)
	return session
}

func (a *excuseAPI) finalizeAgain(session string) {
	a.t.Helper()
	if err := a.attendance.Finalize(context.Background(), session); err != nil {
		a.t.Fatalf("finalize again: %v", err)
	}
}

func (a *excuseAPI) effective(session, user string) string {
	a.t.Helper()
	var status *string
	if err := a.Pool.QueryRow(context.Background(), `SELECT effective_status FROM session_attendance WHERE session_id=$1::uuid AND user_id=$2::uuid`, session, user).Scan(&status); err != nil {
		a.t.Fatal(err)
	}
	if status == nil {
		return ""
	}
	return *status
}

func (a *excuseAPI) expectEffective(session, want string) {
	a.t.Helper()
	if got := a.effective(session, a.student); got != want {
		a.t.Fatalf("effective attendance = %q, want %q", got, want)
	}
}

func (a *excuseAPI) count(sql string, args ...any) int {
	a.t.Helper()
	var n int
	if err := a.Pool.QueryRow(context.Background(), sql, args...).Scan(&n); err != nil {
		a.t.Fatal(err)
	}
	return n
}

func (a *excuseAPI) notices(user, kind string) int {
	a.t.Helper()
	return a.count(`SELECT count(*) FROM notifications WHERE user_id=$1::uuid AND type=$2`, user, kind)
}

func (a *excuseAPI) decisions(id string) int {
	a.t.Helper()
	return a.count(`SELECT count(*) FROM attendance_excuse_decisions WHERE request_id=$1::uuid`, id)
}

var excuseMonday = time.Date(2035, 1, 1, 0, 0, 0, 0, time.UTC)

func weeklyPlan(weekday int, from time.Time) scheduling.RevisionRecord {
	return scheduling.RevisionRecord{
		Revision: scheduling.Revision{Mode: scheduling.ModeWeekdayPattern, EffectiveLocalDate: excuseMonday, AnchorLocalDate: from, WeekCadence: 1, Weekdays: []int{weekday}},
		Title:    "Hifz", StartLocalTime: scheduling.LocalClock{Hour: 20}, EndLocalTime: scheduling.LocalClock{Hour: 21}, DurationMinutes: 60, Timezone: "Asia/Riyadh",
	}
}

// mondays plans a weekly Monday series.
func (a *excuseAPI) mondays() string {
	a.t.Helper()
	schedule, err := a.schedules.Create(context.Background(), scheduling.CreateScheduleCommand{ActorID: a.teacher, CircleID: a.circle, IdempotencyKey: a.key(), Plan: weeklyPlan(1, excuseMonday)})
	if err != nil {
		a.t.Fatalf("create schedule: %v", err)
	}
	return schedule.ID
}

func (a *excuseAPI) startOccurrence(schedule string, date time.Time) string {
	a.t.Helper()
	session, _, err := a.starts.StartOccurrence(context.Background(), scheduling.StartOccurrenceCommand{ActorID: a.teacher, CircleID: a.circle, ScheduleID: schedule, OriginalLocalDate: date, IdempotencyKey: a.key()})
	if err != nil {
		a.t.Fatalf("start occurrence: %v", err)
	}
	return session.ID
}

// oneOff plans a single session in the morning, clear of the weekly series.
func (a *excuseAPI) oneOff() string {
	a.t.Helper()
	plan := weeklyPlan(1, excuseMonday)
	view, err := a.planned.Create(context.Background(), scheduling.CreatePlannedSessionCommand{ActorID: a.teacher, CircleID: a.circle, IdempotencyKey: a.key(), Plan: scheduling.PlannedSessionPlan{
		LocalDate: excuseMonday, StartLocalTime: scheduling.LocalClock{Hour: 9}, EndLocalTime: scheduling.LocalClock{Hour: 10}, DurationMinutes: plan.DurationMinutes, Timezone: plan.Timezone, Title: "Review",
	}})
	if err != nil {
		a.t.Fatalf("plan session: %v", err)
	}
	return view.ID
}

func (a *excuseAPI) archive() {
	a.t.Helper()
	a.Exec(`UPDATE circles SET is_archived = TRUE WHERE id = $1::uuid`, a.circle)
}
