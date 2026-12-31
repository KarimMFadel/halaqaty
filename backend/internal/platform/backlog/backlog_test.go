package backlog

import (
	"context"
	"errors"
	"reflect"
	"testing"
)

// work runs the set once and returns the items it was given. Items in failing
// fail; every other item is done.
func work(t *testing.T, s *Set, batch int, failing map[string]error) ([]string, error) {
	t.Helper()
	var seen []string
	err := s.Work(context.Background(), batch, func(_ context.Context, id string) (bool, error) {
		seen = append(seen, id)
		return failing[id] == nil, failing[id]
	})
	return seen, err
}

func TestSet_WorkForgetsOnlyFinishedItems(t *testing.T) {
	var s Set
	s.Add("a", "b", "b")
	var seen []string
	if err := s.Work(context.Background(), 10, func(_ context.Context, id string) (bool, error) {
		seen = append(seen, id)
		return id == "a", nil
	}); err != nil {
		t.Fatal(err)
	}
	if want := []string{"a", "b"}; !reflect.DeepEqual(seen, want) {
		t.Fatalf("first run = %v, want %v", seen, want)
	}
	if again, _ := work(t, &s, 10, nil); !reflect.DeepEqual(again, []string{"b"}) {
		t.Fatalf("second run = %v, want the unfinished item", again)
	}
	if left, _ := work(t, &s, 10, nil); len(left) != 0 {
		t.Fatalf("third run = %v, want nothing", left)
	}
}

func TestSet_WorkStopsAfterABatchWithAFailureAndRotates(t *testing.T) {
	down := errors.New("down")
	var s Set
	s.Add("a", "b", "c", "d", "e")
	failing := map[string]error{"a": down}
	for i, want := range [][]string{{"a", "b"}, {"c", "d", "e", "a"}, {"a"}} {
		seen, err := work(t, &s, 2, failing)
		if !reflect.DeepEqual(seen, want) || !errors.Is(err, down) {
			t.Fatalf("run %d = %v, %v; want %v and the failure", i+1, seen, err, want)
		}
	}
	if seen, err := work(t, &s, 2, nil); err != nil || !reflect.DeepEqual(seen, []string{"a"}) {
		t.Fatalf("after recovery = %v, %v; want the failed item once more", seen, err)
	}
}

func TestSet_WorkStopsWhenCanceled(t *testing.T) {
	var s Set
	s.Add("a", "b")
	ctx, cancel := context.WithCancel(context.Background())
	calls := 0
	err := s.Work(ctx, 10, func(context.Context, string) (bool, error) {
		calls++
		cancel()
		return true, nil
	})
	if !errors.Is(err, context.Canceled) || calls != 1 {
		t.Fatalf("Work = %v after %d items, want canceled after 1", err, calls)
	}
}
