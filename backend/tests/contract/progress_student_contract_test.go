//go:build contract

package contract

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"reflect"
	"sort"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/api"
	"github.com/KarimMFadel/halaqaty/backend/internal/attendance"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/middleware"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
	"github.com/KarimMFadel/halaqaty/backend/internal/queue"
)

const progressTestUUID = "6f9619ff-8b86-4d01-b42d-00cf4fc964ff"

// progressReaderStub records what the handler asked for and returns one filled
// record, so a field missing from the wire shape is visible.
type progressReaderStub struct {
	err           error
	scope         progress.Scope
	filter        progress.SessionFilter
	page          progress.Page
	stats         progress.StatsFilter
	level         progress.DivisionLevel
	activeOnly    bool
	requestedID   string
	sessionID     string
	requestedSura int
}

func progressStubRecitation() progress.Recitation {
	return progress.Recitation{ID: progressTestUUID, SessionID: progressTestUUID, CircleID: progressTestUUID, Type: queue.RoundTypeRevision, CompletedAt: time.Now()}
}

func (s *progressReaderStub) Map(_ context.Context, scope progress.Scope) (progress.QuranMap, error) {
	s.scope = scope
	return progress.QuranMap{StudentID: testLocalUserID, Surahs: []progress.SurahProgress{{SurahID: 1, Status: progress.StatusNotStarted}}}, s.err
}

func (s *progressReaderStub) SurahDetail(_ context.Context, scope progress.Scope, surahID int, page progress.Page) (progress.SurahDetail, error) {
	s.scope, s.requestedSura, s.page = scope, surahID, page
	return progress.SurahDetail{
		CoveredRanges: []progress.AyahRange{{FromAyah: 1, ToAyah: 7}},
		Assessments:   []progress.Assessment{{ID: progressTestUUID, Outcome: progress.OutcomeMemorized}},
		Recitations:   []progress.Recitation{progressStubRecitation()},
	}, s.err
}

func (s *progressReaderStub) Recitation(_ context.Context, scope progress.Scope, id string) (progress.Recitation, error) {
	s.scope, s.requestedID = scope, id
	return progressStubRecitation(), s.err
}

func (s *progressReaderStub) SessionHistory(_ context.Context, scope progress.Scope, filter progress.SessionFilter, page progress.Page) (progress.SessionHistoryPage, error) {
	s.scope, s.filter, s.page = scope, filter, page
	status := attendance.StatusPresent
	return progress.SessionHistoryPage{Data: []progress.SessionHistoryItem{{SessionID: progressTestUUID, AttendanceStatus: &status, Recitations: []progress.Recitation{progressStubRecitation()}}}}, s.err
}

func (s *progressReaderStub) CircleHistory(_ context.Context, scope progress.Scope, activeOnly bool, page progress.Page) (progress.CircleHistoryPage, error) {
	s.scope, s.activeOnly, s.page = scope, activeOnly, page
	return progress.CircleHistoryPage{Data: []progress.CircleHistoryItem{{CircleID: progressTestUUID}}}, s.err
}

func (s *progressReaderStub) Stats(_ context.Context, scope progress.Scope, filter progress.StatsFilter) (progress.Stats, error) {
	s.scope, s.stats = scope, filter
	return progress.Stats{Buckets: []progress.StatsBucket{{}}}, s.err
}

func (s *progressReaderStub) DivisionCoverage(_ context.Context, scope progress.Scope, level progress.DivisionLevel) (progress.DivisionCoverageList, error) {
	s.scope, s.level = scope, level
	return progress.DivisionCoverageList{Level: level, Data: []progress.DivisionCoverage{{Number: 1}}}, s.err
}

func (s *progressReaderStub) QuranDivisions(context.Context) (progress.QuranDivisions, error) {
	return progress.QuranDivisions{JuzNames: []string{"name"}, Segments: []progress.DivisionSegment{{SurahID: 1}}}, s.err
}

func (s *progressReaderStub) CircleSummary(context.Context, progress.CircleScope) (progress.CircleSummary, error) {
	return progress.CircleSummary{Data: []progress.CircleStudent{{StudentID: progressTestUUID}}}, s.err
}

func (s *progressReaderStub) SessionRecitations(_ context.Context, _ progress.CircleScope, sessionID string) (progress.SessionRecitationList, error) {
	s.sessionID = sessionID
	return progress.SessionRecitationList{Data: []progress.SessionRecitation{{StudentID: progressTestUUID, Recitation: progressStubRecitation()}}}, s.err
}

func (s *progressReaderStub) SurahInsights(context.Context, progress.CircleScope) (progress.SurahInsights, error) {
	return progress.SurahInsights{Data: []progress.SurahInsight{{SurahID: 1}}}, s.err
}

// progressDeps are the handler's collaborators; nil means an allowing stub.
type progressDeps struct {
	reader      *progressReaderStub
	access      *progressAccessStub
	assessor    *progressAssessorStub
	assignments *assignmentStoreStub
}

func serveProgress(reader *progressReaderStub, path string, authenticated bool) *httptest.ResponseRecorder {
	return serveProgressRequest(progressDeps{reader: reader}, httptest.NewRequest(http.MethodGet, "/api/v1/students/me"+path, nil), authenticated)
}

func serveProgressRequest(deps progressDeps, req *http.Request, authenticated bool) *httptest.ResponseRecorder {
	if deps.reader == nil {
		deps.reader = &progressReaderStub{}
	}
	if deps.access == nil {
		deps.access = &progressAccessStub{}
	}
	if deps.assessor == nil {
		deps.assessor = &progressAssessorStub{}
	}
	if deps.assignments == nil {
		deps.assignments = &assignmentStoreStub{}
	}
	router := api.NewRouter(api.MiddlewareSet{
		Auth:            middleware.NewAuthMiddleware(&alwaysOKVerifier{}, auth.NewSessionService(30*24*time.Hour), &stubSessionRepo{sessionID: testSessionID, userID: testLocalUserID}),
		ProgressHandler: progress.NewHandler(deps.reader, deps.access, deps.assessor, deps.assignments),
	})
	if authenticated {
		req.Header.Set(httpconst.HeaderAuthorization, bearerValid)
		req.Header.Set(httpconst.HeaderSessionID, testSessionID)
	}
	rec := httptest.NewRecorder()
	router.Handler().ServeHTTP(rec, req)
	return rec
}

// wireKeys lists an object's keys; arrays are described by their first item.
func wireKeys(t *testing.T, value any) []string {
	t.Helper()
	if items, ok := value.([]any); ok {
		if len(items) == 0 {
			t.Fatal("array has no item to describe")
		}
		value = items[0]
	}
	object, ok := value.(map[string]any)
	if !ok {
		t.Fatalf("value %v is not an object", value)
	}
	keys := make([]string, 0, len(object))
	for key := range object {
		keys = append(keys, key)
	}
	sort.Strings(keys)
	return keys
}

func TestStudentProgress_ResponsesCarryEveryContractField(t *testing.T) {
	recitation := []string{"circle_id", "circle_name", "completed_at", "from_ayah", "grade", "id", "notes", "session_id", "surah_id", "surah_name_arabic", "surah_name_transliterated", "to_ayah", "type", "updated_after_access"}
	surah := []string{"ayah_count", "coverage_percent", "covered_ayahs", "is_stale", "last_practiced_at", "last_revision", "name_arabic", "name_transliterated", "recitation_count", "status", "surah_id"}
	cases := []struct {
		path   string
		fields []string
		nested map[string][]string
	}{
		{"/progress", []string{"access_until", "can_assess", "circle_id", "student_id", "surahs"}, map[string][]string{"surahs": surah}},
		{"/progress/surahs/2", []string{"assessment_suggested", "assessments", "can_assess", "covered_ranges", "next_cursor", "recitations", "surah"}, map[string][]string{
			"surah": surah, "recitations": recitation, "covered_ranges": {"from_ayah", "to_ayah"},
			"assessments": {"assessed_at", "circle_id", "circle_name", "id", "outcome", "surah_id", "surah_name_arabic", "surah_name_transliterated", "teacher_name"},
		}},
		{"/progress/divisions", []string{"data", "level"}, map[string][]string{"data": {"ayah_count", "coverage_percent", "covered_ayahs", "name_arabic", "number"}}},
		{"/recitations/" + progressTestUUID, recitation, nil},
		{"/sessions/history", []string{"data", "next_cursor"}, map[string][]string{
			"data": {"attendance_status", "attended", "circle_id", "circle_name", "practiced", "recitations", "session_id", "started_at"},
		}},
		{"/circles/history", []string{"data", "next_cursor"}, map[string][]string{
			"data": {"attended_sessions", "circle_id", "circle_name", "is_active_member", "last_session_at", "practiced_sessions"},
		}},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			rec := serveProgress(&progressReaderStub{}, tc.path, true)
			var body map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &body); rec.Code != http.StatusOK || err != nil {
				t.Fatalf("status %d, decode error %v, body %s", rec.Code, err, rec.Body.String())
			}
			if got := wireKeys(t, body); !reflect.DeepEqual(got, tc.fields) {
				t.Fatalf("fields = %v, want %v", got, tc.fields)
			}
			for field, want := range tc.nested {
				if got := wireKeys(t, body[field]); !reflect.DeepEqual(got, want) {
					t.Fatalf("%s fields = %v, want %v", field, got, want)
				}
			}
		})
	}
}

func TestStudentProgress_ForwardsFiltersForTheCallerOnly(t *testing.T) {
	circle := progressTestUUID
	after := progress.Cursor{At: time.Date(2026, 3, 5, 20, 30, 0, 123456000, time.UTC), ID: progressTestUUID}
	day := func(d int) *time.Time {
		at := time.Date(2026, 3, d, 0, 0, 0, 0, time.UTC)
		return &at
	}
	cases := []struct {
		path string
		want progressReaderStub
	}{
		{"/progress", progressReaderStub{scope: progress.Self(testLocalUserID, nil)}},
		{"/progress?circle_id=" + circle, progressReaderStub{scope: progress.Self(testLocalUserID, &circle)}},
		{"/progress/divisions", progressReaderStub{scope: progress.Self(testLocalUserID, nil), level: progress.DivisionJuz}},
		{"/progress/divisions?level=rub&circle_id=" + circle, progressReaderStub{scope: progress.Self(testLocalUserID, &circle), level: progress.DivisionRub}},
		{"/progress/surahs/114?limit=5", progressReaderStub{scope: progress.Self(testLocalUserID, nil), requestedSura: 114, page: progress.Page{Limit: 5}}},
		{"/sessions/history?cursor=" + after.String(), progressReaderStub{scope: progress.Self(testLocalUserID, nil), page: progress.Page{Limit: 20, After: &after}}},
		{"/recitations/" + circle, progressReaderStub{scope: progress.Self(testLocalUserID, nil), requestedID: circle}},
		{"/circles/history?active_only=true", progressReaderStub{scope: progress.Self(testLocalUserID, nil), activeOnly: true, page: progress.Page{Limit: 20}}},
		{"/sessions/history?practiced_only=true&from_date=2026-03-01&to_date=2026-03-31&circle_id=" + circle, progressReaderStub{
			scope: progress.Self(testLocalUserID, &circle), page: progress.Page{Limit: 20},
			filter: progress.SessionFilter{PracticedOnly: true, FromDate: day(1), ToDate: day(31)},
		}},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			got := &progressReaderStub{}
			if rec := serveProgress(got, tc.path, true); rec.Code != http.StatusOK {
				t.Fatalf("status %d, body %s", rec.Code, rec.Body.String())
			}
			if !reflect.DeepEqual(*got, tc.want) {
				t.Fatalf("request = %+v, want %+v", *got, tc.want)
			}
		})
	}
}

func TestStudentProgress_RejectsInvalidParameters(t *testing.T) {
	cases := []struct{ path, field string }{
		{"/progress?circle_id=nope", "circle_id"},
		{"/progress/divisions?level=surah", "level"},
		{"/progress/divisions?circle_id=nope", "circle_id"},
		{"/progress/surahs/0", "surah_id"},
		{"/progress/surahs/115", "surah_id"},
		{"/progress/surahs/fatiha", "surah_id"},
		{"/progress/surahs/1?limit=101", "limit"},
		{"/progress/surahs/1?cursor=broken", "cursor"},
		{"/sessions/history?limit=0", "limit"},
		{"/sessions/history?practiced_only=maybe", "practiced_only"},
		{"/sessions/history?from_date=01-02-2026", "from_date"},
		{"/sessions/history?to_date=2026-02-30", "to_date"},
		{"/sessions/history?from_date=2026-03-02&to_date=2026-03-01", "from_date"},
		{"/circles/history?active_only=maybe", "active_only"},
		{"/circles/history?cursor=broken", "cursor"},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			rec := serveProgress(&progressReaderStub{}, tc.path, true)
			var body struct {
				Error struct {
					Fields map[string]string `json:"fields"`
				} `json:"error"`
			}
			if err := json.Unmarshal(rec.Body.Bytes(), &body); rec.Code != http.StatusBadRequest || err != nil || body.Error.Fields[tc.field] == "" {
				t.Fatalf("status %d, body %s; want 400 naming %s", rec.Code, rec.Body.String(), tc.field)
			}
		})
	}
}

func TestStudentProgress_MapsFailures(t *testing.T) {
	var logs bytes.Buffer
	previous := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&logs, nil)))
	t.Cleanup(func() { slog.SetDefault(previous) })
	paths := []string{"/progress", "/progress/surahs/1", "/recitations/" + progressTestUUID, "/sessions/history", "/circles/history", "/progress/stats", "/progress/divisions"}
	for _, path := range paths {
		if rec := serveProgress(&progressReaderStub{}, path, false); rec.Code != http.StatusUnauthorized {
			t.Errorf("%s without a session: status %d, want 401", path, rec.Code)
		}
		if rec := serveProgress(&progressReaderStub{err: errors.New("database down")}, path, true); rec.Code != http.StatusInternalServerError {
			t.Errorf("%s with a failing store: status %d, want 500", path, rec.Code)
		}
		if !strings.Contains(logs.String(), "database down") {
			t.Errorf("%s with a failing store: cause not logged", path)
		}
		logs.Reset()
		if rec := serveProgress(&progressReaderStub{err: progress.ErrForbidden}, path, true); rec.Code != http.StatusForbidden {
			t.Errorf("%s outside the scope: status %d, want 403", path, rec.Code)
		}
	}
	if rec := serveProgress(&progressReaderStub{err: progress.ErrNotFound}, "/recitations/"+progressTestUUID, true); rec.Code != http.StatusNotFound {
		t.Errorf("missing recitation: status %d, want 404", rec.Code)
	}
	if rec := serveProgress(&progressReaderStub{}, "/recitations/not-a-uuid", true); rec.Code != http.StatusNotFound {
		t.Errorf("malformed recitation ID: status %d, want 404", rec.Code)
	}
}
