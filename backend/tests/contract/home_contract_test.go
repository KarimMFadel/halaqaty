//go:build contract

package contract

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"net/http"
	"net/http/httptest"
	"os"
	"path/filepath"
	"reflect"
	"regexp"
	"slices"
	"strings"
	"testing"

	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/home"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/httpconst"
	"github.com/KarimMFadel/halaqaty/backend/internal/progress"
)

const homeExamples = "../../../docs/contracts/examples/home/*.json"

type homeReaderStub struct {
	home   home.Home
	err    error
	caller string
}

func (s *homeReaderStub) Get(_ context.Context, userID string) (home.Home, error) {
	s.caller = userID
	return s.home, s.err
}

func getHome(reader home.Reader, userID string) *httptest.ResponseRecorder {
	req := httptest.NewRequest(http.MethodGet, "/api/v1/users/me/home?user_id=another", nil)
	if userID != "" {
		req = req.WithContext(auth.WithPrincipal(req.Context(), auth.AuthPrincipal{UserID: userID}))
	}
	rec := httptest.NewRecorder()
	home.NewHandler(reader).GetMine(rec, req)
	return rec
}

func decodeJSON(t *testing.T, raw []byte) any {
	t.Helper()
	var value any
	if err := json.Unmarshal(raw, &value); err != nil {
		t.Fatalf("decode: %v, body %s", err, raw)
	}
	return value
}

// The apps draw and test these files, so the server must send exactly their
// shape for each kind of person.
func TestHome_AnswersLikeTheSharedExamples(t *testing.T) {
	files, err := filepath.Glob(homeExamples)
	if err != nil || len(files) == 0 {
		t.Fatalf("examples = %v, %v", files, err)
	}
	for _, file := range files {
		t.Run(filepath.Base(file), func(t *testing.T) {
			raw, err := os.ReadFile(file)
			if err != nil {
				t.Fatal(err)
			}
			reader := &homeReaderStub{}
			strict := json.NewDecoder(bytes.NewReader(raw))
			strict.DisallowUnknownFields()
			if err := strict.Decode(&reader.home); err != nil {
				t.Fatalf("the example has a field that the server never sends: %v", err)
			}
			rec := getHome(reader, progressStudentID)
			if rec.Code != http.StatusOK || rec.Header().Get(httpconst.HeaderCacheControl) != httpconst.CacheControlNoStore {
				t.Fatalf("status %d, cache %q", rec.Code, rec.Header().Get(httpconst.HeaderCacheControl))
			}
			if reader.caller != progressStudentID {
				t.Errorf("read the Home of %q, want the caller's", reader.caller)
			}
			if got, want := decodeJSON(t, rec.Body.Bytes()), decodeJSON(t, raw); !reflect.DeepEqual(got, want) {
				t.Errorf("answer = %s\nwant %s", rec.Body.String(), raw)
			}
		})
	}
}

func TestHome_RefusesWithoutACallerAndHidesErrors(t *testing.T) {
	reader := &homeReaderStub{err: errors.New("PRIVATE-CANARY")}
	if rec := getHome(reader, ""); rec.Code != http.StatusUnauthorized || reader.caller != "" {
		t.Errorf("without a caller: status %d, read for %q", rec.Code, reader.caller)
	}
	rec := getHome(reader, progressStudentID)
	if rec.Code != http.StatusInternalServerError || strings.Contains(rec.Body.String(), "PRIVATE-CANARY") {
		t.Errorf("failed read: status %d, body %s", rec.Code, rec.Body.String())
	}
	if rec.Header().Get(httpconst.HeaderCacheControl) != httpconst.CacheControlNoStore {
		t.Error("an error may be stored")
	}
}

// jsonFields lists a struct's fields as the contract does: all of them, and
// those that are always present.
func jsonFields(value reflect.Type) (all, required []string) {
	for i := range value.NumField() {
		field := value.Field(i)
		name, options, _ := strings.Cut(field.Tag.Get("json"), ",")
		if field.Anonymous && name == "" {
			embedded, always := jsonFields(field.Type)
			all, required = append(all, embedded...), append(required, always...)
			continue
		}
		if name == "-" {
			continue
		}
		all = append(all, name)
		if options != "omitempty" {
			required = append(required, name)
		}
	}
	slices.Sort(all)
	slices.Sort(required)
	return all, required
}

func TestHome_TypesMatchTheOpenAPISchemas(t *testing.T) {
	schemas := parseChatOpenAPISchemaBlocks(readChatOpenAPI(t, "../../../docs/contracts/openapi.yaml"))
	requiredPattern := regexp.MustCompile(`(?m)^      required: \[([^\]]*)\]`)
	propertyPattern := regexp.MustCompile(`(?m)^        ([a-z_0-9]+):`)
	for name, value := range map[string]any{
		"Home": home.Home{}, "HomeSession": home.Session{}, "HomeLearning": home.Learning{}, "HomeAssignment": home.Assignment{},
		"HomePassage": progress.Passage{}, "HomeGradeStep": progress.GradeStep{}, "HomeMilestone": progress.Milestone{},
		"HomeRevision": progress.RevisionAges{}, "HomeJourney": progress.Journey{}, "HomeCircles": home.Circles{},
		"HomeStudent": progress.HomeStudent{}, "HomeReadiness": progress.Readiness{}, "HomeWaiting": home.Waiting{},
		"HomeCircleCount": home.CircleCount{}, "HomeAssessment": home.Assessment{}, "HomeNeedsYou": home.NeedsYou{},
		"HomeLastSessions": home.LastSessions{}, "HomeSessionTotals": progress.SessionTotals{}, "HomeGoodNews": home.GoodNews{},
		"HomeCompletion": home.Completion{}, "HomeSurahToWatch": home.SurahToWatch{}, "HomeStart": home.Start{},
		"HomeNews": home.News{}, "HomePerson": home.Person{},
	} {
		block, ok := schemas[name]
		if !ok {
			t.Errorf("schema %s is missing", name)
			continue
		}
		block = strings.ReplaceAll(block, "\r\n", "\n")
		var properties, required []string
		for _, match := range propertyPattern.FindAllStringSubmatch(block, -1) {
			properties = append(properties, match[1])
		}
		if match := requiredPattern.FindStringSubmatch(block); match != nil {
			required = strings.Split(match[1], ", ")
		}
		slices.Sort(properties)
		slices.Sort(required)
		all, always := jsonFields(reflect.TypeOf(value))
		if !slices.Equal(all, properties) {
			t.Errorf("%s sends %v, and the contract has %v", name, all, properties)
		}
		if !slices.Equal(always, required) {
			t.Errorf("%s always sends %v, and the contract requires %v", name, always, required)
		}
	}
}
