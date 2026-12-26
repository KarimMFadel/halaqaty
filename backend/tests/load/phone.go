package main

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	"github.com/gorilla/websocket"
)

const (
	apiBase = "http://" + apiAddress + "/api/v1"
	// Values of the app: session_room_controller, chat_realtime_client,
	// notification_realtime_client and livekit_media_session.
	heartbeatInterval        = 30 * time.Second
	participantRefreshDelay  = time.Second
	notificationRefreshDelay = 200 * time.Millisecond
	sessionReconnectAttempts = 3
)

// catchUpDelays are the app's waits before it tries again to load what a chat
// missed while its connection was away.
var catchUpDelays = []time.Duration{2 * time.Second, 10 * time.Second}

// reconnectDelay is the app's wait before attempt n, counted from zero. The
// app adds no random part.
func reconnectDelay(attempt int) time.Duration { return time.Second << min(attempt, 2) }

// phone imitates one signed-in copy of the app.
type phone struct {
	run            *run
	circle, member int
	id, token      string
	backendSession string
	address        string

	sessionID string
	viewsChat bool
	inRoom    atomic.Bool
	marked    sync.Map // messages marked as read since the app started
	notices   debounce
	people    debounce
}

// debounce runs only the last of several calls that come close together.
type debounce struct {
	mu    sync.Mutex
	timer *time.Timer
}

func (d *debounce) after(delay time.Duration, call func()) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.timer != nil {
		d.timer.Stop()
	}
	d.timer = time.AfterFunc(delay, call)
}

// call sends one request and records it under name. A status outside 2xx is a
// failure, except the 404 that means "no round yet".
func (p *phone) call(ctx context.Context, name, method, path string, body, into any) bool {
	var payload io.Reader
	if body != nil {
		raw, err := json.Marshal(body)
		if err != nil {
			p.run.record.fail(name, "encode")
			return false
		}
		payload = bytes.NewReader(raw)
	}
	request, err := http.NewRequestWithContext(ctx, method, apiBase+path, payload)
	if err != nil {
		p.run.record.fail(name, "build")
		return false
	}
	request.Header.Set("Authorization", "Bearer "+p.token)
	request.Header.Set("X-Halaqaty-Session-ID", p.backendSession)
	request.Header.Set("X-Forwarded-For", p.address)
	if body != nil {
		request.Header.Set("Content-Type", "application/json")
	}
	if method != http.MethodGet {
		request.Header.Set("Idempotency-Key", uuid.NewString())
	}
	started := time.Now()
	response, err := p.run.client.Do(request)
	if err != nil {
		if ctx.Err() == nil {
			p.run.record.fail(name, "no answer")
		}
		return false
	}
	defer func() { _ = response.Body.Close() }()
	raw, err := io.ReadAll(response.Body)
	if err != nil {
		p.run.record.fail(name, "cut answer")
		return false
	}
	noRound := name == "GET queue" && response.StatusCode == http.StatusNotFound
	if response.StatusCode/100 != 2 && !noRound {
		p.run.record.fail(name, fmt.Sprintf("HTTP %d", response.StatusCode))
		return false
	}
	p.run.record.add(name, time.Since(started))
	if into != nil && !noRound {
		if err := json.Unmarshal(raw, into); err != nil {
			p.run.record.fail(name, "decode")
			return false
		}
	}
	return true
}

func (p *phone) get(ctx context.Context, name, path string) bool {
	return p.call(ctx, name, http.MethodGet, path, nil, nil)
}

func (p *phone) circlePath() string { return "/circles/" + circleID(p.circle) }

// openApp sends what the app sends from launch to a settled home page. It
// leaves out the push-token call: a seeded person has no device, so the server
// never tries to send a push.
func (p *phone) openApp(ctx context.Context) {
	if !p.get(ctx, "GET auth/me", "/auth/me") {
		return
	}
	together(
		func() { p.refreshNotices(ctx) },
		func() { p.get(ctx, "GET warnings", "/users/me/warnings") },
		func() {
			p.get(ctx, "GET circles", "/circles")
			p.get(ctx, "GET calendar", "/calendar/me?month="+time.Now().Format("2006-01"))
		},
	)
	p.run.background(func() { p.keepSocket(ctx, "notification", "", 0, nil) })
}

func (p *phone) refreshNotices(ctx context.Context) {
	p.get(ctx, "GET notifications", "/notifications?limit=20")
}

func (p *phone) openCircle(ctx context.Context) {
	together(
		func() { p.get(ctx, "GET circle", p.circlePath()) },
		func() { p.get(ctx, "GET members", p.circlePath()+"/members") },
	)
	p.get(ctx, "GET circle sessions", p.circlePath()+"/sessions")
}

// startSession is the teacher's Start press.
func (p *phone) startSession(ctx context.Context) (string, bool) {
	var created struct {
		ID string `json:"id"`
	}
	if !p.call(ctx, "POST create session", http.MethodPost, p.circlePath()+"/sessions", map[string]any{}, &created) {
		return "", false
	}
	p.sessionID = created.ID
	return created.ID, p.enterRoom(ctx, "start")
}

type mediaConnection struct {
	MediaConnection map[string]any `json:"media_connection"`
}

func (p *phone) enterRoom(ctx context.Context, action string) bool {
	var connection mediaConnection
	path := "/sessions/" + p.sessionID
	if !p.call(ctx, "POST "+action+" session", http.MethodPost, path+"/"+action, nil, &connection) {
		return false
	}
	if !p.connectMedia(connection) {
		p.run.record.fail("POST "+action+" session", "no media token")
		return false
	}
	p.inRoom.Store(true)
	p.run.arrived(ctx, p.circle)
	p.get(ctx, "GET participants", path+"/participants")
	p.get(ctx, "GET queue", path+"/queue")
	resync := func() {
		p.get(ctx, "GET participants", path+"/participants")
		p.get(ctx, "GET queue", path+"/queue")
	}
	p.run.background(func() { p.keepSocket(ctx, "session", "session."+p.sessionID, sessionReconnectAttempts, resync) })
	p.openChat(ctx)
	return true
}

// connectMedia tells the LiveKit stub who is in which room. The names are read
// from the media token, as LiveKit reads them.
func (p *phone) connectMedia(connection mediaConnection) bool {
	for _, value := range connection.MediaConnection {
		text, _ := value.(string)
		parts := strings.Split(text, ".")
		if len(parts) != 3 {
			continue
		}
		raw, err := base64.RawURLEncoding.DecodeString(parts[1])
		if err != nil {
			continue
		}
		var claims struct {
			Subject string `json:"sub"`
			Video   struct {
				Room string `json:"room"`
			} `json:"video"`
		}
		if json.Unmarshal(raw, &claims) == nil && claims.Video.Room != "" {
			p.run.stub.connect(claims.Video.Room, claims.Subject)
			return true
		}
	}
	return false
}

type chatMessage struct {
	ID       string `json:"id"`
	SenderID string `json:"sender_id"`
}

type messagePage struct {
	Data []chatMessage `json:"data"`
}

// openChat loads the circle chat. Someone who looks at it marks the loaded
// messages of others as read in one request, as the app does.
func (p *phone) openChat(ctx context.Context) {
	p.run.background(func() {
		p.keepSocket(ctx, "chat", "circle."+circleID(p.circle), 0, nil)
	})
	var page messagePage
	if !p.call(ctx, "GET messages", http.MethodGet, p.circlePath()+"/messages", nil, &page) || !p.viewsChat {
		return
	}
	together(
		func() { p.get(ctx, "GET pinned", p.circlePath()+"/messages/pinned") },
		func() { p.get(ctx, "GET blocks", "/users/me/blocks") },
		func() { p.markRead(ctx, page.Data) },
	)
}

// markRead sends one request for all messages of others not yet marked in this
// app run. Failed marks are forgotten, so the next opening or reconnect sends
// them again. A page is never longer than one request may be.
func (p *phone) markRead(ctx context.Context, messages []chatMessage) {
	if !p.viewsChat {
		return
	}
	var fresh []string
	for _, message := range messages {
		if message.SenderID == p.id {
			continue
		}
		if _, sent := p.marked.LoadOrStore(message.ID, true); !sent {
			fresh = append(fresh, message.ID)
		}
	}
	if len(fresh) == 0 {
		return
	}
	if !p.call(ctx, "POST messages read", http.MethodPost, p.circlePath()+"/messages/read", map[string]any{"message_ids": fresh}, nil) {
		for _, id := range fresh {
			p.marked.Delete(id)
		}
	}
}

// catchUp loads what the chat missed while its connection was away, and marks
// it as read.
func (p *phone) catchUp(ctx context.Context) {
	var page messagePage
	for try := 0; !p.call(ctx, "GET messages", http.MethodGet, p.circlePath()+"/messages", nil, &page); try++ {
		if try == len(catchUpDelays) || !pause(ctx, catchUpDelays[try]) {
			return
		}
	}
	p.markRead(ctx, page.Data)
}

// keepSocket holds one WebSocket open the way the app does until ctx ends. A
// limit of zero retries for ever. Otherwise it gives up after that many failed
// attempts in a row, where the app shows "Try again".
func (p *phone) keepSocket(ctx context.Context, kind, topic string, limit int, resync func()) {
	attempt := 0
	lostAt := time.Time{}
	for first := true; ctx.Err() == nil; first = false {
		connection, ok := p.dial(ctx, kind, topic)
		if ok {
			if !lostAt.IsZero() {
				p.run.record.add("back after restart: "+kind, time.Since(lostAt))
				if kind == "notification" {
					p.refreshNotices(ctx)
				}
			}
			// Also when only the first attempt failed: the page is older.
			if kind == "chat" && !first {
				p.run.background(func() { p.catchUp(ctx) })
			}
			attempt = 0
			p.read(ctx, kind, connection)
			if ctx.Err() != nil {
				return
			}
			lostAt = time.Now()
		}
		if limit > 0 && attempt >= limit {
			p.run.record.fail("back after restart: "+kind, "gave up")
			return
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(reconnectDelay(attempt)):
		}
		attempt++
		if resync != nil {
			resync()
		}
	}
}

func (p *phone) dial(ctx context.Context, kind, topic string) (*websocket.Conn, bool) {
	var ticket struct {
		Token string `json:"token"`
	}
	if !p.call(ctx, "POST realtime ticket", http.MethodPost, "/realtime/tickets", nil, &ticket) {
		return nil, false
	}
	name := "WS connect " + kind
	started := time.Now()
	connection, response, err := websocket.DefaultDialer.DialContext(ctx, "ws://"+apiAddress+"/api/v1/ws?token="+url.QueryEscape(ticket.Token),
		http.Header{"X-Forwarded-For": {p.address}})
	if err != nil {
		reason := "no answer"
		if response != nil {
			reason = fmt.Sprintf("HTTP %d", response.StatusCode)
			_ = response.Body.Close()
		}
		if ctx.Err() == nil {
			p.run.record.fail(name, reason)
		}
		return nil, false
	}
	if topic != "" {
		if err := p.subscribe(ctx, kind, topic, connection); err != nil {
			_ = connection.Close()
			p.run.record.fail(name, err.Error())
			return nil, false
		}
	}
	p.run.record.add(name, time.Since(started))
	return connection, true
}

// subscribe waits for the confirmation. An event of the topic may come first.
func (p *phone) subscribe(ctx context.Context, kind, topic string, connection *websocket.Conn) error {
	_ = connection.SetReadDeadline(time.Now().Add(15 * time.Second))
	if connection.WriteJSON(map[string]string{"action": "subscribe", "topic": topic}) != nil {
		return errors.New("not subscribed")
	}
	for {
		var event serverEvent
		if connection.ReadJSON(&event) != nil {
			return errors.New("no confirmation")
		}
		switch event.Type {
		case "subscribed":
			return nil
		case "error":
			return errors.New("refused")
		default:
			p.handle(ctx, kind, event, time.Now())
		}
	}
}

type serverEvent struct {
	Type    string          `json:"type"`
	Payload json.RawMessage `json:"payload"`
}

// read handles events until the connection ends.
func (p *phone) read(ctx context.Context, kind string, connection *websocket.Conn) {
	p.run.sockets.Add(1)
	defer p.run.sockets.Add(-1)
	closed := make(chan struct{})
	defer close(closed)
	go func() {
		ticker := time.NewTicker(heartbeatInterval)
		defer ticker.Stop()
		for {
			select {
			case <-ctx.Done():
				_ = connection.Close()
				return
			case <-closed:
				_ = connection.Close()
				return
			case <-ticker.C:
				_ = connection.WriteJSON(map[string]string{"type": "ping"})
			}
		}
	}()
	_ = connection.SetReadDeadline(time.Time{})
	for {
		var event serverEvent
		if err := connection.ReadJSON(&event); err != nil {
			return
		}
		p.handle(ctx, kind, event, time.Now())
	}
}

func (p *phone) handle(ctx context.Context, kind string, event serverEvent, at time.Time) {
	switch {
	case kind == "notification" && event.Type == "notification.updated":
		p.notices.after(notificationRefreshDelay, func() { p.refreshNotices(ctx) })
	case kind == "session" && strings.HasPrefix(event.Type, "queue.") && event.Type != "queue.state":
		var body struct {
			RoundID string `json:"round_id"`
			Version int64  `json:"version"`
		}
		if json.Unmarshal(event.Payload, &body) == nil {
			p.run.queueEvents.arrived(fmt.Sprintf("%s:%d", body.RoundID, body.Version), p.id, at)
		}
		p.run.background(func() { p.get(ctx, "GET queue", "/sessions/"+p.sessionID+"/queue") })
	case kind == "chat" && event.Type == "chat.message":
		var body chatMessage
		if json.Unmarshal(event.Payload, &body) != nil {
			return
		}
		p.run.chatEvents.arrived(body.ID, p.id, at)
		p.run.background(func() { p.markRead(ctx, []chatMessage{body}) })
	}
	// The app sends nothing for a "chat.message_read" event.
}

// together runs calls at the same time and waits for all of them.
func together(calls ...func()) {
	var group sync.WaitGroup
	for _, call := range calls {
		group.Add(1)
		go func() { defer group.Done(); call() }()
	}
	group.Wait()
}
