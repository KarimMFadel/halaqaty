package sessions

import (
	"context"
	"errors"
	"reflect"
	"testing"
)

// departureFakeStore answers which session of a circle is active.
type departureFakeStore struct {
	*presenceFakeStore
	active    map[string]string
	activeErr error
}

func (d *departureFakeStore) ActiveSessionInCircle(_ context.Context, circleID string) (string, bool, error) {
	id, ok := d.active[circleID]
	return id, ok, d.activeErr
}

func newDepartureService(t *testing.T) (*Service, *departureFakeStore, *endingRecorder, Session) {
	t.Helper()
	_, presence, gateway, sess := newPresenceService(t)
	store := &departureFakeStore{presenceFakeStore: presence, active: map[string]string{}}
	roles := &fakeRoles{roles: map[string]map[string]string{}}
	seedUS1Roles(roles)
	svc := NewService(store, gateway, roles)
	return svc, store, gateway, sess
}

// T100: a member who leaves the circle or is removed is taken out of its live
// session at once: their presence ends and the media room drops them.
func TestMemberDeparted_LeavesTheActiveSessionAndDisconnects(t *testing.T) {
	svc, store, gateway, sess := newDepartureService(t)
	store.active[us1CircleID] = sess.ID
	store.departure = Departure{Left: true}
	svc.MemberDeparted(context.Background(), us1CircleID, us1Student)
	if !reflect.DeepEqual(store.askedLast, []bool{false}) {
		t.Fatalf("departure asks = %v, want one departure that never waits for a choice", store.askedLast)
	}
	if !reflect.DeepEqual(gateway.removed, []string{us1Student}) {
		t.Fatalf("disconnected = %v, want the departed member", gateway.removed)
	}
}

func TestMemberDeparted_DoesNothingWithoutAnActiveSession(t *testing.T) {
	svc, store, gateway, _ := newDepartureService(t)
	svc.MemberDeparted(context.Background(), us1CircleID, us1Student)
	store.activeErr = errors.New("database unavailable")
	svc.MemberDeparted(context.Background(), us1CircleID, us1Student)
	if len(store.askedLast) != 0 || len(gateway.removed) != 0 {
		t.Fatalf("departures=%v disconnected=%v, want none", store.askedLast, gateway.removed)
	}
}

func TestMemberDeparted_StoreWithoutTheLookupIsIgnored(t *testing.T) {
	svc, _, gateway, _ := newPresenceService(t)
	svc.MemberDeparted(context.Background(), us1CircleID, us1Student)
	if len(gateway.removed) != 0 {
		t.Fatalf("disconnected = %v, want none", gateway.removed)
	}
}

type connectedFakeStore struct {
	*presenceFakeStore
	connected []string
	err       error
}

func (c *connectedFakeStore) ConnectedSessions(context.Context, string) ([]string, error) {
	return c.connected, c.err
}

// F-025: a lost phone stops hearing the room when its owner signs out of every
// device.
func TestSignedOutEverywhere_LeavesTheSessionAndDisconnects(t *testing.T) {
	for _, tc := range []struct {
		name string
		err  error
		want []string
	}{
		// The fake room refuses every time.
		{"in a session, tried again after a failure", nil, []string{us1Student, us1Student, us1Student}},
		{"lookup fails", errors.New("database unavailable"), nil},
	} {
		t.Run(tc.name, func(t *testing.T) {
			_, presence, gateway, sess := newPresenceService(t)
			presence.departure = Departure{Left: true}
			store := &connectedFakeStore{presenceFakeStore: presence, connected: []string{sess.ID}, err: tc.err}
			roles := &fakeRoles{roles: map[string]map[string]string{}}
			seedUS1Roles(roles)
			NewService(store, gateway, roles).SignedOutEverywhere(context.Background(), us1Student)
			if !reflect.DeepEqual(gateway.removed, tc.want) {
				t.Fatalf("disconnected = %v, want %v", gateway.removed, tc.want)
			}
		})
	}
}
