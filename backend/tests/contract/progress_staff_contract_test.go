//go:build contract

package contract

import (
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"reflect"
	"strings"
	"testing"
	"time"

	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

const (
	progressCircleID  = "00000000-0000-0000-0000-0000000000c1"
	progressStudentID = "00000000-0000-0000-0000-0000000000a1"
	progressCircle    = "/circles/" + progressCircleID
	progressStudent   = progressCircle + "/progress/" + progressStudentID
)

// progressAccessStub allows everything unless err is set, and records the
// request. The student's own scope stands in for a resolved one, because only
// the real resolver can create a staff scope.
type progressAccessStub struct {
	err     error
	student progress.StudentAccess
	circle  [2]string
	active  [2]string
	former  string
}

func (s *progressAccessStub) ResolveStudent(_ context.Context, access progress.StudentAccess) (progress.Scope, error) {
	s.student = access
	return progress.Self(access.StudentID, nil), s.err
}

func (s *progressAccessStub) ResolveCircle(_ context.Context, callerID, circleID string) (progress.CircleScope, error) {
	s.circle = [2]string{callerID, circleID}
	return progress.CircleScope{}, s.err
}

func (s *progressAccessStub) ResolveActiveCircle(_ context.Context, callerID, circleID string) (progress.CircleScope, error) {
	s.active = [2]string{callerID, circleID}
	return progress.CircleScope{}, s.err
}

func (s *progressAccessStub) FormerCircles(_ context.Context, callerID string) (progress.FormerCircleList, error) {
	s.former = callerID
	return progress.FormerCircleList{Data: []progress.FormerCircle{{CircleID: progressTestUUID}}}, s.err
}

type progressAssessorStub struct {
	err     error
	command progress.AssessmentCommand
}

func (s *progressAssessorStub) Assess(_ context.Context, command progress.AssessmentCommand) (progress.Assessment, error) {
	s.command = command
	return progress.Assessment{ID: progressTestUUID, Outcome: command.Outcome}, s.err
}

func getProgress(deps progressDeps, path string) *httptest.ResponseRecorder {
	return serveProgressRequest(deps, httptest.NewRequest(http.MethodGet, "/api/v1"+path, nil), true)
}

func postAssessment(deps progressDeps, path, key, body string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodPost, "/api/v1"+path, strings.NewReader(body))
	req.Header.Set(httpconst.HeaderContentType, httpconst.ContentTypeApplicationJSON)
	if key != "" {
		req.Header.Set(httpconst.HeaderIdempotencyKey, key)
	}
	return serveProgressRequest(deps, req, true)
}

func TestStaffProgress_ResponsesCarryEveryContractField(t *testing.T) {
	rate := []string{"denominator", "numerator", "percent"}
	totals := []string{"attendance", "attendance_counts", "practice", "recitation_count", "recited_ayahs"}
	stats := map[string][]string{"totals": totals, "buckets": append([]string{"attendance", "attendance_counts", "bucket_start"}, totals[2:]...)}
	statsFields := []string{"buckets", "from_date", "period", "timezone", "to_date", "totals"}
	cases := []struct {
		path   string
		fields []string
		nested map[string][]string
	}{
		{"/progress/former-circles", []string{"data"}, map[string][]string{"data": {"access_until", "circle_id", "circle_name"}}},
		{progressCircle + "/progress", []string{"access_until", "circle_id", "data"}, map[string][]string{
			"data": {"attendance", "display_name", "is_active_member", "last_practiced_at", "practice", "sessions_without_recitation", "student_id", "support_flag"},
		}},
		{progressCircle + "/surah-insights", []string{"circle_id", "data"}, map[string][]string{
			"data": {"student_count", "surah_id", "surah_name_arabic", "surah_name_transliterated", "weak_grade_count"},
		}},
		{progressStudent + "/divisions", []string{"data", "level"}, map[string][]string{"data": {"ayah_count", "coverage_percent", "covered_ayahs", "name_arabic", "number"}}},
		{"/quran/divisions", []string{"juz_names", "segments"}, map[string][]string{
			"segments": {"from_ayah", "hizb", "juz", "rub", "surah_id", "surah_name_arabic", "surah_name_transliterated", "to_ayah"},
		}},
		{"/students/me/progress/stats", statsFields, stats},
		{progressStudent + "/stats", statsFields, stats},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			rec := getProgress(progressDeps{}, tc.path)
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
			if totals, ok := body["totals"].(map[string]any); ok {
				if got := wireKeys(t, totals["attendance"]); !reflect.DeepEqual(got, rate) {
					t.Fatalf("rate fields = %v, want %v", got, rate)
				}
				if got, want := wireKeys(t, totals["attendance_counts"]), []string{"absent", "excused_with_recitation", "excused_without_recitation", "late", "present"}; !reflect.DeepEqual(got, want) {
					t.Fatalf("attendance count fields = %v, want %v", got, want)
				}
			}
		})
	}
}

// The handler passes the caller and the request on; it decides nothing itself.
func TestStaffProgress_AsksTheResolverAsTheCaller(t *testing.T) {
	student := func(view progress.View) progressAccessStub {
		return progressAccessStub{student: progress.StudentAccess{CallerID: testLocalUserID, CircleID: progressCircleID, StudentID: progressStudentID, View: view}}
	}
	circle := progressAccessStub{circle: [2]string{testLocalUserID, progressCircleID}}
	cases := []struct {
		path string
		want progressAccessStub
	}{
		{"/progress/former-circles", progressAccessStub{former: testLocalUserID}},
		{progressCircle + "/progress", circle},
		{progressCircle + "/surah-insights", circle},
		{progressStudent, student(progress.ViewCircle)},
		{progressStudent + "?scope=all", student(progress.ViewAll)},
		{progressStudent + "/sessions?scope=circle", student(progress.ViewCircle)},
		{progressStudent + "/sessions?scope=all", student(progress.ViewAll)},
		{progressStudent + "/surahs/2?scope=all", student(progress.ViewAll)},
		{progressStudent + "/divisions", student(progress.ViewCircle)},
		{progressStudent + "/divisions?scope=all", student(progress.ViewAll)},
		{progressStudent + "/stats?scope=all", student(progress.ViewCircle)},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			access := &progressAccessStub{}
			if rec := getProgress(progressDeps{access: access}, tc.path); rec.Code != http.StatusOK {
				t.Fatalf("status %d, body %s", rec.Code, rec.Body.String())
			}
			if *access != tc.want {
				t.Fatalf("access request = %+v, want %+v", *access, tc.want)
			}
		})
	}
}

func TestStaffProgress_ForwardsPagesAndPeriods(t *testing.T) {
	after := progress.Cursor{At: time.Date(2026, 3, 5, 20, 30, 0, 0, time.UTC), ID: progressTestUUID}
	from, to := time.Date(2026, 3, 1, 0, 0, 0, 0, time.UTC), time.Date(2026, 3, 31, 0, 0, 0, 0, time.UTC)
	resolved := progress.Self(progressStudentID, nil)
	page := progress.Page{Limit: 5, After: &after}
	cases := []struct {
		path string
		want progressReaderStub
	}{
		{progressStudent + "/sessions?limit=5&cursor=" + after.String(), progressReaderStub{scope: resolved, page: page}},
		{progressStudent + "/surahs/114?limit=5&cursor=" + after.String(), progressReaderStub{scope: resolved, page: page, requestedSura: 114}},
		{progressStudent + "/divisions?level=hizb", progressReaderStub{scope: resolved, level: progress.DivisionHizb}},
		{progressStudent + "/stats", progressReaderStub{scope: resolved, stats: progress.StatsFilter{Period: progress.PeriodWeek}}},
		{"/students/me/progress/stats?period=month&from_date=2026-03-01&to_date=2026-03-31", progressReaderStub{
			scope: progress.Self(testLocalUserID, nil), stats: progress.StatsFilter{Period: progress.PeriodMonth, FromDate: &from, ToDate: &to},
		}},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			got := &progressReaderStub{}
			if rec := getProgress(progressDeps{reader: got}, tc.path); rec.Code != http.StatusOK {
				t.Fatalf("status %d, body %s", rec.Code, rec.Body.String())
			}
			if !reflect.DeepEqual(*got, tc.want) {
				t.Fatalf("request = %+v, want %+v", *got, tc.want)
			}
		})
	}
}

func TestStaffProgress_RejectsInvalidParameters(t *testing.T) {
	cases := []struct{ path, field string }{
		{"/circles/nope/progress/" + progressStudentID, "circle_id"},
		{progressCircle + "/progress/nope", "user_id"},
		{progressStudent + "?scope=everything", "scope"},
		{progressStudent + "/sessions?limit=0", "limit"},
		{progressStudent + "/sessions?cursor=broken", "cursor"},
		{progressStudent + "/surahs/115", "surah_id"},
		{progressStudent + "/divisions?level=page", "level"},
		{progressStudent + "/divisions?scope=everything", "scope"},
		{progressStudent + "/stats?period=year", "period"},
		{progressStudent + "/stats?from_date=2026-02-30", "from_date"},
		{"/students/me/progress/stats?to_date=tomorrow", "to_date"},
		{"/students/me/progress/stats?circle_id=nope", "circle_id"},
	}
	for _, tc := range cases {
		t.Run(tc.path, func(t *testing.T) {
			access := &progressAccessStub{}
			rec := getProgress(progressDeps{access: access}, tc.path)
			if rec.Code != http.StatusBadRequest || !strings.Contains(rec.Body.String(), `"fields":{"`+tc.field+`":`) {
				t.Fatalf("status %d, body %s; want 400 naming %s", rec.Code, rec.Body.String(), tc.field)
			}
			if *access != (progressAccessStub{}) {
				t.Fatal("invalid request reached the resolver")
			}
		})
	}
	// The circle lists define no 400.
	if rec := getProgress(progressDeps{}, "/circles/nope/progress"); rec.Code != http.StatusForbidden {
		t.Errorf("malformed circle ID on a circle list: status %d, want 403", rec.Code)
	}
}

func TestStaffProgress_MapsResolverRefusals(t *testing.T) {
	paths := []string{progressCircle + "/progress", progressCircle + "/surah-insights", progressStudent, progressStudent + "/sessions", progressStudent + "/surahs/1", progressStudent + "/divisions", progressStudent + "/stats"}
	for err, want := range map[error]int{progress.ErrForbidden: http.StatusForbidden, progress.ErrNotFound: http.StatusNotFound, errors.New("database down"): http.StatusInternalServerError} {
		for _, path := range paths {
			reader := &progressReaderStub{}
			rec := getProgress(progressDeps{reader: reader, access: &progressAccessStub{err: err}}, path)
			if rec.Code != want || strings.Contains(rec.Body.String(), "database") {
				t.Errorf("%s with %q: status %d, body %s; want %d", path, err, rec.Code, rec.Body.String(), want)
			}
			if !reflect.DeepEqual(*reader, progressReaderStub{}) {
				t.Errorf("%s with %q: refused request reached the reader", path, err)
			}
		}
	}
}

func TestQuranDivisions_NeedsOnlyASignedInCaller(t *testing.T) {
	const path = "/api/v1/quran/divisions"
	if rec := serveProgressRequest(progressDeps{}, httptest.NewRequest(http.MethodGet, path, nil), false); rec.Code != http.StatusUnauthorized {
		t.Errorf("without a session: status %d, want 401", rec.Code)
	}
	failing := progressDeps{reader: &progressReaderStub{err: errors.New("database down")}}
	if rec := serveProgressRequest(failing, httptest.NewRequest(http.MethodGet, path, nil), true); rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "database") {
		t.Errorf("failing store: status %d, body %s; want a plain 500", rec.Code, rec.Body.String())
	}
}

func TestSurahAssessment_RecordsTheCallersDecision(t *testing.T) {
	assessor := &progressAssessorStub{}
	rec := postAssessment(progressDeps{assessor: assessor}, progressStudent+"/surahs/2/assessments", "key-1", `{"outcome":"needs_revision"}`)
	want := progress.AssessmentCommand{
		TeacherID: testLocalUserID, CircleID: progressCircleID, StudentID: progressStudentID, SurahID: 2,
		Outcome: progress.OutcomeNeedsRevision, IdempotencyKey: "key-1",
	}
	if rec.Code != http.StatusCreated || assessor.command != want {
		t.Fatalf("status %d, command %+v; want 201 and %+v", rec.Code, assessor.command, want)
	}
}

func TestSurahAssessment_MapsFailures(t *testing.T) {
	const valid = `{"outcome":"memorized"}`
	path := progressStudent + "/surahs/2/assessments"
	cases := []struct {
		name, path, key, body string
		err                   error
		status                int
		text                  string
	}{
		{"missing key", path, "", valid, nil, http.StatusBadRequest, "idempotency_key"},
		{"long key", path, strings.Repeat("k", 129), valid, nil, http.StatusBadRequest, "idempotency_key"},
		{"key that is not text", path, "\xff", valid, nil, http.StatusBadRequest, "idempotency_key"},
		{"malformed body", path, "key", `{"outcome"`, nil, http.StatusBadRequest, "body"},
		{"unknown field", path, "key", `{"outcome":"memorized","coverage":100}`, nil, http.StatusBadRequest, "body"},
		{"Surah out of range", progressStudent + "/surahs/115/assessments", "key", valid, nil, http.StatusBadRequest, "surah_id"},
		{"unknown outcome", path, "key", `{"outcome":"perfect"}`, progress.ErrInvalidOutcome, http.StatusUnprocessableEntity, "outcome"},
		{"not allowed", path, "key", valid, progress.ErrForbidden, http.StatusForbidden, httpconst.ErrorCodeForbidden},
		{"not a student", path, "key", valid, progress.ErrNotFound, http.StatusNotFound, httpconst.ErrorCodeNotFound},
		{"key used for another assessment", path, "key", valid, progress.ErrConflict, http.StatusConflict, httpconst.ErrorCodeConflict},
		{"store failure", path, "key", valid, errors.New("database down"), http.StatusInternalServerError, httpconst.ErrorCodeInternalServerError},
	}
	for _, tc := range cases {
		t.Run(tc.name, func(t *testing.T) {
			rec := postAssessment(progressDeps{assessor: &progressAssessorStub{err: tc.err}}, tc.path, tc.key, tc.body)
			if rec.Code != tc.status || !strings.Contains(rec.Body.String(), tc.text) {
				t.Fatalf("status %d, body %s; want %d with %q", rec.Code, rec.Body.String(), tc.status, tc.text)
			}
		})
	}
}
