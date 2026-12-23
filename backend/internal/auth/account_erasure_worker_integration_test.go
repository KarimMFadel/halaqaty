//go:build integration

package auth_test

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"slices"
	"strings"
	"sync"
	"testing"
	"time"

	firebase "firebase.google.com/go/v4"
	firebaseauth "firebase.google.com/go/v4/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/auth"
	"github.com/KarimMFadel/halaqaty/backend/internal/chat"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/logging"
	"github.com/KarimMFadel/halaqaty/backend/internal/platform/metrics"
	"github.com/jackc/pgx/v5"
)

// fakeFirebase answers account removals over HTTP, because only the real client
// can build the "not found" error that the worker looks for.
type fakeFirebase struct {
	mu         sync.Mutex
	identities map[string]bool
	stuck      map[string]bool
	calls      int
}

func (f *fakeFirebase) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls++
	var request struct {
		LocalID string `json:"localId"`
	}
	_ = json.NewDecoder(r.Body).Decode(&request)
	w.Header().Set("Content-Type", "application/json")
	switch {
	case f.stuck[request.LocalID] || f.stuck["*"]:
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"error":{"message":"INTERNAL_ERROR ` + request.LocalID + `"}}`))
	case !f.identities[request.LocalID]:
		w.WriteHeader(http.StatusBadRequest)
		_, _ = w.Write([]byte(`{"error":{"message":"USER_NOT_FOUND"}}`))
	default:
		delete(f.identities, request.LocalID)
		_, _ = w.Write([]byte(`{}`))
	}
}

// knownAccount is a Firebase project that holds the known account.
type knownAccount struct{}

func (knownAccount) GetUser(_ context.Context, uid string) (*firebaseauth.UserRecord, error) {
	return &firebaseauth.UserRecord{UserInfo: &firebaseauth.UserInfo{UID: uid}}, nil
}

// missingAccount is a wrong Firebase project: the known account is not there.
type missingAccount struct{}

func (missingAccount) GetUser(context.Context, string) (*firebaseauth.UserRecord, error) {
	return nil, errors.New("no user record found")
}

// fakeFiles stores nothing but the names of the files that are left.
type fakeFiles struct {
	chat.ObjectStore
	stored map[string]bool
	stuck  map[string]bool
}

func (f *fakeFiles) DeleteAllVersions(_ context.Context, key string) error {
	if f.stuck[key] || f.stuck["*"] {
		return errors.New("storage unavailable for " + key)
	}
	delete(f.stored, key)
	return nil
}

type auditLog struct{ events []logging.AuditEvent }

func (a *auditLog) Log(_ context.Context, event logging.AuditEvent) {
	a.events = append(a.events, event)
}

// workerFixture runs the three steps against a real database, with fakes for
// Firebase and storage. Each worker call starts a new process: it has no memory
// of the last run.
type workerFixture struct {
	*closureFixture
	firebase *fakeFirebase
	files    *fakeFiles
	audit    *auditLog
	metrics  *metrics.ErasureMetrics
	logs     *bytes.Buffer
	lists    *keptLists
}

// keptLists stands in for the off-server copy of the erased list (T148).
type keptLists struct{ names []string }

func (k *keptLists) PutErasedList(_ context.Context, name string, _ []byte) error {
	k.names = append(k.names, name)
	return nil
}

func newWorkerFixture(t *testing.T) *workerFixture {
	t.Helper()
	closure, _ := newErasureFixture(t)
	f := &workerFixture{closureFixture: closure, audit: &auditLog{}, metrics: &metrics.ErasureMetrics{}, logs: &bytes.Buffer{}, lists: &keptLists{},
		firebase: &fakeFirebase{identities: map[string]bool{closure.uid(t): true}, stuck: map[string]bool{}},
		files:    &fakeFiles{stored: map[string]bool{"chat/" + closure.student: true}, stuck: map[string]bool{}}}
	server := httptest.NewServer(f.firebase)
	t.Cleanup(server.Close)
	t.Setenv("FIREBASE_AUTH_EMULATOR_HOST", strings.TrimPrefix(server.URL, "http://"))
	return f
}

func (f *workerFixture) worker(t *testing.T) *auth.AccountDeletionService {
	t.Helper()
	app, err := firebase.NewApp(context.Background(), &firebase.Config{ProjectID: "account-erasure-test"})
	if err != nil {
		t.Fatal(err)
	}
	admin, err := app.Auth(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	service := auth.NewAccountDeletionService(f.repo, admin)
	service.SetErasedUploads(chat.NewUploadPurger(chat.NewRepository(f.Pool), chat.NewMediaStore(f.files, time.Second)))
	service.SetAuditLogger(f.audit)
	service.SetLogger(slog.New(slog.NewTextHandler(f.logs, nil)))
	service.SetErasureMetrics(f.metrics)
	service.SetFirebaseProjectCheck(knownAccount{}, "known-account")
	service.SetErasedListExport(f.repo, f.lists)
	return service
}

func (f *workerFixture) run(t *testing.T) int {
	t.Helper()
	failures, err := f.worker(t).ReconcilePending(context.Background(), 50)
	if err != nil {
		t.Fatalf("ReconcilePending: %v", err)
	}
	return failures
}

// oldSignIn asks to restore the account with its old identity, after the closure.
func (f *workerFixture) oldSignIn(uid string, closed time.Time) auth.SignIn {
	return auth.SignIn{FirebaseUID: uid, AuthTime: closed.Add(time.Second), CancelDeletion: true,
		Session: auth.Session{ID: f.student, LastActivityAt: time.Now(), ExpiresAt: time.Now().Add(time.Hour)}}
}

// runLater runs the worker as the next hourly run would, after the wait for
// registrations has passed.
func (f *workerFixture) runLater(t *testing.T) int {
	t.Helper()
	f.identityRemovedLongAgo()
	return f.run(t)
}

// identityRemovedAt is when the worker last saw Firebase remove the identity.
func (f *workerFixture) identityRemovedAt(t *testing.T) time.Time {
	t.Helper()
	var at time.Time
	if err := f.Pool.QueryRow(context.Background(), `SELECT updated_at FROM users WHERE id = $1::uuid AND firebase_uid IS NOT NULL`, f.student).Scan(&at); err != nil {
		t.Fatalf("read the removal time: %v", err)
	}
	return at
}

// identityRemovedLongAgo moves every removal past the wait for registrations
// that checked their token before it.
func (f *workerFixture) identityRemovedLongAgo() {
	f.Exec(`UPDATE users SET updated_at = NOW() - INTERVAL '11 minutes' WHERE erased_at IS NOT NULL AND firebase_uid IS NOT NULL`)
}

// finished reports whether nothing of the person is left anywhere.
func (f *workerFixture) finished(t *testing.T) bool {
	t.Helper()
	return len(f.mentions(t, personalMark)) == 0 && !f.files.stored["chat/"+f.student] && len(f.firebase.identities) == 0 &&
		f.holds(t, `erased_at IS NOT NULL AND firebase_uid IS NULL`, f.student) &&
		f.metrics.Summary().OverdueAccounts == 0
}

// CQ19, CQ25, SC-009. Firebase confirms the removal on the second run.
func TestErasureWorker_FinishesInTwoRunsWithoutNamingThePerson(t *testing.T) {
	f := newWorkerFixture(t)
	uid := f.uid(t)
	deletionDue(f.closureFixture, t)
	for run := range 3 {
		if failures := f.runLater(t); failures != 0 {
			t.Fatalf("run %d: %d failures\n%s", run+1, failures, f.logs)
		}
	}
	if !f.finished(t) {
		t.Fatalf("left: %v, files %v, identities %v, metrics %+v", f.mentions(t, personalMark), f.files.stored, f.firebase.identities, f.metrics.Summary())
	}
	if f.firebase.calls != 2 {
		t.Errorf("Firebase calls = %d, want the removal and one confirmation", f.firebase.calls)
	}
	want := logging.AuditEvent{Action: "account.erase", TargetUser: f.student}
	if len(f.audit.events) != 1 || f.audit.events[0].Action != want.Action || f.audit.events[0].TargetUser != want.TargetUser ||
		f.audit.events[0].ActorUserID != "" || f.audit.events[0].Metadata != nil {
		t.Errorf("audit = %+v, want only %+v", f.audit.events, want)
	}
	if strings.Contains(f.logs.String(), uid) || strings.Contains(f.logs.String(), personalMark) {
		t.Errorf("the log names the person: %s", f.logs)
	}
}

// SP-005: in a project without the known account nothing is erased, so a wrong
// project cannot clear the UIDs of identities that stay.
func TestErasureWorker_StopsWhenTheFirebaseProjectIsNotConfirmed(t *testing.T) {
	f := newWorkerFixture(t)
	deletionDue(f.closureFixture, t)
	worker := f.worker(t)
	worker.SetFirebaseProjectCheck(missingAccount{}, "known-account")
	if _, err := worker.ReconcilePending(context.Background(), 50); !errors.Is(err, auth.ErrFirebaseProjectUnconfirmed) {
		t.Fatalf("ReconcilePending = %v, want ErrFirebaseProjectUnconfirmed", err)
	}
	if f.firebase.calls != 0 || len(f.mentions(t, personalMark)) == 0 || !f.files.stored["chat/"+f.student] ||
		f.holds(t, `erased_at IS NOT NULL`, f.student) {
		t.Fatalf("erasure ran: Firebase calls %d, left %v, files %v", f.firebase.calls, f.mentions(t, personalMark), f.files.stored)
	}
	if got := f.metrics.Summary(); got.ProjectCheckFailures != 1 || got.OverdueAccounts != 1 {
		t.Fatalf("metrics = %+v, want one refused run and the account still overdue", got)
	}
}

// CQ20: every step is retried, the others go on, and the account stays closed.
func TestErasureWorker_RetriesAfterAnOutage(t *testing.T) {
	ok := func(f *workerFixture) { f.repo.SetChatErasure(chat.EraseMessagesAndUploads) }
	for _, tc := range []struct {
		name      string
		fail, fix func(*workerFixture)
		stage     string
		state     string
		failures  func(metrics.ErasureMetricsSummary) int64
	}{
		{"Firebase is down",
			func(f *workerFixture) { f.firebase.stuck["*"] = true }, func(f *workerFixture) { delete(f.firebase.stuck, "*") },
			"firebase_identity_removal", `erased_at IS NOT NULL AND firebase_uid IS NOT NULL AND NOT EXISTS (SELECT 1 FROM chat_uploads WHERE uploader_id = users.id AND purged_at IS NULL)`,
			func(s metrics.ErasureMetricsSummary) int64 { return s.IdentityFailures }},
		{"storage is down",
			func(f *workerFixture) { f.files.stuck["*"] = true }, func(f *workerFixture) { delete(f.files.stuck, "*") },
			"file_purge", `erased_at IS NOT NULL AND EXISTS (SELECT 1 FROM chat_uploads WHERE uploader_id = users.id AND purged_at IS NULL)`,
			func(s metrics.ErasureMetricsSummary) int64 { return s.FileFailures }},
		{"the database step fails",
			func(f *workerFixture) {
				f.repo.SetChatErasure(func(context.Context, pgx.Tx, string) error { return errors.New("failed for " + personalMark) })
			}, ok,
			"database_erasure", `erased_at IS NULL AND email IS NOT NULL`,
			func(s metrics.ErasureMetricsSummary) int64 { return s.DatabaseFailures }},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newWorkerFixture(t)
			uid := f.uid(t)
			closed := deletionDue(f.closureFixture, t)
			f.Exec(`UPDATE users SET erase_after = NOW() - INTERVAL '2 days' WHERE id = $1::uuid`, f.student)
			tc.fail(f)

			for range 2 {
				if failures := f.run(t); failures != 1 {
					t.Fatalf("failures = %d, want 1", failures)
				}
			}

			summary := f.metrics.Summary()
			if tc.failures(summary) != 2 || summary.DatabaseFailures+summary.FileFailures+summary.IdentityFailures != 2 {
				t.Errorf("failures by step = %+v, want 2 in one step", summary)
			}
			if summary.OverdueAccounts != 1 || summary.OldestOverdueSeconds < 48*3600 || summary.OldestOverdueSeconds > 49*3600 {
				t.Errorf("overdue = %+v, want one account, two days late", summary)
			}
			if !strings.Contains(f.logs.String(), "stage="+tc.stage) || strings.Contains(f.logs.String(), personalMark) || strings.Contains(f.logs.String(), uid) {
				t.Errorf("log must name only the step: %s", f.logs)
			}
			if !f.holds(t, tc.state, f.student) {
				t.Errorf("state during the outage does not match %q", tc.state)
			}
			if _, _, err := f.repo.StartSession(context.Background(), f.oldSignIn(uid, closed)); !errors.Is(err, auth.ErrAccountDeleted) {
				t.Errorf("sign-in during the outage = %v, want %v", err, auth.ErrAccountDeleted)
			}

			tc.fix(f)
			for range 2 {
				f.runLater(t)
			}
			if !f.finished(t) {
				t.Errorf("after the outage: %v, %+v", f.mentions(t, personalMark), f.metrics.Summary())
			}
		})
	}
}

// CQ20: the process stops after a step took effect but before the next one, or
// before it could record the effect.
func TestErasureWorker_ContinuesAfterACrash(t *testing.T) {
	for _, tc := range []struct {
		name string
		done func(*workerFixture, *testing.T)
	}{
		{"after the database step", func(f *workerFixture, t *testing.T) { f.erase(t) }},
		{"after a file was deleted, before it was recorded", func(f *workerFixture, t *testing.T) {
			f.erase(t)
			clear(f.files.stored)
		}},
		{"after the identity was removed, before the UID was cleared", func(f *workerFixture, t *testing.T) {
			f.erase(t)
			clear(f.firebase.identities)
		}},
	} {
		t.Run(tc.name, func(t *testing.T) {
			f := newWorkerFixture(t)
			deletionDue(f.closureFixture, t)
			tc.done(f, t)
			for range 2 {
				if failures := f.runLater(t); failures != 0 {
					t.Fatalf("failures = %d\n%s", failures, f.logs)
				}
			}
			if !f.finished(t) {
				t.Errorf("left: %v, %+v", f.mentions(t, personalMark), f.metrics.Summary())
			}
		})
	}
}

// CQ21, FR-047, FR-050. One stuck person per step, among ten, with pages of two.
func TestErasureWorker_OneStuckAccountNeverDelaysOthers(t *testing.T) {
	f := newWorkerFixture(t)
	people := make([]string, 10)
	for i := range people {
		people[i] = f.User(personalMark)
		f.Exec(`INSERT INTO chat_uploads (id, uploader_id, authorization_circle_id, object_key, mime_type, original_file_name, size_bytes, state)
			VALUES ($1::uuid, $1::uuid, $2::uuid, 'chat/' || $1, 'image/png', 'photo.png', 10, 'attached')`, people[i], f.circle)
		f.Exec(`UPDATE users SET firebase_uid = 'uid-' || id, deleted_at = NOW() - INTERVAL '31 days', erase_after = NOW() - INTERVAL '1 day' WHERE id = $1::uuid`, people[i])
		f.firebase.identities["uid-"+people[i]] = true
		f.files.stored["chat/"+people[i]] = true
	}
	slices.Sort(people)
	stuckDatabase, stuckFile, stuckIdentity := people[0], people[1], people[2]
	f.repo.SetChatErasure(func(ctx context.Context, tx pgx.Tx, userID string) error {
		if userID == stuckDatabase {
			return errors.New("always fails")
		}
		return chat.EraseMessagesAndUploads(ctx, tx, userID)
	})
	f.files.stuck["chat/"+stuckFile] = true
	f.firebase.stuck["uid-"+stuckIdentity] = true

	worker := f.worker(t)
	for range 20 {
		f.identityRemovedLongAgo()
		if _, err := worker.ReconcilePending(context.Background(), 2); err != nil {
			t.Fatal(err)
		}
	}

	unfinished := f.count(t, `users WHERE deleted_at IS NOT NULL AND (erased_at IS NULL OR firebase_uid IS NOT NULL
		OR EXISTS (SELECT 1 FROM chat_uploads WHERE uploader_id = users.id AND purged_at IS NULL))`)
	if unfinished != 3 || !f.holds(t, `erased_at IS NULL`, stuckDatabase) || !f.files.stored["chat/"+stuckFile] || !f.firebase.identities["uid-"+stuckIdentity] {
		t.Errorf("%d accounts are unfinished, want only the three stuck ones", unfinished)
	}
	if got := f.metrics.Summary(); got.OverdueAccounts != 3 || got.DatabaseFailures == 0 || got.FileFailures == 0 || got.IdentityFailures == 0 {
		t.Errorf("metrics = %+v, want the three stuck accounts and a failure in each step", got)
	}
}

// CQ22, CQ31, FR-051: the old identity opens nothing, before and after its
// removal, and the same email starts an empty account.
func TestErasureWorker_OldIdentityCannotReturn(t *testing.T) {
	ctx := context.Background()
	f := newWorkerFixture(t)
	uid, email := f.uid(t), personalMark+"@example.com"
	closed := deletionDue(f.closureFixture, t)
	oldSignIn := f.oldSignIn(uid, closed)

	f.run(t)
	if len(f.firebase.identities) != 0 {
		t.Fatal("the identity was not removed")
	}
	removed := f.identityRemovedAt(t)
	// A second server, or a restart, runs again at once.
	f.run(t)
	f.run(t)
	if got := f.identityRemovedAt(t); !got.Equal(removed) {
		t.Errorf("Firebase's answer that the identity is gone moved the removal time from %v to %v", removed, got)
	}
	// The token was checked just before the removal.
	if _, _, err := f.repo.UpsertUserByFirebaseUID(ctx, uid, email); !errors.Is(err, auth.ErrAccountDeleted) {
		t.Errorf("registration with the old identity = %v, want %v", err, auth.ErrAccountDeleted)
	}
	if _, _, err := f.repo.StartSession(ctx, oldSignIn); !errors.Is(err, auth.ErrAccountDeleted) {
		t.Errorf("sign-in with the old identity = %v, want %v", err, auth.ErrAccountDeleted)
	}
	f.identityRemovedLongAgo()
	f.run(t)
	if _, _, err := f.repo.StartSession(ctx, oldSignIn); !errors.Is(err, auth.ErrAccountDeleted) {
		t.Errorf("sign-in after the UID was cleared = %v, want %v", err, auth.ErrAccountDeleted)
	}

	user, inserted, err := f.repo.UpsertUserByFirebaseUID(ctx, "a-new-identity", email)
	if err != nil || !inserted || user.ID == f.student {
		t.Fatalf("new registration = %+v, %t, %v; want a new account", user, inserted, err)
	}
	if got := f.count(t, `(SELECT user_id FROM circle_members UNION ALL SELECT sender_id FROM messages UNION ALL SELECT student_id FROM memorization_progress
		UNION ALL SELECT user_id FROM profiles) linked WHERE user_id = $1::uuid`, user.ID); got != 0 {
		t.Errorf("the new account has %d old records", got)
	}
}

// FR-050: a run that never finishes must not look healthy. The worker measures
// before its steps, so the alert sees a stuck worker as an old measurement.
func TestErasureWorker_MeasuresBeforeAndAfterItsSteps(t *testing.T) {
	f := newWorkerFixture(t)
	deletionDue(f.closureFixture, t)
	before := time.Now().Unix()
	var measuredFirst metrics.ErasureMetricsSummary
	f.repo.SetChatErasure(func(ctx context.Context, tx pgx.Tx, userID string) error {
		measuredFirst = f.metrics.Summary()
		return chat.EraseMessagesAndUploads(ctx, tx, userID)
	})

	f.run(t)

	if measuredFirst.OverdueAccounts != 1 || measuredFirst.LastMeasuredUnix < before {
		t.Errorf("during the first step = %+v, want one overdue account measured since %d", measuredFirst, before)
	}
	// The Firebase UID waits for the next run, so the account is still overdue.
	if got := f.metrics.Summary(); got.OverdueAccounts != 1 || got.LastMeasuredUnix < measuredFirst.LastMeasuredUnix {
		t.Errorf("after the run = %+v, want a new measurement", got)
	}
}

// CQ5, FR-048: a deactivated person can return after any time.
func TestErasureWorker_LeavesADeactivatedAccountForAYear(t *testing.T) {
	f := newWorkerFixture(t)
	deactivate(f.closureFixture, t)
	f.Exec(`UPDATE users SET deleted_at = NOW() - INTERVAL '1 year' WHERE id = $1::uuid`, f.student)
	before := f.mentions(t, personalMark)

	f.run(t)

	if after := f.mentions(t, personalMark); !slices.Equal(after, before) {
		t.Errorf("data left = %v, want %v", after, before)
	}
	if got := f.metrics.Summary(); f.firebase.calls != 0 || !f.files.stored["chat/"+f.student] || got != (metrics.ErasureMetricsSummary{LastMeasuredUnix: got.LastMeasuredUnix}) {
		t.Errorf("Firebase calls %d, files %v, metrics %+v; want no work", f.firebase.calls, f.files.stored, f.metrics.Summary())
	}
	if _, _, restored, err := f.signIn(t, time.Now(), false); err != nil || !restored {
		t.Errorf("return = %t, %v; want a restored account", restored, err)
	}
}
