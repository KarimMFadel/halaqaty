package main

import (
	"context"
	"fmt"
	"net/http"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5"
)

// profile is one assumed size of the evening peak: every live circle starts
// its session at the same time.
type profile struct {
	name     string
	circles  int
	students int // per circle, beside the teacher
}

var profiles = []profile{
	{"trial", 1, 5},    // the closed trial: one teacher, five students
	{"launch", 10, 4},  // the constitution's target: 50 people, 10 live sessions
	{"growth", 10, 29}, // full circles: 300 people, 10 live sessions
}

const (
	openWindow  = 20 * time.Second // people open the app over this time
	joinWindow  = 10 * time.Second // students join after the teacher's start
	liveTime    = 60 * time.Second
	turnEvery   = 6 * time.Second // one queue action per circle; far faster than real recitation
	chatEvery   = 10 * time.Second
	settleTime  = 5 * time.Second
	recoverTime = 20 * time.Second
	// One phone in chatViewerShare looks at the chat during the session.
	chatViewerShare = 3
)

// deliveries matches live events with the request that caused them.
type deliveries struct {
	mu       sync.Mutex
	sent     map[string]delivery
	received map[string]map[string]time.Time
}

type delivery struct {
	at       time.Time
	expected int
}

func newDeliveries() *deliveries {
	return &deliveries{sent: map[string]delivery{}, received: map[string]map[string]time.Time{}}
}

func (d *deliveries) expect(id string, at time.Time, people int) {
	d.mu.Lock()
	defer d.mu.Unlock()
	d.sent[id] = delivery{at, people}
}

func (d *deliveries) arrived(id, person string, at time.Time) {
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.received[id] == nil {
		d.received[id] = map[string]time.Time{}
	}
	if _, seen := d.received[id][person]; !seen {
		d.received[id][person] = at
	}
}

func (d *deliveries) report(record *recorder, name string) {
	d.mu.Lock()
	defer d.mu.Unlock()
	for id, sent := range d.sent {
		for _, at := range d.received[id] {
			record.add(name, at.Sub(sent.at))
		}
		for range sent.expected - len(d.received[id]) {
			record.fail(name, "never arrived")
		}
	}
	d.sent, d.received = map[string]delivery{}, map[string]map[string]time.Time{}
}

// run holds the state of one profile.
type run struct {
	profile     profile
	api         *apiServer
	stub        *stubs
	record      *recorder
	client      *http.Client
	phones      [][]*phone // by circle, teacher first
	together    bool       // all teachers act in the same instant
	queueEvents *deliveries
	chatEvents  *deliveries
	sockets     atomic.Int64
	liveSockets int64
	liveCPU     float64
	liveMemory  float64
	work        sync.WaitGroup
}

func newRun(p profile, api *apiServer, stub *stubs, record *recorder) *run {
	people := p.circles * (p.students + 1)
	r := &run{profile: p, api: api, stub: stub, record: record,
		// Each phone may use several connections at once, as the app does.
		client:      &http.Client{Timeout: 15 * time.Second, Transport: &http.Transport{MaxIdleConnsPerHost: people * 2}},
		queueEvents: newDeliveries(), chatEvents: newDeliveries()}
	now := time.Now()
	for c := 1; c <= p.circles; c++ {
		var circle []*phone
		for m := 0; m <= p.students; m++ {
			circle = append(circle, &phone{run: r, circle: c, member: m, id: userID(c, m), token: unsignedToken(firebaseUID(c, m), now),
				backendSession: backendSessionID(c, m), address: fmt.Sprintf("10.0.%d.%d", c, m+1), viewsChat: m%chatViewerShare == 1})
		}
		r.phones = append(r.phones, circle)
	}
	return r
}

func (r *run) background(work func()) {
	r.work.Add(1)
	go func() { defer r.work.Done(); work() }()
}

// arrived makes everyone already in the circle's room reload the people list
// one second after the last arrival.
func (r *run) arrived(ctx context.Context, circle int) {
	for _, p := range r.phones[circle-1] {
		if p.inRoom.Load() {
			p.people.after(participantRefreshDelay, func() {
				if ctx.Err() == nil {
					p.get(ctx, "GET participants", "/sessions/"+p.sessionID+"/participants")
				}
			})
		}
	}
}

// spread calls each phone at an even step inside the window, circles mixed.
func (r *run) spread(ctx context.Context, window time.Duration, act func(*phone)) {
	var order []*phone
	for m := 0; m <= r.profile.students; m++ {
		for _, circle := range r.phones {
			order = append(order, circle[m])
		}
	}
	var group sync.WaitGroup
	for i, p := range order {
		group.Add(1)
		go func() {
			defer group.Done()
			if pause(ctx, window*time.Duration(i)/time.Duration(len(order))) {
				act(p)
			}
		}()
	}
	group.Wait()
}

func pause(ctx context.Context, d time.Duration) bool {
	select {
	case <-ctx.Done():
		return false
	case <-time.After(d):
		return true
	}
}

// evening plays the whole peak: opening the app, all sessions starting
// together, live recitation with chat, and a server restart in the middle.
func (r *run) evening(ctx context.Context, outage time.Duration) error {
	ctx, cancel := context.WithCancel(ctx)
	defer func() { cancel(); r.work.Wait() }()

	r.record.setPhase("1. Everyone opens the app over 20 seconds")
	r.spread(ctx, openWindow, func(p *phone) { p.openApp(ctx); p.openCircle(ctx) })

	r.record.setPhase("2. All sessions start together and the students join over 10 seconds")
	var started sync.WaitGroup
	var failed atomic.Int64
	for _, circle := range r.phones {
		started.Add(1)
		go func() {
			defer started.Done()
			sessionID, ok := circle[0].startSession(ctx)
			if !ok {
				failed.Add(1)
				return
			}
			var joins sync.WaitGroup
			for i, student := range circle[1:] {
				joins.Add(1)
				go func() {
					defer joins.Done()
					student.sessionID = sessionID
					if pause(ctx, joinWindow*time.Duration(i)/time.Duration(len(circle)-1)) {
						student.enterRoom(ctx, "join")
					}
				}()
			}
			joins.Wait()
		}()
	}
	started.Wait()
	if failed.Load() > 0 {
		return fmt.Errorf("%d sessions did not start; see the API log", failed.Load())
	}
	pause(ctx, settleTime)

	r.record.setPhase("3. Live: one queue action every 6 seconds and one chat message every 10 seconds in each circle")
	r.live(ctx)
	r.liveSockets = r.sockets.Load()
	r.liveCPU, r.liveMemory = r.api.usage()
	pause(ctx, settleTime)
	r.queueEvents.report(r.record, "queue action to each person")
	r.chatEvents.report(r.record, "chat message to each person")

	r.record.setPhase(fmt.Sprintf("4. The server restarts and stays down %s longer; everyone reconnects", outage))
	stopped := time.Now()
	r.api.stop()
	pause(ctx, outage)
	if err := r.api.start(ctx); err != nil {
		return err
	}
	r.record.add("server down", time.Since(stopped))
	pause(ctx, recoverTime)
	return nil
}

func (r *run) live(ctx context.Context) {
	ctx, cancel := context.WithTimeout(ctx, liveTime)
	defer cancel()
	var circles sync.WaitGroup
	for i, circle := range r.phones {
		// Circles do not act in the same millisecond.
		offset := turnEvery * time.Duration(i) / time.Duration(len(r.phones))
		circles.Add(2)
		go func() {
			defer circles.Done()
			if pause(ctx, offset) {
				r.teach(ctx, circle)
			}
		}()
		go func() {
			defer circles.Done()
			if !pause(ctx, offset) {
				return
			}
			for n := 0; ; n++ {
				r.say(ctx, circle, circle[1+n%(len(circle)-1)], n)
				if !pause(ctx, chatEvery) {
					return
				}
			}
		}()
	}
	circles.Wait()
}

type queueState struct {
	RoundID string `json:"round_id"`
	Version int64  `json:"version"`
	Entries []struct {
		ID      string `json:"id"`
		Status  string `json:"status"`
		Version int64  `json:"version"`
	} `json:"entries"`
}

// teach runs one round until time is up: each student is selected, started, and
// graded. The live time ends before the round does.
func (r *run) teach(ctx context.Context, circle []*phone) {
	teacher := circle[0]
	path := "/sessions/" + teacher.sessionID + "/queue"
	var state queueState
	act := func(name, method, path string, body map[string]any) bool {
		people := len(circle)
		if body["grade"] != nil {
			people = 2 // a grade reaches only the teacher and that student
		}
		return r.queueAction(ctx, teacher, people, name, method, path, body, &state) && r.nextTurn(ctx)
	}
	if r.together && !r.nextTurn(ctx) {
		return
	}
	if !act("POST start round", http.MethodPost, path+"/rounds", map[string]any{
		"round_type": "revision", "surah_id": 1, "from_ayah": 1, "to_ayah": 7, "grading_required": true,
	}) {
		return
	}
	for turn := range state.Entries {
		if !act("POST next student", http.MethodPost, path+"/advance", map[string]any{"expected_version": state.Version}) {
			return
		}
		entry := path + "/entries/" + state.Entries[turn].ID + "/status"
		if !act("PUT start turn", http.MethodPut, entry, map[string]any{
			"status": "reciting", "expected_entry_version": state.Entries[turn].Version,
		}) || !act("PUT grade turn", http.MethodPut, entry, map[string]any{
			"status": "completed", "grade": "good", "expected_entry_version": state.Entries[turn].Version,
		}) {
			return
		}
	}
}

// nextTurn waits for the teacher's next action.
func (r *run) nextTurn(ctx context.Context) bool {
	if r.together {
		now := time.Now()
		return pause(ctx, now.Truncate(turnEvery).Add(turnEvery).Sub(now))
	}
	return pause(ctx, turnEvery)
}

func (r *run) queueAction(ctx context.Context, teacher *phone, people int, name, method, path string, body any, state *queueState) bool {
	started := time.Now()
	if !teacher.call(ctx, name, method, path, body, state) {
		return false
	}
	r.queueEvents.expect(fmt.Sprintf("%s:%d", state.RoundID, state.Version), started, people)
	return true
}

func (r *run) say(ctx context.Context, circle []*phone, sender *phone, n int) {
	var sent struct {
		ID string `json:"id"`
	}
	started := time.Now()
	if sender.call(ctx, "POST chat message", http.MethodPost, sender.circlePath()+"/messages",
		map[string]any{"message_type": "text", "content": "بارك الله فيكم " + strconv.Itoa(n)}, &sent) {
		r.chatEvents.expect(sent.ID, started, len(circle))
	}
}

// sharedAddress puts one whole circle behind one internet address, as in a
// mosque or a home, where the limit per address counts them together. It opens
// the app three times, with a different part of the newest page left to mark.
func (r *run) sharedAddress(ctx context.Context, db *pgx.Conn) error {
	circle := r.phones[0]
	id := circleID(1)
	const opening = " One circle behind one internet address opens the app, the circle, and the chat within 30 seconds: "

	if _, err := db.Exec(ctx, `DELETE FROM message_reads r USING messages m WHERE m.id = r.message_id AND m.circle_id = $1`, id); err != nil {
		return fmt.Errorf("make the chat unread: %w", err)
	}
	for _, p := range circle {
		p.marked.Clear()
	}
	r.openTogether(ctx, circle, "5."+opening+"nobody has read the messages yet")

	if _, err := db.Exec(ctx, `INSERT INTO message_reads (message_id, user_id)
		SELECT m.id, c.user_id FROM (SELECT id, sender_id FROM messages WHERE circle_id = $1 ORDER BY sent_at DESC LIMIT 100) m
		JOIN circle_members c ON c.circle_id = $1 AND c.user_id <> m.sender_id
		ON CONFLICT DO NOTHING`, id); err != nil {
		return fmt.Errorf("make the chat read: %w", err)
	}
	for _, p := range circle {
		p.marked.Clear()
	}
	r.openTogether(ctx, circle, "6."+opening+"all read before, and the app was restarted since")

	rows, err := db.Query(ctx, `SELECT id::text FROM messages WHERE circle_id = $1`, id)
	if err != nil {
		return fmt.Errorf("list the messages: %w", err)
	}
	messages, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return fmt.Errorf("list the messages: %w", err)
	}
	for _, p := range circle {
		for _, message := range messages {
			p.marked.Store(message, true)
		}
	}
	r.openTogether(ctx, circle, "7."+opening+"all marked in this app run")
	return nil
}

func (r *run) openTogether(ctx context.Context, circle []*phone, phase string) {
	ctx, cancel := context.WithCancel(ctx)
	defer func() { cancel(); r.work.Wait() }()
	r.record.setPhase(phase)
	// The limiter counts whole clock minutes; start at the beginning of one.
	pause(ctx, time.Until(time.Now().Truncate(time.Minute).Add(time.Minute+time.Second)))
	var group sync.WaitGroup
	for i, p := range circle {
		p.address = "10.9.9.9"
		p.viewsChat = true
		p.inRoom.Store(false)
		group.Add(1)
		go func() {
			defer group.Done()
			if pause(ctx, 30*time.Second*time.Duration(i)/time.Duration(len(circle))) {
				p.openApp(ctx)
				p.openCircle(ctx)
				p.openChat(ctx)
			}
		}()
	}
	group.Wait()
}
