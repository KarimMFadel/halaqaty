package realtime

import (
	"context"
	"net/http"
	"net/http/httptest"
	"sync/atomic"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

// TestHub_ReconnectAfterNetworkChangeReplacesSilentConnections holds three
// connections that never read, so they answer no ping and send no close, as
// after a phone moves from Wi-Fi to mobile data. The live room then retries
// after 1, 2 and 4 seconds.
func TestHub_ReconnectAfterNetworkChangeReplacesSilentConnections(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	server := httptest.NewServer(hub)
	defer server.Close()
	ticket, _ := tickets.Issue(context.Background(), "user-1")
	for range defaultMaxConnectionsPerUser {
		conn := dialHub(t, server, ticket.Token)
		defer func() { _ = conn.Close() }()
	}

	url := "ws" + server.URL[len("http"):] + "?token=" + ticket.Token
	var statuses []any
	for _, delay := range []time.Duration{time.Second, 2 * time.Second, 4 * time.Second} {
		time.Sleep(delay)
		conn, response, err := websocket.DefaultDialer.Dial(url, nil)
		statuses = append(statuses, responseStatus(response))
		if err == nil {
			_ = conn.Close()
			return
		}
	}
	t.Fatalf("reconnect statuses = %v, want %d within the room's retries", statuses, http.StatusSwitchingProtocols)
}

// TestHub_LimitDropsOnlySilentConnections asserts that the freed slots are the
// silent ones: a connection that answers stays open, and the limit still holds.
func TestHub_LimitDropsOnlySilentConnections(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	hub.probeTimeout = 500 * time.Millisecond
	server := httptest.NewServer(hub)
	defer server.Close()
	ticket, _ := tickets.Issue(context.Background(), "user-1")

	live := dialHub(t, server, ticket.Token)
	defer func() { _ = live.Close() }()
	liveClosed := make(chan struct{})
	go func() {
		defer close(liveClosed)
		for {
			if _, _, err := live.ReadMessage(); err != nil {
				return
			}
		}
	}()
	for range defaultMaxConnectionsPerUser - 1 {
		silent := dialHub(t, server, ticket.Token)
		defer func() { _ = silent.Close() }()
	}

	// Reconnects arrive together, one more than the two silent slots.
	url := "ws" + server.URL[len("http"):] + "?token=" + ticket.Token
	statuses := make(chan int, defaultMaxConnectionsPerUser)
	for range defaultMaxConnectionsPerUser {
		go func() {
			conn, response, err := websocket.DefaultDialer.Dial(url, nil)
			if err == nil {
				answerPings(conn)
				t.Cleanup(func() { _ = conn.Close() })
			}
			if response == nil {
				statuses <- 0
				return
			}
			statuses <- response.StatusCode
		}()
	}
	got := map[int]int{}
	for range defaultMaxConnectionsPerUser {
		got[<-statuses]++
	}
	if got[http.StatusSwitchingProtocols] != 2 || got[http.StatusTooManyRequests] != 1 {
		t.Fatalf("reconnect statuses = %v, want two 101 and one 429", got)
	}
	select {
	case <-liveClosed:
		t.Fatal("the answering connection was closed")
	default:
	}
	hub.mu.Lock()
	defer hub.mu.Unlock()
	if hub.userCounts["user-1"] != defaultMaxConnectionsPerUser || len(hub.clients) != defaultMaxConnectionsPerUser {
		t.Fatalf("open connections = %d counted, %d registered; want 3", hub.userCounts["user-1"], len(hub.clients))
	}
	if len(hub.probes) != 0 {
		t.Fatalf("probes left running = %d, want 0", len(hub.probes))
	}
}

// TestHub_LimitLeavesOtherUsersConnectionsOpen asserts that one user's
// reconnect never closes another user's connection, even a silent one.
func TestHub_LimitLeavesOtherUsersConnectionsOpen(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	hub.SetLimits(1, 30)
	hub.probeTimeout = 200 * time.Millisecond
	server := httptest.NewServer(hub)
	defer server.Close()
	for _, userID := range []string{"user-2", "user-1", "user-1"} {
		ticket, _ := tickets.Issue(context.Background(), userID)
		conn := dialHub(t, server, ticket.Token)
		defer func() { _ = conn.Close() }()
	}
	hub.mu.Lock()
	defer hub.mu.Unlock()
	if hub.userCounts["user-1"] != 1 || hub.userCounts["user-2"] != 1 {
		t.Fatalf("open connections = %v, want one per user", hub.userCounts)
	}
}

// TestHub_LimitKeepsConnectionThatSendsWhileItsWritesStall asserts that a
// client on a stalled downlink keeps a working connection while its own frames
// arrive, whether a reply or the probe's ping is the write that stalls, and
// whether it sends messages or only protocol pings.
func TestHub_LimitKeepsConnectionThatSendsWhileItsWritesStall(t *testing.T) {
	t.Parallel()
	sendMessage := func(conn *websocket.Conn) { _ = conn.WriteJSON(map[string]any{"type": "ping"}) }
	sendPing := func(conn *websocket.Conn) {
		_ = conn.WriteControl(websocket.PingMessage, nil, time.Now().Add(5*time.Second))
	}
	for name, test := range map[string]struct {
		replyPending bool
		send         func(*websocket.Conn)
	}{
		"reply stalls":                     {replyPending: true, send: sendMessage},
		"ping stalls":                      {send: sendMessage},
		"client sends only protocol pings": {replyPending: true, send: sendPing},
	} {
		t.Run(name, func(t *testing.T) {
			t.Parallel()
			tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
			hub := NewHub(tickets, hubSessionAuthorizer{})
			hub.probeTimeout = 500 * time.Millisecond
			server, listener := startPipeHub(t, hub)
			ticket, _ := tickets.Issue(context.Background(), "user-1")
			conn := dialHubPipe(t, listener, ticket.Token)
			defer stopPipeHub(server, conn)()

			// Nothing reads until the probe ends, so the first write stalls.
			if test.replyPending {
				writeHub(t, conn, map[string]any{"type": "ping"})
			}
			probed := make(chan struct{})
			go func() {
				defer close(probed)
				hub.dropSilentConnections(context.Background(), "user-1")
			}()
			for probing := true; probing; {
				select {
				case <-probed:
					probing = false
				case <-time.After(50 * time.Millisecond):
					test.send(conn)
				}
			}

			// The downlink recovers: the waiting reply must still arrive.
			_ = conn.SetReadDeadline(time.Now().Add(5 * time.Second))
			var reply map[string]any
			if err := conn.ReadJSON(&reply); err != nil || reply["type"] != realtimeTypePong {
				t.Fatalf("a connection that was still sending was broken: reply = %v, err = %v", reply, err)
			}
			hub.mu.Lock()
			defer hub.mu.Unlock()
			if hub.userCounts["user-1"] != 1 {
				t.Fatal("a connection that was still sending was removed")
			}
		})
	}
}

// TestHub_ClientPingSurvivesStalledDownlink asserts that a pong the client is
// slow to read neither breaks the connection nor blocks its read loop, and
// that the newest waiting ping is answered with its own payload.
func TestHub_ClientPingSurvivesStalledDownlink(t *testing.T) {
	t.Parallel()
	tickets := NewTicketService(hubTicketReader{circleID: "11111111-1111-1111-1111-111111111111"})
	hub := NewHub(tickets, hubSessionAuthorizer{})
	server, listener := startPipeHub(t, hub)
	ticket, _ := tickets.Issue(context.Background(), "user-1")
	conn := dialHubPipe(t, listener, ticket.Token)
	defer stopPipeHub(server, conn)()

	// Nothing reads for longer than the library's own one-second pong deadline.
	for _, payload := range []string{"first", "second", "newest"} {
		if err := conn.WriteControl(websocket.PingMessage, []byte(payload), time.Now().Add(5*time.Second)); err != nil {
			t.Fatalf("send ping %q: %v", payload, err)
		}
	}
	time.Sleep(1500 * time.Millisecond)
	writeHub(t, conn, map[string]any{"type": "ping"})

	// The pong and the reply may arrive in either order.
	newest := make(chan struct{})
	var pongs atomic.Int32
	conn.SetPongHandler(func(payload string) error {
		pongs.Add(1)
		if payload == "newest" {
			close(newest)
		}
		return nil
	})
	replies := make(chan error, 1)
	go func() {
		for {
			_, _, err := conn.ReadMessage()
			select {
			case replies <- err:
			default:
			}
			if err != nil {
				return
			}
		}
	}()
	timeout := time.After(5 * time.Second)
	select {
	case err := <-replies:
		if err != nil {
			t.Fatalf("the stalled pong broke the connection: %v", err)
		}
	case <-timeout:
		t.Fatal("no reply after the downlink recovered")
	}
	select {
	case <-newest:
	case <-timeout:
		t.Fatal("the newest ping was not answered with its payload")
	}
	// At most the pong being written when the downlink stalled, and the newest.
	if got := pongs.Load(); got > 2 {
		t.Fatalf("pongs = %d, want the replaced ping left unanswered", got)
	}
}
