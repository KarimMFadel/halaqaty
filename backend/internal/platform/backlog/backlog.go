// Package backlog keeps the unfinished items of a repeating job in memory.
package backlog

import (
	"context"
	"errors"
	"slices"
	"sync"
)

// Set holds the IDs a job has still to finish. It is lost on restart, so the
// job must find unfinished items again when it starts. The zero value is empty
// and ready to use. Add may run at any time; Work must not overlap itself.
type Set struct {
	mu     sync.Mutex
	items  map[string]struct{}
	cursor string
}

// Add remembers ids until Work finishes them.
func (s *Set) Add(ids ...string) {
	s.mu.Lock()
	defer s.mu.Unlock()
	if s.items == nil {
		s.items = make(map[string]struct{}, len(ids))
	}
	for _, id := range ids {
		s.items[id] = struct{}{}
	}
}

// Work gives each remembered ID to do once and forgets those it reports done.
// After a batch with a failure it stops, so an outage costs one batch in each
// run; the next run goes on after the last ID tried. It returns the failures.
func (s *Set) Work(ctx context.Context, batch int, do func(context.Context, string) (done bool, err error)) error {
	var errs []error
	for i, id := range s.next() {
		if i%batch == 0 && len(errs) > 0 {
			break
		}
		if err := ctx.Err(); err != nil {
			return errors.Join(append(errs, err)...)
		}
		done, err := do(ctx, id)
		if err != nil {
			errs = append(errs, err)
		}
		s.tried(id, done)
	}
	return errors.Join(errs...)
}

// next lists every ID in order, starting after the last one tried.
func (s *Set) next() []string {
	s.mu.Lock()
	defer s.mu.Unlock()
	ids := make([]string, 0, len(s.items))
	for id := range s.items {
		ids = append(ids, id)
	}
	slices.Sort(ids)
	start, found := slices.BinarySearch(ids, s.cursor)
	if found {
		start++
	}
	return slices.Concat(ids[start:], ids[:start])
}

func (s *Set) tried(id string, done bool) {
	s.mu.Lock()
	defer s.mu.Unlock()
	s.cursor = id
	if done {
		delete(s.items, id)
	}
}
