package realtime

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"

	phttp "github.com/KarimMFadel/halaqaty/backend/internal/platform/http"
)

const (
	// defaultMaxConnectionsPerUser and defaultMaxMessagesPerMinute apply until
	// SetLimits passes AUTH_WS_MAX_CONNECTIONS_PER_USER and
	// AUTH_WS_MAX_MESSAGES_PER_MIN.
	defaultMaxConnectionsPerUser = 3
	defaultMaxMessagesPerMinute  = 30

	realtimeActionSubscribe   = "subscribe"
	realtimeTypePing          = "ping"
	realtimeTypePong          = "pong"
	realtimeTypeError         = "error"
	realtimeTypeSubscribed    = "subscribed"
	realtimeErrorRateLimit    = "RATE_LIMITED"
	realtimeErrorInvalid      = "INVALID_PAYLOAD"
	realtimeErrorUnauthorized = "UNAUTHORIZED"
	realtimeErrorSessionEnded = "SESSION_ENDED"
	// realtimeWriteTimeout bounds every outbound frame write. A consumer that
	// cannot accept a frame within this window is closed as a slow client so
	// one stalled connection can never wedge the hub's fan-out.
	realtimeWriteTimeout = 10 * time.Second
	// realtimeProbeTimeout is how long a user's open connections have to answer
	// a ping when that user reaches the connection limit. It leaves room for a
	// slow mobile round trip and ends well inside the client's retries.
	realtimeProbeTimeout = 3 * time.Second
	// realtimeSendBuffer is the per-connection outbound queue depth. It is
	// deep enough to absorb legitimate enqueue bursts while the write pump
	// drains at wire speed; a consumer that falls this far behind is closed
	// as a slow client instead of buffering unboundedly. Frames are never
	// silently dropped.
	realtimeSendBuffer = 256
	// maxSeenEvents caps each deduplication set so long-lived topics cannot
	// grow without bound.
	maxSeenEvents = 1024
)

// rememberEvent records one deduplicated event ID, evicting an arbitrary entry
// once the set reaches maxSeenEvents so a long-lived topic cannot grow without
// bound. Eviction makes deduplication best-effort; clients still handle the
// documented at-least-once delivery semantics.
func rememberEvent(seen map[string]struct{}, eventID string) {
	for len(seen) >= maxSeenEvents {
		for id := range seen {
			delete(seen, id)
			break
		}
	}
	seen[eventID] = struct{}{}
}

// SessionTopicAuthorizer checks whether a user may subscribe to a live
// session topic. Implementations must revalidate current membership/presence.
type SessionTopicAuthorizer interface {
	AuthorizeSessionTopic(context.Context, string, string) error
}

// SessionSnapshotProvider supplies an already-redacted snapshot after a
// participant is authorized for a session topic.
type SessionSnapshotProvider func(context.Context, string, string) (map[string]any, error)

// SessionCommandHandler applies an authorized session command and returns its
// deduplication ID plus an already-redacted event envelope.
type SessionCommandHandler func(context.Context, string, string, string) (string, map[string]any, error)

// SessionEventAuthorizer returns the check for one event of the given session.
// It is called once per event, so it may cache what it reads for that event.
type SessionEventAuthorizer func(sessionID string) DeliveryAuthorizer

// AuthorizationError lets a domain command preserve its cause while the hub
// projects its canonical authorization-denial code without importing domains.
type AuthorizationError struct{ Err error }

// Error implements error.
func (e AuthorizationError) Error() string { return e.Err.Error() }

// Unwrap exposes the domain denial sentinel to callers.
func (e AuthorizationError) Unwrap() error { return e.Err }

// NewAuthorizationError marks one command failure as an authorization denial.
func NewAuthorizationError(err error) error { return AuthorizationError{Err: err} }

func isAuthorizationError(err error) bool {
	var authorizationError AuthorizationError
	return errors.As(err, &authorizationError)
}

// Hub is the authenticated, generic WebSocket transport. Domain handlers
// publish already-redacted events through BroadcastAuthorized; the hub owns topic
// authorization, connection limits, heartbeats, and delivery deduplication.
type Hub struct {
	tickets  *TicketService
	sessions SessionTopicAuthorizer
	upgrader websocket.Upgrader
	snapshot SessionSnapshotProvider
	command  SessionCommandHandler
	// commandRecipients authorizes the recipients of session command events.
	commandRecipients SessionEventAuthorizer
	chat              ChatCommandHandler
	// sessionOpen reports whether the backend session of a connection still holds.
	sessionOpen func(ctx context.Context, sessionID, userID string) (bool, error)
	events      []SessionEventProvider

	mu           sync.Mutex
	clients      map[*hubClient]struct{}
	userCounts   map[string]int
	seenEvents   map[string]map[string]struct{}
	writeTimeout time.Duration
	// maxConnections caps open connections per user; maxMessages caps
	// inbound messages per connection per minute.
	maxConnections int
	maxMessages    int
	probeTimeout   time.Duration
	// probes holds the running liveness probe of each user at the connection
	// limit; its channel closes when the probe ends.
	probes map[string]chan struct{}
}

type hubClient struct {
	conn      *websocket.Conn
	userID    string
	sessionID string
	token     string
	topics    map[string]struct{}
	send      chan []byte
	// ping asks the write pump for one ping frame without joining the queue.
	ping chan struct{}
	// pong holds the payload of the newest client ping still to be answered.
	// Only the read loop sends on it.
	pong   chan string
	closed bool
	// closeReason names why the server closed the connection, for the log.
	closeReason string
	opened      time.Time
	mu          sync.Mutex
	window      time.Time
	count       int
	// maxMessages is the hub's per-minute message limit when it connected.
	maxMessages int
	// answered is set while a probe waits for this connection; the read loop
	// closes it on the next frame.
	answered chan struct{}

	writeTimeout time.Duration
}

// NewHub constructs a realtime WebSocket hub.
func NewHub(tickets *TicketService, sessions SessionTopicAuthorizer) *Hub {
	return &Hub{tickets: tickets, sessions: sessions, upgrader: websocket.Upgrader{}, writeTimeout: realtimeWriteTimeout, clients: map[*hubClient]struct{}{}, userCounts: map[string]int{}, seenEvents: map[string]map[string]struct{}{}, maxConnections: defaultMaxConnectionsPerUser, maxMessages: defaultMaxMessagesPerMinute, probeTimeout: realtimeProbeTimeout, probes: map[string]chan struct{}{}}
}

// SetLimits sets the connections allowed per user and the messages allowed per
// connection each minute. A value of zero or less keeps the default (3, 30).
// Call it before the hub serves connections.
func (h *Hub) SetLimits(maxConnectionsPerUser, maxMessagesPerMinute int) {
	if h == nil {
		return
	}
	if maxConnectionsPerUser > 0 {
		h.maxConnections = maxConnectionsPerUser
	}
	if maxMessagesPerMinute > 0 {
		h.maxMessages = maxMessagesPerMinute
	}
}

// SetSessionCheck configures the check that the backend session of a connection
// is still open. The hub applies it to every handshake, subscription and
// command, and to the open connections of a person who reached the limit.
func (h *Hub) SetSessionCheck(open func(ctx context.Context, sessionID, userID string) (bool, error)) {
	if h != nil {
		h.sessionOpen = open
	}
}

// SetSessionSnapshotProvider configures the sessions-owned snapshot callback.
func (h *Hub) SetSessionSnapshotProvider(provider SessionSnapshotProvider) {
	if h != nil {
		h.snapshot = provider
	}
}

// SetSessionCommandHandler configures the sessions-owned command callback and
// the recipient check applied when each resulting event is delivered.
func (h *Hub) SetSessionCommandHandler(handler SessionCommandHandler, authorize SessionEventAuthorizer) {
	if h != nil {
		h.command, h.commandRecipients = handler, authorize
	}
}

// SetChatCommandHandler configures the chat-owned ephemeral command callback.
func (h *Hub) SetChatCommandHandler(handler ChatCommandHandler) {
	if h != nil {
		h.chat = handler
	}
}

// RegisterSessionEventProvider adds an event emitted after an authorized
// session-topic subscription. Providers run after the session snapshot.
func (h *Hub) RegisterSessionEventProvider(provider SessionEventProvider) {
	if h == nil || provider == nil {
		return
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	h.events = append(h.events, provider)
}

// ServeHTTP authenticates a ticket query parameter and serves one connection.
func (h *Hub) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	if h == nil || h.tickets == nil {
		http.Error(w, "realtime unavailable", http.StatusServiceUnavailable)
		return
	}
	ticket, err := h.tickets.Validate(r.URL.Query().Get("token"), "")
	if err != nil {
		logRefused(r.Context(), "", "ticket refused")
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	phttp.SetRequestUser(r.Context(), ticket.UserID)
	client := &hubClient{userID: ticket.UserID, sessionID: ticket.SessionID, token: r.URL.Query().Get("token"), topics: map[string]struct{}{}, send: make(chan []byte, realtimeSendBuffer), ping: make(chan struct{}, 1), pong: make(chan string, 1), window: time.Now(), opened: time.Now(), writeTimeout: h.writeTimeout, maxMessages: h.maxMessages}
	// The ticket may be older than a sign-out.
	if open, err := h.isSignedIn(r.Context(), client); err != nil {
		http.Error(w, "realtime unavailable", http.StatusServiceUnavailable)
		return
	} else if !open {
		logRefused(r.Context(), client.userID, closeReasonSignedOut)
		http.Error(w, "unauthorized", http.StatusUnauthorized)
		return
	}
	h.mu.Lock()
	full := h.userCounts[client.userID] >= h.maxConnections
	h.mu.Unlock()
	if full {
		h.dropSignedOutConnections(r.Context(), client.userID)
		h.dropSilentConnections(r.Context(), client.userID)
	}
	h.mu.Lock()
	if h.userCounts[client.userID] >= h.maxConnections {
		h.mu.Unlock()
		logRefused(r.Context(), client.userID, "connection limit")
		http.Error(w, "connection limit exceeded", http.StatusTooManyRequests)
		return
	}
	conn, err := h.upgrader.Upgrade(w, r, nil)
	if err != nil {
		h.mu.Unlock()
		logRefused(r.Context(), client.userID, "upgrade failed")
		return
	}
	client.conn = conn
	h.clients[client] = struct{}{}
	h.userCounts[client.userID]++
	h.mu.Unlock()
	readEnd := closeReasonLost
	defer func() {
		h.remove(client, readEnd)
		client.logClosed(r.Context())
	}()
	go client.writePump()
	conn.SetReadLimit(64 * 1024)
	_ = conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	conn.SetPongHandler(func(string) error {
		client.markAnswered()
		return conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	})
	// A client ping does not extend the read deadline: the heartbeat contract
	// is the client's ping message every 30 seconds.
	conn.SetPingHandler(func(payload string) error {
		client.markAnswered()
		client.queuePong(payload)
		return nil
	})
	for {
		_, raw, err := conn.ReadMessage()
		if err != nil {
			readEnd = readCloseReason(err)
			return
		}
		client.markAnswered()
		if !client.allowMessage() {
			writeRealtimeError(client, realtimeErrorRateLimit, "rate limit exceeded")
			continue
		}
		var msg struct {
			Action    string         `json:"action"`
			Type      string         `json:"type"`
			Topic     string         `json:"topic"`
			RequestID string         `json:"request_id"`
			Payload   map[string]any `json:"payload"`
		}
		if err := json.Unmarshal(raw, &msg); err != nil {
			writeRealtimeError(client, realtimeErrorInvalid, "invalid message")
			continue
		}
		if msg.Action == realtimeTypePing || msg.Type == realtimeTypePing {
			_ = conn.SetReadDeadline(time.Now().Add(90 * time.Second))
			_ = client.writeJSON(map[string]any{"type": realtimeTypePong, "server_time": time.Now().UTC().Format(time.RFC3339)})
			continue
		}
		if open, err := h.isSignedIn(r.Context(), client); err != nil {
			writeRealtimeError(client, realtimeErrorInvalid, "realtime check unavailable")
			continue
		} else if !open {
			readEnd = closeReasonSignedOut
			return
		}
		if msg.Type == CommandChatTyping {
			h.handleChatCommand(r.Context(), client, msg.RequestID, msg.Payload)
			continue
		}
		if strings.HasPrefix(msg.Type, "cmd.") {
			h.handleCommand(r.Context(), client, msg.Type, msg.Payload)
			continue
		}
		if msg.Action != realtimeActionSubscribe {
			writeRealtimeError(client, realtimeErrorInvalid, "unsupported realtime message")
			continue
		}
		topic, err := ParseTopic(msg.Topic)
		// Tickets are intentionally short-lived. Revalidate before every
		// subscription so a connection that outlives its handshake ticket cannot
		// restore a topic with stale authorization after a transport reconnect.
		freshTicket, refusal := h.tickets.Validate(client.token, client.userID)
		if err == nil && refusal == nil {
			refusal = h.authorize(r.Context(), freshTicket, client.userID, topic)
		}
		if err != nil || refusal != nil {
			if err == nil {
				logTopicRefused(r.Context(), client.userID, topic, refusal)
			}
			writeRealtimeError(client, realtimeErrorUnauthorized, "topic unauthorized")
			continue
		}
		var snapshot map[string]any
		if topic.Kind() == TopicSession && h.snapshot != nil {
			snapshot, err = h.snapshot(r.Context(), client.userID, topic.ID())
			if err != nil {
				logSessionFailure(r.Context(), "realtime session snapshot failed", client.userID, topic.ID(), err)
				writeRealtimeError(client, realtimeErrorSessionEnded, "session snapshot unavailable")
				continue
			}
		}
		client.mu.Lock()
		client.topics[topic.String()] = struct{}{}
		client.mu.Unlock()
		_ = client.writeJSON(map[string]any{"type": realtimeTypeSubscribed, "topic": topic.String()})
		if snapshot != nil {
			_ = client.writeJSON(snapshot)
		}
		if topic.Kind() == TopicSession {
			h.mu.Lock()
			providers := append([]SessionEventProvider(nil), h.events...)
			h.mu.Unlock()
			for _, provider := range providers {
				event, eventErr := provider(r.Context(), client.userID, topic.ID())
				if eventErr != nil {
					logSessionFailure(r.Context(), "realtime session event failed", client.userID, topic.ID(), eventErr)
					writeRealtimeError(client, realtimeErrorSessionEnded, "session event unavailable")
					break
				}
				if event != nil {
					_ = client.writeJSON(event)
				}
			}
		}
	}
}

// isSignedIn reports whether the connection's device is still signed in.
func (h *Hub) isSignedIn(ctx context.Context, client *hubClient) (bool, error) {
	if h.sessionOpen == nil {
		return true, nil
	}
	open, err := h.sessionOpen(ctx, client.sessionID, client.userID)
	if err != nil {
		logSessionCheckFailure(ctx, client.userID, err)
	}
	return open, err
}

// readCloseReason names why the read loop ended.
func readCloseReason(err error) string {
	var closeErr *websocket.CloseError
	if errors.As(err, &closeErr) && closeErr.Code != websocket.CloseAbnormalClosure {
		return closeReasonClient
	}
	var netErr net.Error
	if errors.As(err, &netErr) && netErr.Timeout() {
		return closeReasonIdle
	}
	return closeReasonLost
}

func (h *Hub) handleChatCommand(ctx context.Context, client *hubClient, requestID string, payload map[string]any) {
	if h.chat == nil {
		writeRealtimeError(client, realtimeErrorInvalid, "invalid chat command")
		return
	}
	command := ChatCommand{
		Connection: client.identity(),
		RequestID:  requestID,
		Payload:    payload,
	}
	if err := h.chat(ctx, command); err != nil {
		if !isAuthorizationError(err) {
			logChatCommandFailure(ctx, client.userID, err)
		}
		writeRealtimeError(client, chatCommandErrorCode(err), "chat command rejected")
	}
}

// chatCommandErrorCode preserves the realtime package's transport boundary:
// chat owns its sentinels, while the hub owns canonical wire error codes.
func chatCommandErrorCode(err error) string {
	if isAuthorizationError(err) {
		return realtimeErrorUnauthorized
	}
	return realtimeErrorInvalid
}

func (h *Hub) handleCommand(ctx context.Context, client *hubClient, command string, payload map[string]any) {
	sessionID, _ := payload["session_id"].(string)
	topic, err := NewSessionTopic(sessionID)
	if err != nil || h.command == nil || h.commandRecipients == nil {
		writeRealtimeError(client, realtimeErrorInvalid, "invalid session command")
		return
	}
	client.mu.Lock()
	_, subscribed := client.topics[topic.String()]
	client.mu.Unlock()
	if !subscribed {
		writeRealtimeError(client, realtimeErrorUnauthorized, "session topic is not subscribed")
		return
	}
	eventID, event, err := h.command(ctx, client.userID, sessionID, command)
	if err != nil {
		logSessionFailure(ctx, "realtime session command failed", client.userID, topic.ID(), err)
		writeRealtimeError(client, realtimeErrorInvalid, "session command rejected")
		return
	}
	delivery := AuthorizedDelivery{EventID: eventID, Payload: event, Authorize: h.commandRecipients(sessionID)}
	if err := h.BroadcastAuthorized(ctx, topic, delivery); err != nil {
		logSessionFailure(ctx, "realtime session broadcast failed", client.userID, topic.ID(), err)
		writeRealtimeError(client, realtimeErrorInvalid, "realtime event unavailable")
	}
}

func writeRealtimeError(client *hubClient, code, message string) {
	_ = client.writeJSON(map[string]any{"type": realtimeTypeError, "payload": map[string]any{"code": code, "message": message}})
}

// writeJSON queues one JSON reply frame on the connection's outbound pump.
// Every client-bound write shares that queue, so reply frames from the
// connection's read loop and broadcast frames keep strict per-connection FIFO
// order and no goroutine ever writes to the transport concurrently.
func (c *hubClient) writeJSON(v any) error {
	data, err := json.Marshal(v)
	if err != nil {
		return fmt.Errorf("marshal realtime reply: %w", err)
	}
	c.enqueue(data)
	return nil
}

// enqueue queues one pre-encoded frame for the connection's write pump. A
// full queue closes the connection as a slow client — queued frames go with
// it — instead of buffering unboundedly or blocking the caller.
func (c *hubClient) enqueue(frame []byte) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed {
		return
	}
	select {
	case c.send <- frame:
	default:
		c.closed = true
		if c.closeReason == "" {
			c.closeReason = closeReasonSlowClient
		}
		close(c.send)
		_ = c.conn.Close()
	}
}

// queuePong asks the write pump to answer a client ping. It replaces a pong
// still waiting to be written, because RFC 6455 lets an endpoint answer only
// the newest ping, so it never blocks the read loop. The library's default
// handler writes the pong itself under a one-second deadline, and a write that
// hits its deadline breaks the connection for good.
func (c *hubClient) queuePong(payload string) {
	select {
	case <-c.pong:
	default:
	}
	c.pong <- payload
}

// closeOutbound releases the connection's write pump: it stops new enqueues,
// closes the queue so the pump drains and exits, and closes the transport.
// It is safe to call more than once.
func (c *hubClient) closeOutbound(reason string) {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.closed {
		return
	}
	c.closed = true
	if c.closeReason == "" {
		c.closeReason = reason
	}
	close(c.send)
	_ = c.conn.Close()
}

// writePump is the connection's sole frame writer. It drains the outbound
// queue in enqueue order — broadcast order per connection — so fan-out never
// writes while the hub mutex is held. Every frame write is bounded by the
// connection's write timeout; a stalled or failing write closes the transport
// and the read loop then unregisters the client through remove.
func (c *hubClient) writePump() {
	for {
		messageType := websocket.TextMessage
		var frame []byte
		select {
		case <-c.ping:
			messageType = websocket.PingMessage
		case payload := <-c.pong:
			messageType, frame = websocket.PongMessage, []byte(payload)
		case queued, open := <-c.send:
			if !open {
				return
			}
			frame = queued
		}
		_ = c.conn.SetWriteDeadline(time.Now().Add(c.writeTimeout))
		if err := c.conn.WriteMessage(messageType, frame); err != nil {
			c.mu.Lock()
			// After a close reply the write is refused, not failed; the read
			// loop names the reason.
			if c.closeReason == "" && !errors.Is(err, websocket.ErrCloseSent) {
				c.closeReason = closeReasonWriteFailed
			}
			c.mu.Unlock()
			_ = c.conn.Close()
			return
		}
	}
}

func (c *hubClient) identity() ConnectionIdentity {
	return ConnectionIdentity{UserID: c.userID, SessionID: c.sessionID}
}

// authorize returns why the user may not subscribe to the topic, or nil.
func (h *Hub) authorize(ctx context.Context, ticket Ticket, userID string, topic Topic) error {
	if topic.Kind() == TopicCircle {
		if !ticket.Covers(topic) {
			return errors.New("ticket does not cover the circle")
		}
		return nil
	}
	if h.sessions == nil {
		return errors.New("live sessions are not configured")
	}
	return h.sessions.AuthorizeSessionTopic(ctx, userID, topic.ID())
}

func (c *hubClient) allowMessage() bool {
	c.mu.Lock()
	defer c.mu.Unlock()
	now := time.Now()
	if now.Sub(c.window) >= time.Minute {
		c.window, c.count = now, 0
	}
	if c.count >= c.maxMessages {
		return false
	}
	c.count++
	return true
}

// markAnswered tells a waiting probe that the connection is alive.
func (c *hubClient) markAnswered() {
	c.mu.Lock()
	defer c.mu.Unlock()
	if c.answered != nil {
		close(c.answered)
		c.answered = nil
	}
}

// answersPing pings the connection and reports whether any frame arrives
// within timeout. The write pump sends the ping under its own write timeout:
// a write that hits its deadline breaks the connection for good, so the
// shorter probe timeout must never bound one. On a stalled downlink the ping
// waits, and any frame the client sends meanwhile still counts.
func (c *hubClient) answersPing(timeout time.Duration) bool {
	answered := make(chan struct{})
	c.mu.Lock()
	c.answered = answered
	c.mu.Unlock()
	select {
	case c.ping <- struct{}{}:
	default: // An earlier ping is still waiting to be written.
	}
	timer := time.NewTimer(timeout)
	defer timer.Stop()
	select {
	case <-answered:
		return true
	case <-timer.C:
	}
	// Both may be ready at once on a busy server; the answer wins.
	select {
	case <-answered:
		return true
	default:
		return false
	}
}

// dropSilentConnections pings the user's open connections and removes those
// that do not answer, so sockets left behind by a network change do not hold
// the user's slots until their read deadline. Connections that answer are
// never removed. The read loop handles one message at a time, so one that
// spends the whole timeout inside a command also counts as silent; its client
// reconnects. Handshakes that arrive during a probe wait for that probe, so
// each user has at most one running.
func (h *Hub) dropSilentConnections(ctx context.Context, userID string) {
	h.mu.Lock()
	if running, ok := h.probes[userID]; ok {
		h.mu.Unlock()
		select {
		case <-running:
		case <-ctx.Done():
		}
		return
	}
	done := make(chan struct{})
	h.probes[userID] = done
	open := h.connectionsOf(userID)
	h.mu.Unlock()

	var wait sync.WaitGroup
	for _, client := range open {
		wait.Go(func() {
			if !client.answersPing(h.probeTimeout) {
				h.remove(client, closeReasonSilent)
			}
		})
	}
	wait.Wait()

	h.mu.Lock()
	delete(h.probes, userID)
	h.mu.Unlock()
	close(done)
}

// dropSignedOutConnections removes the user's connections whose device signed
// out, so an old phone cannot hold the slots of a new one.
func (h *Hub) dropSignedOutConnections(ctx context.Context, userID string) {
	h.mu.Lock()
	connections := h.connectionsOf(userID)
	h.mu.Unlock()
	for _, client := range connections {
		if open, err := h.isSignedIn(ctx, client); err == nil && !open {
			h.remove(client, closeReasonSignedOut)
		}
	}
}

// connectionsOf returns the user's open connections. The caller holds h.mu.
func (h *Hub) connectionsOf(userID string) []*hubClient {
	connections := make([]*hubClient, 0, h.maxConnections)
	for client := range h.clients {
		if client.userID == userID {
			connections = append(connections, client)
		}
	}
	return connections
}

// remove closes the connection and frees its slot. It is safe to call more
// than once.
func (h *Hub) remove(client *hubClient, reason string) {
	client.closeOutbound(reason)
	h.mu.Lock()
	defer h.mu.Unlock()
	if _, registered := h.clients[client]; !registered {
		return
	}
	delete(h.clients, client)
	h.userCounts[client.userID]--
}

// subscribedTargets snapshots the clients currently subscribed to the topic
// under the hub mutex, without holding it across any delivery work.
func (h *Hub) subscribedTargets(topic Topic) []*hubClient {
	targets := make([]*hubClient, 0, len(h.clients))
	for client := range h.clients {
		client.mu.Lock()
		_, subscribed := client.topics[topic.String()]
		client.mu.Unlock()
		if subscribed {
			targets = append(targets, client)
		}
	}
	return targets
}

// authorizeTargets verifies every candidate connection outside the hub mutex
// so a slow membership read cannot stall other deliveries. Verifying all
// targets before any enqueue aborts the whole delivery on a verification
// failure — callers retry it and deduplication stays unmarked — while denials
// suppress only their own connection.
func authorizeTargets(ctx context.Context, targets []*hubClient, authorize DeliveryAuthorizer) ([]*hubClient, error) {
	allowed := make(map[*hubClient]struct{}, len(targets))
	for _, client := range targets {
		ok, err := authorize(ctx, client.identity())
		if err != nil {
			return nil, fmt.Errorf("authorize realtime delivery: %w", err)
		}
		if ok {
			allowed[client] = struct{}{}
		}
	}
	verified := targets[:0]
	for _, client := range targets {
		if _, ok := allowed[client]; ok {
			verified = append(verified, client)
		}
	}
	return verified, nil
}

// BroadcastAuthorized sends one redacted event to currently subscribed
// clients that pass the injected authorization immediately before delivery.
// Duplicate event IDs are ignored per topic; empty IDs disable deduplication.
func (h *Hub) BroadcastAuthorized(ctx context.Context, topic Topic, delivery AuthorizedDelivery) error {
	if h == nil {
		return errors.New("realtime hub is not configured")
	}
	if delivery.Authorize == nil {
		return errors.New("realtime delivery authorizer is not configured")
	}
	eventID := delivery.EventID
	encoded, err := json.Marshal(delivery.Payload)
	if err != nil {
		return err
	}
	// deliver enqueues and marks deduplication atomically under the hub mutex,
	// never holding it across a transport write, so a slow consumer cannot
	// block fan-out to other users or upgrade handshakes. Enqueue order under
	// h.mu keeps per-connection frame order equal to broadcast order.
	deliver := func(targets []*hubClient) {
		h.mu.Lock()
		defer h.mu.Unlock()
		if eventID != "" {
			if _, alreadySeen := h.seenEvents[topic.String()][eventID]; alreadySeen {
				return
			}
		}
		for _, client := range targets {
			if _, registered := h.clients[client]; !registered {
				continue
			}
			client.enqueue(encoded)
		}
		if eventID != "" {
			rememberEvent(h.seenEvents[topic.String()], eventID)
		}
	}
	h.mu.Lock()
	if eventID != "" {
		seen := h.seenEvents[topic.String()]
		if seen == nil {
			seen = map[string]struct{}{}
			h.seenEvents[topic.String()] = seen
		}
		if _, alreadySeen := seen[eventID]; alreadySeen {
			h.mu.Unlock()
			return nil
		}
	}
	targets := h.subscribedTargets(topic)
	h.mu.Unlock()
	targets, err = authorizeTargets(ctx, targets, delivery.Authorize)
	if err != nil {
		return err
	}
	deliver(targets)
	return nil
}

// SendToUsers sends one redacted event directly to every authenticated
// connection of the listed users, independent of circle subscriptions. Each
// connection must pass the injected authorization immediately before delivery.
func (h *Hub) SendToUsers(ctx context.Context, userIDs []string, delivery AuthorizedDelivery) error {
	if h == nil {
		return errors.New("realtime hub is not configured")
	}
	if delivery.Authorize == nil {
		return errors.New("realtime delivery authorizer is not configured")
	}
	encoded, err := json.Marshal(delivery.Payload)
	if err != nil {
		return fmt.Errorf("marshal realtime delivery: %w", err)
	}
	targets := make(map[string]struct{}, len(userIDs))
	for _, userID := range userIDs {
		if userID != "" {
			targets[userID] = struct{}{}
		}
	}
	h.mu.Lock()
	if delivery.EventID != "" {
		for userID := range targets {
			key := "direct:" + userID
			seen := h.seenEvents[key]
			if seen == nil {
				seen = map[string]struct{}{}
				h.seenEvents[key] = seen
			}
			if _, ok := seen[delivery.EventID]; ok {
				delete(targets, userID)
			}
		}
	}
	clients := make([]*hubClient, 0, len(h.clients))
	for client := range h.clients {
		if _, ok := targets[client.userID]; ok {
			clients = append(clients, client)
		}
	}
	h.mu.Unlock()
	if len(targets) > 0 && len(clients) > 0 {
		clients, err = authorizeTargets(ctx, clients, delivery.Authorize)
		if err != nil {
			return err
		}
	}
	h.mu.Lock()
	defer h.mu.Unlock()
	if delivery.EventID != "" {
		for userID := range targets {
			if _, alreadySeen := h.seenEvents["direct:"+userID][delivery.EventID]; alreadySeen {
				delete(targets, userID)
			}
		}
	}
	for _, client := range clients {
		if _, registered := h.clients[client]; !registered {
			continue
		}
		if _, ok := targets[client.userID]; !ok {
			continue
		}
		client.enqueue(encoded)
	}
	if delivery.EventID != "" {
		for userID := range targets {
			rememberEvent(h.seenEvents["direct:"+userID], delivery.EventID)
		}
	}
	return nil
}
