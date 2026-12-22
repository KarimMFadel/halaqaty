//go:build integration

package queue

import (
	"context"
	"errors"
	"sync"
	"testing"
	"time"
)

// F-020 T017, T022, T023: finishing a round under races, repeats, late
// joiners and both finalization policies; the next prepared round; and which
// skipped turns are reported as closed by a finish.

func finishCount(t *testing.T, f *ooFixture, eventType string) int {
	t.Helper()
	var n int
	if err := f.repo.pool.QueryRow(context.Background(),
		`SELECT count(*) FROM queue_event_outbox WHERE session_id = $1::uuid AND event_type = $2`, f.session, eventType).Scan(&n); err != nil {
		t.Fatalf("count %s events: %v", eventType, err)
	}
	return n
}

func roundCount(t *testing.T, f *ooFixture, lifecycle RoundLifecycle) int {
	t.Helper()
	var n int
	if err := f.repo.pool.QueryRow(context.Background(),
		`SELECT count(*) FROM recitation_queue WHERE session_id = $1::uuid AND lifecycle = $2`, f.session, lifecycle).Scan(&n); err != nil {
		t.Fatalf("count %s rounds: %v", lifecycle, err)
	}
	return n
}

func (f *ooFixture) prepareNext(t *testing.T) Round {
	t.Helper()
	next, err := NewRoundService(f.repo).Prepare(context.Background(), PrepareRoundInput{SessionID: f.session, Type: RoundTypeTest,
		SurahID: 2, FromAyah: 1, ToAyah: 3, CreatedBy: f.teacher})
	if err != nil {
		t.Fatalf("prepare next round: %v", err)
	}
	if next.Lifecycle != RoundLifecyclePrepared {
		t.Fatalf("next round lifecycle = %s, want prepared while another runs", next.Lifecycle)
	}
	return next
}

func isQueueError(err error, codes ...QueueErrorCode) bool {
	var qerr *QueueError
	if !errors.As(err, &qerr) {
		return false
	}
	for _, code := range codes {
		if qerr.Code == code {
			return true
		}
	}
	return false
}

func TestFinishByTwoManagersAtOnceFinishesOnce(t *testing.T) {
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 3)
	next := f.prepareNext(t)
	rounds := NewRoundService(f.repo)
	errs := make([]error, 2)
	var wg sync.WaitGroup
	for i, actor := range []string{f.teacher, f.supervisor} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			_, errs[i] = rounds.Finish(context.Background(), f.session, f.round.ID, actor, f.round.Version)
		}()
	}
	wg.Wait()
	successes := 0
	for _, err := range errs {
		switch {
		case err == nil:
			successes++
		case !isQueueError(err, QueueErrorCodeStaleVersion, QueueErrorCodeRoundFinalized):
			t.Fatalf("losing finish error = %v, want a conflict", err)
		}
	}
	if successes != 1 {
		t.Fatalf("finish successes = %d, want 1: %v", successes, errs)
	}
	if got := finishCount(t, f, queueEventRoundFinalized); got != 1 {
		t.Fatalf("round_finalized events = %d, want 1", got)
	}
	current, err := f.repo.CurrentRound(context.Background(), f.session)
	if err != nil || current.ID != next.ID || current.Lifecycle != RoundLifecycleActive {
		t.Fatalf("current round = %+v (%v), want the started next round %s", current, err, next.ID)
	}
}

// SC-003: no number of repeated or concurrent finishes creates a round.
func TestHundredFinishesCreateNoRound(t *testing.T) {
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
	rounds := NewRoundService(f.repo)
	before := qCountRounds(t, f.repo, f.session)
	var wg sync.WaitGroup
	var mu sync.Mutex
	successes := 0
	for i := 0; i < 100; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			actor := f.teacher
			if i%2 == 1 {
				actor = f.supervisor
			}
			_, err := rounds.Finish(context.Background(), f.session, f.round.ID, actor, f.round.Version)
			mu.Lock()
			defer mu.Unlock()
			switch {
			case err == nil:
				successes++
			case !isQueueError(err, QueueErrorCodeStaleVersion, QueueErrorCodeRoundFinalized):
				t.Errorf("finish %d error = %v, want a conflict", i, err)
			}
		}()
	}
	wg.Wait()
	if successes != 1 {
		t.Fatalf("finish successes = %d, want 1", successes)
	}
	if after := qCountRounds(t, f.repo, f.session); after != before {
		t.Fatalf("rounds after 100 finishes = %d, want %d", after, before)
	}
	if active := roundCount(t, f, RoundLifecycleActive); active != 0 {
		t.Fatalf("active rounds = %d, want 0 with nothing prepared", active)
	}
}

func TestFinishAfterALateJoinerIsStale(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 1)
	var circle string
	if err := f.repo.pool.QueryRow(ctx, `SELECT circle_id::text FROM sessions WHERE id = $1::uuid`, f.session).Scan(&circle); err != nil {
		t.Fatal(err)
	}
	late := qSeedUser(t, f.repo, "finish-late-joiner")
	qSeedMember(t, f.repo, circle, late, "student", time.Now().UTC())
	if err := NewRoundService(f.repo).AppendLateJoiner(ctx, f.session, late); err != nil {
		t.Fatalf("append late joiner: %v", err)
	}
	_, err := NewRoundService(f.repo).Finish(ctx, f.session, f.round.ID, f.teacher, f.round.Version)
	if !isQueueError(err, QueueErrorCodeStaleVersion) {
		t.Fatalf("finish with the version from before the late joiner = %v, want stale_version", err)
	}
	if got, _ := f.repo.Round(ctx, f.round.ID); got.Lifecycle != RoundLifecycleActive {
		t.Fatalf("a stale finish changed the round to %s", got.Lifecycle)
	}
}

func TestFinishKeepsGradesUnderBothPolicies(t *testing.T) {
	for _, policy := range []FinalizationPolicy{FinalizationPolicyMarkUnfinishedSkipped, FinalizationPolicyPreserveLastState} {
		t.Run(string(policy), func(t *testing.T) {
			ctx := context.Background()
			f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 3)
			if _, err := f.repo.pool.Exec(ctx, `UPDATE sessions SET queue_finalization_policy = $2 WHERE id = $1::uuid`, f.session, policy); err != nil {
				t.Fatal(err)
			}
			graded, _ := qCompleteEntry(t, f.repo, f.round, f.teacher, GradeGood, "kept")
			state, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{UserID: f.teacher, IsManager: true})
			if err != nil {
				t.Fatal(err)
			}
			var handSkipped QueueEntry
			for _, entry := range state.Entries {
				if entry.Status == EntryStatusWaiting {
					handSkipped = entry
					break
				}
			}
			if _, err := NewTurnService(f.repo).Skip(ctx, handSkipped.ID, handSkipped.Version, f.teacher); err != nil {
				t.Fatalf("skip by hand: %v", err)
			}
			current, err := f.repo.Round(ctx, f.round.ID)
			if err != nil {
				t.Fatal(err)
			}
			finished, err := NewRoundService(f.repo).Finish(ctx, f.session, f.round.ID, f.teacher, current.Version)
			if err != nil {
				t.Fatalf("finish: %v", err)
			}
			if finished.ID != f.round.ID || finished.Lifecycle != RoundLifecycleFinalized {
				t.Fatalf("finish returned %+v, want the finalized round", finished)
			}
			after, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{UserID: f.teacher, IsManager: true})
			if err != nil {
				t.Fatal(err)
			}
			closedByFinish := 0
			for _, entry := range after.Entries {
				switch entry.ID {
				case graded.ID:
					if entry.Status != EntryStatusCompleted || entry.Grade == nil || *entry.Grade != GradeGood || entry.SkippedByFinish {
						t.Fatalf("graded turn after finish = %+v, want completed and graded", entry)
					}
				case handSkipped.ID:
					if entry.Status != EntryStatusSkipped || entry.SkippedByFinish {
						t.Fatalf("hand-skipped turn after finish = %+v, want skipped but not by the finish", entry)
					}
				default:
					if entry.SkippedByFinish {
						closedByFinish++
					}
					if policy == FinalizationPolicyPreserveLastState && entry.Status != EntryStatusWaiting {
						t.Fatalf("open turn under preserve_last_state = %s, want waiting", entry.Status)
					}
				}
			}
			want := 0
			if policy == FinalizationPolicyMarkUnfinishedSkipped {
				want = 1
			}
			if closedByFinish != want {
				t.Fatalf("turns closed by the finish = %d, want %d", closedByFinish, want)
			}
		})
	}
}

func TestSessionEndIsNotReportedAsAFinish(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
	if err := NewRoundService(f.repo).FinalizeActiveRound(ctx, f.session, ""); err != nil {
		t.Fatalf("finalize on session end: %v", err)
	}
	state, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{UserID: f.teacher, IsManager: true})
	if err != nil {
		t.Fatal(err)
	}
	for _, entry := range state.Entries {
		if entry.Status != EntryStatusSkipped || entry.SkippedByFinish {
			t.Fatalf("turn closed by the session end = %+v, want skipped and not by a finish", entry)
		}
	}
}

func TestNextPreparedRoundIsForManagersOnly(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
	if got := finishCount(t, f, queueEventRoundPrepared); got != 0 {
		t.Fatalf("round_prepared events before = %d, want 0", got)
	}
	next := f.prepareNext(t)
	if got := finishCount(t, f, queueEventRoundPrepared); got != 1 {
		t.Fatalf("round_prepared events = %d, want 1", got)
	}
	manager, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{UserID: f.teacher, IsManager: true})
	if err != nil {
		t.Fatal(err)
	}
	if manager.NextPrepared == nil || manager.NextPrepared.Round.ID != next.ID {
		t.Fatalf("manager next prepared = %+v, want round %s", manager.NextPrepared, next.ID)
	}
	student := qFirstStudent(t, f)
	view, err := f.repo.LoadQueueState(ctx, f.round.ID, Viewer{UserID: student})
	if err != nil {
		t.Fatal(err)
	}
	if view.NextPrepared != nil {
		t.Fatalf("student sees the next prepared round %+v", view.NextPrepared)
	}
	if err := NewRoundService(f.repo).ActivateIfNeeded(ctx, f.session); err != nil {
		t.Fatal(err)
	}
	if got := finishCount(t, f, queueEventRoundPrepared); got != 1 {
		t.Fatalf("round_prepared events after a no-op activation = %d, want 1", got)
	}
}

// T018: a skip request and the start of that recitation end in one valid
// state, whichever commits first.
func TestOptOutRequestCrossingAStartEndsInOneValidState(t *testing.T) {
	for range 3 {
		ctx := context.Background()
		f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
		advanced, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version)
		if err != nil {
			t.Fatal(err)
		}
		entry := f.entryFor(t, qFirstStudent(t, f))
		if entry.ID != *advanced.SelectedEntryID {
			t.Fatalf("selected entry %s, want the first student's %s", *advanced.SelectedEntryID, entry.ID)
		}
		var requestErr, startErr error
		var wg sync.WaitGroup
		wg.Add(2)
		go func() {
			defer wg.Done()
			_, requestErr = NewOptOutService(f.repo).Request(ctx, f.session, entry.StudentID)
		}()
		go func() {
			defer wg.Done()
			_, startErr = NewTurnService(f.repo).Start(ctx, entry.ID, entry.Version, f.teacher)
		}()
		wg.Wait()
		if startErr != nil {
			t.Fatalf("start = %v, want it to win or follow the request", startErr)
		}
		if requestErr != nil && !isQueueError(requestErr, QueueErrorCodeEntryReciting) {
			t.Fatalf("request after the start = %v, want entry_reciting", requestErr)
		}
		var pending, declined int
		if err := f.repo.pool.QueryRow(ctx, `SELECT count(*) FILTER (WHERE status = 'pending'), count(*) FILTER (WHERE status = 'declined')
			FROM queue_opt_out_requests WHERE queue_entry_id = $1::uuid`, entry.ID).Scan(&pending, &declined); err != nil {
			t.Fatal(err)
		}
		if pending != 0 {
			t.Fatalf("a pending request survived the start of its recitation")
		}
		if (requestErr == nil) != (declined == 1) {
			t.Fatalf("request err %v with %d declined, want a declined request exactly when the request came first", requestErr, declined)
		}
	}
}

func TestStartDeclinesAPendingRequestForTheTeacher(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
	if _, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version); err != nil {
		t.Fatal(err)
	}
	student := qFirstStudent(t, f)
	requested, err := NewOptOutService(f.repo).Request(ctx, f.session, student)
	if err != nil {
		t.Fatalf("request: %v", err)
	}
	if _, err := NewTurnService(f.repo).Start(ctx, requested.Entry.ID, requested.Entry.Version, f.supervisor); err != nil {
		t.Fatalf("start: %v", err)
	}
	var status, decidedBy string
	if err := f.repo.pool.QueryRow(ctx, `SELECT status, decided_by::text FROM queue_opt_out_requests WHERE id = $1::uuid`, requested.Request.ID).Scan(&status, &decidedBy); err != nil {
		t.Fatal(err)
	}
	if status != string(OptOutRequestStatusDeclined) || decidedBy != f.supervisor {
		t.Fatalf("request after the start = %s by %s, want declined by the supervisor who started it", status, decidedBy)
	}
	if got := finishCount(t, f, queueEventOptOutDeclined); got != 1 {
		t.Fatalf("opt_out_declined events = %d, want 1", got)
	}
}

func TestAutoApprovalIsRefusedOnceTheRecitationStarts(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyAutoApprove, 2)
	advanced, err := NewTurnService(f.repo).Advance(ctx, f.round.ID, f.round.Version)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := NewTurnService(f.repo).Start(ctx, *advanced.SelectedEntryID, 1, f.teacher); err != nil {
		t.Fatal(err)
	}
	_, err = NewOptOutService(f.repo).Request(ctx, f.session, qFirstStudent(t, f))
	f.mustErrCode(t, err, QueueErrorCodeEntryReciting)
	if entry := f.entryFor(t, qFirstStudent(t, f)); entry.Status != EntryStatusReciting {
		t.Fatalf("entry after a refused auto approval = %s, want reciting", entry.Status)
	}
}

func TestADeclinedStudentMayAskAgainWhileWaiting(t *testing.T) {
	ctx := context.Background()
	f := newOptOutFixture(t, OptOutPolicyApprovalRequired, 2)
	student := qFirstStudent(t, f)
	service := NewOptOutService(f.repo)
	first, err := service.Request(ctx, f.session, student)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := service.Decide(ctx, first.Request.ID, f.teacher, OptOutRequestStatusDeclined, first.Entry.Version); err != nil {
		t.Fatal(err)
	}
	second, err := service.Request(ctx, f.session, student)
	if err != nil {
		t.Fatalf("asking again: %v", err)
	}
	if second.Request.ID == first.Request.ID || second.Request.Status != OptOutRequestStatusPending {
		t.Fatalf("second request = %+v, want a new pending request", second.Request)
	}
	replay, err := f.repo.OwnOptOutResult(ctx, first.Request.ID, student)
	if err != nil || replay.Request.Status != OptOutRequestStatusDeclined {
		t.Fatalf("the first request read again = %+v (%v), want it declined", replay.Request, err)
	}
	if _, err := f.repo.OwnOptOutResult(ctx, first.Request.ID, f.teacher); err == nil {
		t.Fatal("another person read the student's request")
	}
}
