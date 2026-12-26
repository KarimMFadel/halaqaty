# First load baseline, 2026-12-25

How the API behaves under a small evening peak, measured on a development laptop. **These numbers are rough.
They compare one version with another and show where the work goes. They do not say how many people the real
server can carry.** The plan around them is in
[TESTING_STRATEGY.md](../development/TESTING_STRATEGY.md#performance-tests).

## Verdict

- **Trial (6 people) and launch (50 people in 10 circles): fast enough while the teachers' actions are spread
  out.** No failed request, and every measured time is far inside its target.
- **When several teachers act in the same instant, the whole API stops for about 15 seconds** (problem 2, fixed
  on 2026-12-26).
- **Growth (300 people in 10 circles): everything passes except chat** (fixed on 2026-12-26). For about 15 seconds
  after many people open their chat, new messages arrive up to 16 s late. The target, set for 50 people, is 2 s.
- **The first real problem needs no load at all:** six people behind one internet address are refused by the
  request limit (problem 1, fixed on 2026-12-26, also for 30).

## Update, 2026-12-26

The verdict above and the sections after this one are from before these changes. Same laptop, same profiles.

### After the server fixes

| | Before | After |
|---|---|---|
| Problem 2: all teachers act in the same instant, `launch`, 4 connections, two runs each | 10 queue actions in each run got no answer in 15 s | **All answered**, p95 under 80 ms |
| Sending a chat message in the same runs, p95 | 12.4 s and 13.5 s | **16 ms** and 16 ms |
| Problem 1: refused when a circle opens the app and chat behind one address, `trial` | 3 of 6 people | **0** |
| The same, `launch` | 2 of 5 | **0** |
| The same, `growth` | 28 of 30 | **21 of 30** |

- **Problem 2 is fixed.** Queue actions and the start of a planned session use one connection.
- **Problem 1 is fixed for small circles only.** The limit for one address is now 600 requests a minute, and the
  limit for one person stays 240.

### After the app fixes

Measured with `main` at `6d71359f`. The app now marks a message as read once while it runs, and a read event no
longer loads the messages again. The load tool does the same.

People refused when a whole circle opens the app and its chat within 30 seconds behind one address:

| | 5 people | 6 people | 30 people |
|---|---:|---:|---:|
| Before both fixes | 2 | 3 | 28 |
| After the server fixes only | 0 | 0 | 21 |
| Now, nobody has read the messages yet | 0 | 0 | **20** |
| Now, all read before, then the app was restarted | 0 | 0 | **20** |
| Now, all marked while this app was running | 0 | 0 | **0** |

- **After a normal restart, people meet the second "now" row, not the third.** The app remembers its marks only
  while it runs, so the first opening sends up to 50 again. The third row is someone who comes back to a chat in
  an app that stayed open.
- **So a circle of 30 on one Wi-Fi is still refused.** One person needs about 60 requests, of which up to 50 are
  marks, so about 10 people fit in a minute. Without the marks one person needs 15, and all 30 fit.
- The three "now" results for 30 people were the same in three runs, one of them the slow run described below.
  Those for 5 and 6 people were run once.
- The last row repeats the whole start of the app, which someone whose app stayed open does not need. Their real
  number of requests is lower.

New messages with 300 people (`growth`), p95. The target is 2 s:

| | Chat message reaches each person |
|---|---:|
| Before, two runs | 14.2 s and 13.5 s |
| After the server fixes only | 11.7 s |
| Now, two runs on a quiet laptop | **9.8 s and 9.4 s** |

- **The chat delay is a little shorter but still there.** The phones no longer load the messages about 5,000 times,
  but the 4,820 first marks still wait in line ahead of the new messages.
- The first run gave 17.1 s, and joining took 14.7 s (p95) instead of about 1 s. It is not counted: filling the
  database, before any load, already took 1 min 46 s instead of 44 s, so the laptop was slow. It was then run twice
  more with the same code, and both were normal. What slowed the laptop was not recorded.
- This delay needs many people opening **unread** messages together. The server ignores a repeated mark, so a
  restart alone adds requests but nothing to that line.
- No request failed in normal use. In `launch` and `growth` the other times stayed close to the ones below. A few
  in the single `trial` run were about twice as long, such as the calendar at 24 ms, still far inside the targets.

**Smallest next fix: one request, "read up to here".** It was built the same day; the next section has its numbers.

### After "read up to here"

Opening a chat now sends one request that lists the messages shown, instead of up to 50 requests, and each sender
gets one event for it instead of one for each message. The load tool does the same. `growth` was run twice, `trial`
and `launch` once, on the same laptop.

People refused when a whole circle opens the app and its chat within 30 seconds behind one address:

| | 5 people | 6 people | 30 people |
|---|---:|---:|---:|
| Before all fixes | 2 | 3 | 28 |
| After the app fixes, also after a restart of the app | 0 | 0 | 20 |
| Now, nobody has read the messages yet | 0 | 0 | **0** |
| Now, all read before, then the app was restarted | 0 | 0 | **0** |

New messages with 300 people (`growth`), p95. The target is 2 s:

| | Chat message reaches each person |
|---|---:|
| Before all fixes, two runs | 14.2 s and 13.5 s |
| After the app fixes, two runs | 9.8 s and 9.4 s |
| Now, two runs | **0.22 s and 0.29 s** |

- **Problems 1 and 3 are fixed at these sizes.** No request failed in the four runs.
- One person needs 16 requests to open the app and the chat, so 30 people use 480 of the 600 a minute. About 37
  people fit behind one address. A larger circle in one place, or people who also move around in the app during
  that minute, can still reach the limit.
- The 100 people who opened the chat while joining sent 100 marks instead of 4,820. Joining got faster too: p95 52
  and 86 ms instead of about 1 s.
- A phone with an older version of the app still sends up to 50 marks. This was not measured.

## Setup

| | |
|---|---|
| Code | `main` at `8525ce24`, real API binary, production limits unchanged |
| Computer | Laptop, i7-11800H (16 threads), Docker with 16.6 GB, shared with other work |
| API allowance | 2 processors (`GOMAXPROCS`) and 4 database connections, as on the 2-processor server in ADR-014 |
| Database | PostgreSQL 16 on the same computer, with almost no network delay and **not limited** to a small server. On the real one, the API, database, files, and audio share the same 2 processors |
| Data | 100 circles, 1,040–1,290 people, 10,000 past sessions, 200,000 messages, 94,000–119,000 attendance rows, 104,000–129,000 notifications |
| Stubs | Firebase and LiveKit. Nothing outside the computer received load |
| Runs | About 3 minutes each. Each profile was repeated and agreed, and the memory and processor rows below are from the repeats: chat in `growth` was 13.5 s the second time |

Assumptions: every session starts at once; one third of the people open the chat, each loading 50
messages; one queue action every 6 seconds and one chat message every 10 seconds in each circle, which is
faster than real recitation.

## Results

Milliseconds, median / p95. Delivery is timed from the sender's request, which is stricter than the specs.
The 10 s for a restart is our own working target; no spec sets one.

| | Target (p95) | Trial, 6 people | Launch, 50 | Growth, 300 |
|---|---:|---:|---:|---:|
| Open the app, slowest call (`GET calendar`) | | 9 / 12 | 5 / 10 | 4 / 6 |
| Start a session | | 26 / 26 | 50 / 57 | 65 / 81 |
| Join a session | | 15 / 23 | 24 / 33 | 514 / 1,040 |
| Queue change reaches each person | 500 | 73 / 121 | 62 / 113 | 68 / 107 |
| Chat message reaches each person | 2,000 | 88 / 123 | 39 / 115 | 129 / **14,210** |
| Load chat messages, while live | 2,000 | 6 / 17 | 6 / 7 | 6 / 8 |
| Session back after a restart | 10,000 | 1,130 / 1,132 | 1,530 / 1,555 | 3,578 / 3,622 |
| Failed requests, normal use | | 0 | 0 | 0 |
| Open WebSockets | | 18 | 150 | 900 |
| API memory while live | | 43 MiB | 63 MiB | 134 MiB |
| API processor time in the first 95 s | | 14 s | 20 s | 47 s |
| Database connections busy, average of 4 | | 0.25 | 0.32 | 0.96 |

The API came back 0.2 s after it was stopped. At no moment were more than the 4 connections busy, but all 4
were at the peaks, which is where the join times in `growth` come from.

Extra runs of `launch`:

- **Server down for 10 s:** chat and notifications came back by themselves; all 50 people lost the session
  screen's live connection until they tap to retry (problem 5).
- **One tenth of the history:** same response times, but attendance row updates fell from 140,976 to 27,856
  (problem 4).
- **All teachers act in the same instant:** run twice with 4 connections, and queue actions got no answer in 15 s
  both times. With 20 connections, no failures (problem 2).

### Where the database time goes

From sampling the running queries every 20 ms, because the exact tool (`pg_stat_statements`) needs a restart
of a database that others were using.

| Query | Trial | Launch | Growth |
|---|---:|---:|---:|
| Recheck attendance of old sessions (`UPDATE session_attendance`) | 40% | 25% | 11% |
| Commits | 26% | 23% | 11% |
| Mark the person as active, on every request (`UPDATE user_sessions`) | 2% | 12% | 25% |
| Is this circle archived and is this person a member | 1% | 4% | 11% |
| Who has read a message | <1% | 3% | 8% |

## Problems found

As found on 2026-12-25, ordered by who meets them first. Problems 1, 2, and 3 are fixed and problem 6 partly;
see the update above.

1. **A circle in one place is refused** (fixed for up to 30 people). The limit is 120 requests a minute for each internet address. Every
   time a chat opens, the app sends one "read" request for each loaded message from someone else, up to 50,
   **even those already read**
   ([group_chat_controller.dart](../../../mobile/lib/features/chat/application/group_chat_controller.dart),
   `open`). Two or three people use up the limit for everyone behind the same Wi-Fi, every time. When a whole
   circle opened the app and its chat within 30 seconds, HTTP 429 stopped 3 of 6 people in `trial`, 2 of 5 in
   `launch`, and 28 of 30 in `growth` before they saw anything. Mobile networks that share one address between customers can do the same.
2. **Queue actions can block the whole API** (fixed). A queue action holds one database connection and, before it
   finishes, asks for a second one, for example in `EntryQueueID`
   ([queue_repository.go](../../../backend/internal/queue/queue_repository.go)). With 4 connections, 4 actions in
   the same instant hold all of them and wait for each other. Nobody gets a connection, so chat and everything
   else waits too, until the phones give up after 15 s. More connections (`pool_max_conns=20` in the API's own
   database address, not the one it shares with `migrate`, which would refuse to start) make it much rarer but do not remove it. The fix is to read through the connection the action already holds;
   the helper `queryRow` in the same file does that. The chance is small with one circle and grows with each
   circle that is live at the same time.
3. **Chat falls behind after many people open it** (fixed). One loop sends chat events one at a time, oldest first,
   for the whole server ([outbox.go](../../../backend/internal/chat/outbox.go)). In `growth`, people
   sent 4,820 read receipts while joining, and about 3,500 were still waiting ahead of the first new messages.
   Not sending what is already read, or one request that marks a whole chat as read, would remove most of this
   and of problem 1. Queue changes have their own loop and were not affected.
4. **The server rechecks old sessions forever.** Every 30 seconds a recovery job goes through up to 2,500
   ended sessions and rewrites their attendance rows, though nothing changed
   ([reconciler.go](../../../backend/internal/sessions/reconciler.go)). With 6 people it made 132,480 row
   updates in about 3 minutes and was the largest use of the database. It is harmless in the trial, which has
   no history, and grows up to that cap.
5. **A restart longer than about 7 seconds ends the live connection.** The session screen tries again after 1,
   2, and 4 seconds and then waits for a tap. All phones also retry in the same second, because the delays
   have no random part.
6. **One event makes everyone reload** (fixed for read receipts). Each queue change makes every phone in the room request the whole
   queue, and each read receipt makes the sender request the messages again (in `growth`, about
   10 loads for each new message, on top of those from the waiting receipts).

Large tables are read by index, except `sessions`, which was read in full about 500 times in a run (10,000
rows each). The full reads of `message_reads` in the raw output come partly from the test: the table was empty
when PostgreSQL last measured it.

## Repeat it

Needs Docker, the `halaqaty-postgres` container, and a local `halaqaty/api` image to run in (`LOAD_IMAGE`).

```bash
cd backend
make load-baseline                                              # trial
make load-baseline LOAD_PROFILE=launch
make load-baseline LOAD_PROFILE=growth
make load-baseline LOAD_PROFILE=launch LOAD_FLAGS="-outage 10s"
make load-baseline LOAD_PROFILE=launch LOAD_FLAGS="-circles 10"
make load-baseline LOAD_PROFILE=launch LOAD_FLAGS="-circles 10 -together"           # add -pool 20 to compare
```

Run one at a time with nothing heavy beside it, and compare only runs from the same computer. The tool prints
the full tables. It creates a database named `halaqaty_load_…` and drops it at the end, also after Ctrl+C; if it
is killed, drop that one by hand.

It has no setting for the address of an API: it starts its own, on a database it created, and refuses a
database address outside the same computer. It cannot tell what is behind a tunnel, or that this computer is
the production server, so do not run it through a tunnel or beside a database people use.

## Not measured

Live audio, file uploads, push delivery to Google, a slow mobile network, more than 10 live sessions, and any
real server.
