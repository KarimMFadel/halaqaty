# Architecture, API, cache and deployment review, 2026-12-25

Karim asked: should we review the API and the project's structure, is a layer missing, and do we need a cache? This is a review of the code at `065bb0a6`. It changes no code and no approved decision.

Each claim has a label:

- **Measured**: run on seeded data or in a small local test.
- **Read**: seen in the code or in a document, not run.
- **Assumed**: a judgement or an estimate.

## The answer

**We do not need a server cache now.** Pages are usually answered in 3 to 50 milliseconds with a year of data for 2,000 people, one request at a time on a fast computer. The slowest first call took 309. Our target for progress pages is 500. The app does not ask the server on a timer. PostgreSQL already keeps the data it uses often in memory. The "no Redis" decision still holds.

**A cache would not fix what is slow or risky today.** The real costs are in four places, and none of them is a repeated read:

1. The app sends too many small **writes** when a chat opens.
2. Background jobs **repeat finished work** every 30 seconds.
3. Some commands hold one database connection and wait for a second.
4. The app keeps some data **too long**. One of these, an old sign-in token, signs people out.

**No layer is missing on the server.** The app misses one small shared part: a single place that adds a fresh sign-in token to every request.

**The API is in good shape.** The contract and the routes match, and errors have one form. The gaps are the limit for people behind one address, a few actions that can happen twice, and old app versions after an update.

**The deployment guide is detailed but has holes.** Nobody is told when the server fails, and chat files have no copy outside the server.

**Before the trial:** eight small items (section 8). None needs a new table or a new service on our server.

## 1. The cache

### What PostgreSQL already does

PostgreSQL keeps recently used data in the server's memory, and so does the operating system. A page that was read a moment ago comes from memory, not from the disk. The data of 50 people is about 60 MB a year (assumed, from measured row sizes), so all of it fits in memory. A second cache in front would mostly copy one memory into another, and would add a new problem: old answers.

### The hot reads

Measured on a database we made and then dropped: 2,000 people, 200 circles, 31,201 sessions, 531,000 recitations, 520,000 messages. The reader is a heavy user, in 10 circles with 1,137 recitations. Times are for the server and the database, one request at a time, with data already in memory. The Firebase check and the phone's network are not included. The computer has 16 cores, so a small server will be slower.

| Read | When the app asks | Database statements | Time (ms) | Cheapest useful step |
|---|---|---|---|---|
| Sign-in check (person, session, last-seen time) | every request | 3, one is a write | part of every row below | Write the last-seen time at most once a minute. Never cache the check |
| Circles list | Home, Circles, Chats | 4 | 3 | none |
| Circle, members | each opening of a circle page (since 2026-12-26) | 5, 6 | 4, 5 | none. It must be fresh (finding 9) |
| Calendar month | Home, Calendar | 21 | 35 | One schedule query for all circles, when it grows |
| My progress, statistics, divisions | progress page | 8, 7, 7 | 18, 20, 15 | none |
| Circle progress (teacher) | teacher's progress page | 8 | 49 | One database setting (`random_page_cost`), when it grows |
| Chat page of 50 | every chat open | 28 | 20 | Load read marks and replies in one query, when it grows |
| Pinned messages | every chat open | 7 | 5 | none |
| Direct chat page of 50 | every open | 30 | 24 | same as chat |
| Notices with the unread count | start, resume, new notice | 7 | 5 | none |
| Live queue (student, teacher) | every queue change | 14, 16 | 9, 10 | none. It must be live |
| Session participants | joining, reconnecting | 6 | 5 | none |
| Sessions of a circle | every circle page | 5 | 6 | Add paging (finding 14) |
| Quran divisions | once per app run | 4 | 4 | none |

Two notes. The first five calls for circle progress on each new connection took about 110 ms, and up to 309 ms for the very first. With recitations that span many Surahs, "my progress" rose to 47 ms. Both are inside the 500 ms target of [ADR-029](../architecture/adr/ADR-029-student-progress-access-and-history.md) and [ADR-033](../architecture/adr/ADR-033-recitation-range-across-surahs.md).

There is no separate unread count for chats; the count comes with the notices. We found no missing index behind these reads.

### With many people at once

The load session measured this separately, on a laptop with the API limited to 2 processors and 4 database connections, with 10,000 past sessions and 200,000 messages (`LOAD-BASELINE-2026-12-25.md`, [pull request 123](https://github.com/KarimMFadel/halaqaty/pull/123)). The numbers are rough and do not say what a real server can carry.

| | 6 people | 50 people | 300 people |
|---|---|---|---|
| Calendar, the slowest call when the app opens, 95 of 100 within | 12 ms | 10 ms | 6 ms |
| A queue change reaches each person (target 500 ms) | 121 ms | 113 ms | 107 ms |
| A chat message reaches each person (target 2 s) | 0.1 s | 0.1 s | **14.2 s** |
| Database connections busy, average of 4 | 0.25 | 0.32 | 0.96 |

These are the numbers of 2026-12-25; the chat time is about 10 s since the fixes of 2026-12-26.

In these runs the circles acted at slightly different moments. When all teachers of the 50 people acted at the same instant, the API froze (finding 6).

Reads stay fast at 300 people, so this also gives no reason for a cache. The chat delay comes from the read marks of finding 2: they wait in one line ahead of the new messages (fixed since; see finding 2). The largest database work was the repeated attendance job (finding 7), and at 300 people the last-seen time (finding 14, 25% of the work seen). Both are writes.

### The options, cheapest first

| Option | Verdict now |
|---|---|
| Better query or index | Enough for every read above |
| One query instead of many | Useful for chat and calendar when they grow |
| `ETag`, a mark that lets the server answer "nothing changed" | Saves mobile data, not database work: the server must still read to know. No need shown |
| Keep data in the app | Useful for a few things that rarely change (next part) |
| Small cache in the server's memory | No read needs it. Wrong answers after a change are a real risk |
| Redis | A new service to run, secure, watch and update, for no measured gain |

### What may never be old

Permissions and roles, membership, blocks, closed accounts, sign-in sessions, the app staff mark, and the live queue. [ADR-004](../architecture/adr/ADR-004-auth-boundary.md) already says that a role change acts at once. These are also the cheapest reads we have, so caching them would add risk and save nothing.

### What is stable enough to keep

Karim agreed that circles need no cache and asked what else is stable. Most of the best candidates are already kept.

| Data | How often it changes | Where it should live | How it is refreshed | Gain | Size |
|---|---|---|---|---|---|
| Surah names, countries, terms and privacy text, fonts, logo | With a release | **Already inside the app** | App update | Done | none |
| Firebase's public keys | Rarely | **Already in the server's memory**, by Firebase's library | By the library | Done | none |
| Server settings | With a release | **Already in the server's memory** | Restart | Done | none |
| Quran divisions (46 KB) | Never in practice | Already in the app's memory for one run. Could be saved on the phone | A version number in the app | One 46 KB download per app run | small |
| Chat pictures and PDFs | The content never changes, but a message can be deleted | The phone's private storage, named by the message ID | Removed when the message is deleted, access ends, or the person signs out | **The only clear gain for people**: each time the chat loads, the same picture gets a new link, so the phone downloads it again | medium, and needs a privacy decision |
| My own profile basics | Rarely | The phone | On every start with a connection | The name shows after a start without internet | small |
| Notification settings | Rarely | Leave as it is | - | 4 ms, seldom read | none |
| Website pages (not online yet) | With a release | The browser and the web host, by normal HTTP headers | A new file name or a short lifetime | Faster page | small, part of publishing |
| Pictures of people | - | - | - | The app has none today | none |

**Is a large cycle needed? No.** The steps, each on its own:

1. **Now: no cache.** Pictures are the only case the trial may notice: today each read mark makes the sender's chat load again, with its pictures. Finding 2 removes most of that without a cache.
2. **First step that is worth it: chat pictures and PDFs on the phone.** Do it when people complain about mobile data or slow pictures. Agree the privacy rule first, because a file on the phone can outlive the message for a while.
3. Later, together with an "open without internet" feature if Karim wants one: divisions and profile basics.

### When to look at a cache again

The number of users alone is not a trigger. Ask again when **one** of these is true:

1. **Time.** One read takes more than 500 ms for 1 in 20 requests, for a week, after its query and indexes were improved. The server log has the time of each request. It must be kept first (the audit log row in section 6).
2. **Load.** The database uses more than 60% of the processor at busy hours, and reads that may be a little old cause most of it. PostgreSQL's own statement statistics (`pg_stat_statements`) must be switched on to see which reads.
3. **A second API copy.** [ADR-037](../architecture/adr/ADR-037-single-api-instance-in-memory-state.md) then requires shared storage for tickets and limits, and live events need it too. That is shared state, not a cache. PostgreSQL may be enough; decide it in that ADR.

## 2. API limits

All limits below were read in the code. The behaviour was measured through the real router with the default numbers, unless marked.

| Limit | Number | Counted by | Covers |
|---|---|---|---|
| Address limit | 120 a minute (600 since 2026-12-26) | IP address | Every request, also `/health`, sign-in and LiveKit's own calls |
| Person limit | 240 a minute | Account, all devices together | Every signed-in request. Not sign-up, sign-in, restore, or deletion of a closed account, which have only the address limit |
| Chat sending | 30 a minute | Person and circle, or person and other person | Sending only |
| Uploads | 10 in an hour | Person | Voice, picture, PDF. Counted in the database |
| "Asked to speak" | one in 15 seconds | Participant | Live room |
| Live connections | 3 open | Person | WebSocket |
| Live messages | 30 a minute | Connection, pings included | WebSocket |
| Live message size | 64 KB | Message | WebSocket |
| Request size | 1 MB; uploads 21 MB (voice 20, PDF 10, picture 5) | Request | All |
| Text message | 4,000 characters | Message | Chat |

**What happens in practice**

- **Many requests in the same second.** There is no limit per second. Request 121 in a minute is refused. Because the count starts again on each full minute, 240 requests passed within two seconds around that moment. This is acceptable: the refused ones cost no database work.
- **A whole circle on one Wi-Fi, or behind one mobile-carrier address.** They share 120. App start and Home cost about 8 to 10 requests, so about 12 phones starting in one minute reach it (read). When the address limit is reached, **everyone** behind it is refused. One full chat costs about 55, so two or three chat opens are enough, even by one person (finding 2).
- **A person over 240.** Only that person is refused. But 120 is lower than 240, so a person on one address never reaches the second limit.
- **Retries from the app.** Only chat text is repeated by itself: after 1, 2 and 4 seconds. A repeat counts against the 30. The server sends no "try again after" time, so the app stops after about 7 seconds and offers a manual retry, although the limit can last up to a minute (read).
- **What the person sees on 429.** Mostly "Too many attempts. Wait a little, then try again" in their language. A refused read mark shows nothing and is sent again later (since 2026-12-26; before, it hid a direct chat).
- **A restart** sets the counters back to zero, except uploads. **A second API copy** would give each person double the limit; ADR-037 forbids it for now. **Behind a proxy** the server must know how many proxies it has. The deployment guide sets 2, which matches Cloudflare and nginx. If the setting is forgotten, all users share one 120.
- **LiveKit's own calls** come from one inside address and share one 120. A session of 30 people makes many calls when it starts, so two large sessions can reach it. LiveKit tries again a few times (read in its library, not in the exact server version), and a repair job notices departures within about 90 seconds.
- **Fourth live connection:** refused with 429, after silent old ones are dropped. **Message 31:** refused, and the connection stays. **A message above 64 KB:** the connection closes.

**Two identical writes at the same moment** (measured, five pairs each)

| Action | Result |
|---|---|
| Group message or direct message with the same key, schedule with the same key | One row. Good |
| Queue "next" twice | One step. Good |
| Joining with a code twice | One membership; the second gets 409. Good |
| **Creating a circle twice** | **Two circles** |
| **Starting an unplanned session twice** | **Two sessions** |
| Direct message with two different keys | Two messages. The app makes a new key for each press |

The rows in bold and the last one were fixed on 2026-12-31 (finding 11).

**Proposal.** Raise the address limit to 600 and keep 240 per person. The setting exists (`AUTH_RATE_LIMIT_IP_PER_MIN`), but the server setup in the guide does not pass it to the API, so it must be added there too. The address limit then stops floods, and the person limit does its job. This does not open sign-up to abuse: it still needs a valid Firebase sign-in, and the constitution asks for both limits without a number. Give LiveKit's calls their own higher limit; do not remove it, because the path is public. Send the "try again after" time with 429.

**Status 2026-12-26:** the default is now 600, so the guide does not need to pass it. A separate limit for LiveKit and the "try again after" time are not done. Two effects to remember: sign-in has only the address limit, so one address can now sign in 600 times a minute; and the old 4-symbol invite codes, still accepted, can be guessed faster. Refresh any such code before launch.

The load session tried the old limit of 120 with a whole circle opening the app and chat within 30 seconds behind one address (*measured*): 3 of 6 people were refused in the trial size, and 28 of 30 in the large one.

## 3. Findings, by harm

Size: **S** is hours, **M** is a few days of normal work with tests.

### Fix before the trial

**1. The app can sign a person out after about an hour. S.**
[`circle_detail_controller.dart:24`](../../../mobile/lib/features/circles/application/circle_detail_controller.dart) reads the sign-in token once and keeps it. Firebase tokens last one hour. After that, anything on the circle pages that asks the server sends the old token, gets 401, and signs the person out: a circle not opened before, a list opened for the first time, a reload, or an action such as editing. A page already loaded sends nothing. A teacher who manages a circle after a long session is the likely victim. *Measured* with the app's real code in a temporary test: after the token was renewed, the second request still carried the old one and sign-out ran once. The one-hour wait on a phone was not run.
Fix: read the token for each request, as the progress pages already do. **Do this before finding 9**, which makes these pages ask more often.
**Fixed on 2026-12-26.** Every circle request now reads its own token, and a real 401 still signs out. We checked every other place that reads a token. One more kept it: an open chat asked for each reconnect with its first token, so after an hour a dropped chat stayed without new messages until it was opened again. That is fixed too.

**2. Opening a chat sends up to 50 writes, every time. S now, M later.**
[`group_chat_controller.dart:182`](../../../mobile/lib/features/chat/application/group_chat_controller.dart) sends one "read" request for each message from others, also when it was already read. [`direct_chat_controller.dart:95`](../../../mobile/lib/features/chat/application/direct_chat_controller.dart) does the same, and one failure there hides the conversation. *Read.* No cache helps, because these are writes.
The worst part is on the other side: each first "read" makes the sender's open chat load all 50 messages again (`ChatMessageReadEvent`, `group_chat_controller.dart:635`). Five students who each open 50 new messages can make a teacher's phone load its chat up to 250 times, more than the teacher's own limit of 240.
Fix now: on a read event, only update the read mark, without a reload. The app already stores who read it ([`chat_presence_controller.dart:117`](../../../mobile/lib/features/chat/application/chat_presence_controller.dart)), but the icon on the message comes from the reload, so the event must also set that message to "read", in group and direct chats. Do not mark the same message twice in one app run, do not let a failed mark hide the chat, and raise the address limit (section 2). Before launch: one request, "read up to here". It also removes most of the 14-second chat delay seen with 300 people. Keep the old route for old apps.
**Small part fixed on 2026-12-26**, in group and direct chats: a read event causes no reload, a message is marked once in an app run, and a failed mark is sent again later without disturbing the chat. In group chat the icon already followed the stored readers, so only the direct chat needed the change to its icon. A direct chat now also catches up after a reconnect. One short gap stays: a read that arrives in the moment between loading the page and the live connection shows after the next reconnect or opening. The first opening after each app start still sends up to 50 marks, also for messages read before: "read up to here" remains.
**Measured after both fixes** ([numbers](LOAD-BASELINE-2026-12-25.md#after-the-app-fixes)): circles of 5 and 6 people behind one address are never refused, but 20 of 30 people still are (28 before). With 300 people a chat message still takes about 10 s to reach everyone (14 s before; target 2 s). "Read up to here" is the smallest fix for both, if it also sends one event instead of 50.
**The rest fixed on 2026-12-26** ([numbers](LOAD-BASELINE-2026-12-25.md#after-read-up-to-here)): opening a chat sends one request with the messages it shows, and each sender gets one event for it. None of 30 people behind one address is refused, and with 300 people a chat message reaches everyone in about 0.3 s. The old route stays for old apps.

**3. Nobody is told when the server is broken. S.**
**Status 2026-12-26: the code part is done.** `/health` asks the database for at most 2 seconds and answers 503 when it cannot use it. Nothing restarts the API because of it. The script waits until there is a server.
`/health` always answers 200 ([`router.go:200`](../../../backend/internal/api/router.go)), so the planned uptime check stays green when the database is down. The alerts in the deployment guide belong to a later phase. *Read.*
Fix: `/health` also asks the database, with a short limit. One small script on the server checks the disk, the age of the last backup and the overdue counters, and reports to an outside service only when all is well. Silence then means a problem.

**4. Nothing limits the log files. S.**
The documented server setup has no log size limit, no swap and no memory limits for its services. A full disk stops PostgreSQL. *Read.*
Fix: a log size limit and swap in the deployment guide.

**5. The number of database connections and the time limits are defaults. S.**
The API keeps a small set of open connections to the database, the "pool". [`main.go:88`](../../../backend/cmd/api/main.go) sets no pool size, so a small server gets 4 connections. The database has no time limit for a statement, a lock, or a forgotten transaction (all are 0, *measured* on the local container, and not set in the guide). With finding 6, four connections are too few.
Fix: give the API **its own** database address, with a pool of 20 and the three time limits. No code is needed. Do not put them in the address that migrations share, because the migration tool passes the pool setting to PostgreSQL, which refuses it. Do not put the time limits on the shared database user, because they could stop a long migration half way. Keep the limit for a forgotten transaction above 15 seconds.

### Fix before launch

**6. Queue commands need two connections at once. S.**
**Status 2026-12-26: fixed.** All queue commands and the planned start finish on a pool of one connection (tested), and the load run with all teachers at once has no failure with 4 ([numbers](LOAD-BASELINE-2026-12-25.md#update-2026-12-26)). A search of every package, with a temporary detector while all database tests ran and by reading, found one more place: the session repair job holds a connection while it reads the session again and saves attendance. At most two run at once, so it cannot stop the API with the smallest pool of 4. It is unchanged, because one connection would change what is saved together. **Never set the pool below 4.**
A queue command starts a group of changes (a "transaction") on one connection, then asks for another ([`queue_repository.go:869, 890, 919, 989`](../../../backend/internal/queue/queue_repository.go)). Starting a planned session does the same ([`session_service.go:259`](../../../backend/internal/sessions/session_service.go)). *Measured:* with 4 connections, commands that start at the same instant can wait for each other until the 15-second limit, and other requests wait with them. With starts spread over 50 ms it never happened in 30 tries, and with 20 connections it did not happen in 30. The load session then saw it with the real program: 50 people in 10 circles, with all teachers acting at the same instant. With 4 connections, 10 queue commands got no answer within 15 seconds in each of two runs, and sending a chat message took up to about 13 seconds (95 of 100 within). With 20 connections nothing failed, and queue commands took about 30 ms. So it needs an unlucky moment, but it can stop the whole API. The trial has one teacher, so the larger pool of finding 5 is enough there; the fix must come before launch.
Fix: use the helper that already exists in the same file (`queryRow`), so that the read uses the open transaction. A larger pool only moves the limit.

**7. A background job repeats every finished session for ever. S to M.**
**Status 2026-12-31: fixed.** All ended sessions are visited once after each start; after that only those that ended lately, whose attendance is not final, or whose room could not be closed yet ([ADR-017](../architecture/adr/ADR-017-session-recovery-and-reconciliation.md)). *Measured* on a development laptop with 250 ended sessions of 24 students: each run was 8,513 statements in 9 to 13 seconds. Now the first run after a start is 1,003 statements in 1.1 to 1.5 seconds, and each later run is 3 statements in under 10 ms. With 30,000 ended sessions the listing takes 0.3 to 0.4 seconds, because no index fits it; add one if the history grows beyond that.
[`session_queries.go:92`](../../../backend/internal/sessions/session_queries.go) selects all ended sessions, and [`reconciler.go:254`](../../../backend/internal/sessions/reconciler.go) writes their attendance again. *Measured:* 2,500 ended sessions took 54 seconds and 84,000 statements, and the next run did it all again. It runs every 30 seconds. Five circles would reach about 780 sessions in a year, or about 17 seconds of work in every 30 (assumed). In the trial it is small. [ADR-017](../architecture/adr/ADR-017-session-recovery-and-reconciliation.md) allows 25 sessions per state in each run; the code goes up to 2,500.
Fix: select only sessions that ended recently or whose attendance is not final, **and** make one full pass after each start and keep trying any room whose closing failed. The same job closes the live sound room of an ended session when the first try failed, so a long outage must not leave a room open.

**8. A second job checks every chat file every 30 seconds. S.**
**Status 2026-12-31: fixed.** The first pass runs beside the server, and all files are checked once a day; every 30 seconds only messages sent or deleted in the last hour and failed ones ([ADR-021](../architecture/adr/ADR-021-chat-persistence-media-and-delivery.md)). *Measured* with 2,500 old files and a stand-in file store that answers at once: each run was 2,526 statements and 2,500 file store calls in 2.7 to 3.5 seconds. Now that is about the cost of the daily pass, and a 30-second run is 1 statement and no file store call in under 5 ms. With 527,500 messages, 27,500 of them with a file, the listing takes about 35 ms.
[`media_reconciler.go:55`](../../../backend/internal/chat/media_reconciler.go) walks all media messages and asks the file store about each. *Measured:* 17.5 seconds for 25,000 messages, for the database part alone. One full run also happens before the server starts to answer ([`main.go:593`](../../../backend/cmd/api/main.go)), so each restart gets slower as files grow.
Fix: run the first pass in the background; check recent messages often and all of them once a day.

**9. Circle and home pages can show old data. S. The circle part belongs before the trial.**
Circle details and members load once and then stay until the app restarts, unless the person changes something. Home's next session follows the month last opened in Calendar and does not look into the next month. *Read* ([`circle_detail_controller.dart:47`](../../../mobile/lib/features/circles/application/circle_detail_controller.dart), `home_screen.dart:33`, since replaced). This is the harm an unplanned cache does. In the trial, a teacher whose five students have just joined can still see the old list.
Fix: load again when the page opens. Home asks for its own next session.
**Circle part fixed on 2026-12-26:** the details, members, management, archive and join request pages load what they show again when they open. The old data stays until the new data arrives, and also if the reload fails, but not when the server says the person may no longer see the circle. **Home part fixed with F-024 (2027-01-01):** Home asks for its own next session, up to 60 days ahead, whatever Calendar shows.

**10. Installed old apps can get stuck after a server update. M, in small pieces. Before the first store release.**
*Read.* After the next change of the terms, an old app cannot sign up new people. An unknown excuse status, role or message type makes the old app fail; one new excuse status would break the whole calendar month. There is no "please update" page. The path has a version (`/api/v1`), and unknown extra fields are ignored by the app, which is good. The server refuses unknown fields in a request ([`json.go`](../../../backend/internal/platform/http/json.go)), so removing an accepted field breaks old apps.
Fix: an update page, an "unknown" value in the app's lists, and a written rule: never remove a field that was accepted.
**Fixed on 2026-12-31.** The server can name the oldest app build that still works, and an older app shows an "Update the app" page; by default none is stopped. Both apps show a value they do not know as "Unknown", and an unknown role gives no rights. The rule is in the [contracts README](../../contracts/README.md#old-versions-of-the-app).

**11. Some actions can happen twice or lose something. S each.**
A circle, an unplanned session and a direct message can be created twice (section 2). A failed reply in chat is sent again as a normal message, without what it replied to ([`pending_message_store.dart`](../../../mobile/lib/features/chat/data/pending_message_store.dart), *read*).
Fix: the app keeps one key per action until it has an answer, and the server respects it for circles and sessions, using the way schedules already work. Store what the reply was for. If this needs a table or column, it needs an ADR.
**Fixed on 2026-12-31.** The server respects the key for circles and unplanned sessions, in the table schedules already use ([ADR-048](../architecture/adr/ADR-048-repeat-safe-create-requests.md)). The mobile app and the web app keep one key per action until an answer arrives, and a failed reply stays a reply.

**12. Some tables only grow. S to M.**
*Read:* nothing deletes delivered events, queue receipts or ended sign-in sessions. *Measured:* the first two were 41% of the test database. They do not slow the app. The notice cleaner removes at most 12,000 rows a day; about 520 group messages a day in circles of 23 would create more than that (assumed rate).
Fix: one job that deletes old rows in groups, and a cleaner that continues until it is done.

**13. The time limits contradict each other. S.**
The server cuts every answer at 15 seconds ([`main.go:481-482`](../../../backend/cmd/api/main.go)), but uploads are meant to have 60, and the "request timeout" error is also sent at 15. *Measured* in a scaled test: the person gets a dropped connection instead of our error, and work on an upload longer than 15 seconds is lost. nginx should hide most slow uploads (assumed).
Fix: the server's limit a little above the request limit, and a longer one for uploads.
**Fixed on 2026-12-31.** Each request sets the limits of its own connection, 5 seconds above its request limit. Both apps treat the error as a lost answer, because the work may have finished ([`DEPLOYMENT.md`](../deployment/DEPLOYMENT.md), section 7.5).

### When it grows

**14. Smaller costs.** Each is fine today.

- The session list of a circle has no paging, although the contract promises it: 51 KB after a year (*measured*, [`session_queries.go:33`](../../../backend/internal/sessions/session_queries.go)). S. Old apps never ask for a second page, so keep a large default.
- Group messages reach people one by one: 50 to 60 ms for 20 students, so about 15 to 20 messages a second for the whole app (*measured*). M.
- The last-seen time is written on every request, and an index that no query uses makes each write dearer (*measured*: 0 of 864 were the cheap kind). S. If it is written once a minute, the code must not read "nothing updated" as "no session", as it does today, or it would sign people out.
- Chat pages ask per message (28 statements). Bounded by the page size. M.
- File store and LiveKit calls run inside open transactions ([`moderation_service.go:53, 115`](../../../backend/internal/chat/moderation_service.go), [`session_repository.go:378`](../../../backend/internal/sessions/session_repository.go)). They have time limits. Watch.
- Every queue change makes each phone in the room load the queue again. About 90 requests per turn for 30 phones. Watch.

## 4. The structure

**The server: no layer is missing.**

- *Measured* with a script: no circular imports. Sign-in and shared code are at the bottom; the entry point is on top.
- Most packages keep handler, service, repository. Progress, notifications and moderation skip a step. That fits their size.
- `main.go` connects packages with 48 "set" calls after creation. This avoids circles between packages. A forgotten call would silently switch a feature off. Watch only.
- [ADR-001](../architecture/adr/ADR-001-modular-monolith.md) says no package reads another package's table. In practice many do, mostly to check membership in the same query, and account erasure writes to 12 tables in one transaction. The code is right: separate calls would add queries and lose the single transaction. **The ADR text should change.** The real risk is a new table with personal data that erasure forgets.
- The largest files are `rbac/service.go` (1,498 lines) and `queue_repository.go` (1,409). They are long, but each is about one subject. Split the first when it is next changed.
- Three packages have their own event sender with different rules. Do not merge them.

**The app: one shared part is missing.** All features share one HTTP client, but about 20 places repeat "get the token, add the session, sign out on 401". Finding 1 comes from that. One shared step in the HTTP client (an "interceptor"), adopted feature by feature, prevents the next one. M in total, S for each feature.

**Without internet** the app shows errors with a retry. It keeps only the session, the language and unsent chat text. That is an honest state, not a defect. Opening pages offline would be a new feature.

**The contract.** *Measured:* 138 routes against 137 operations. The three extra routes are technical, and the two extra operations are marked as not built. All 32 live-event names match. Small gaps: creating a circle can answer 409, which is not documented, and 24 operations do not mention 429.

## 5. One server

**What a restart loses:** live connections, connection tickets, and limit counters. Nothing saved is lost. Chat and notices reconnect by themselves. The live room tries again after 1, 2 and 4 seconds and then waits for a tap, so after an outage of 10 seconds all 50 test people had to tap (*measured* by the load session). Fix before launch: keep trying, with a small random delay so that phones do not all return in the same second. S. **Done on 2026-12-31** in the mobile app: it keeps trying with waits of at most 30 seconds and a random part (OQ-052).

**What stops us running two copies:** tickets, limits, and the list of connected phones live in one process. An event picked up by one copy would reach only the phones connected to that copy. ADR-037 says "one copy" but does not mention this last point; it should. Sending each phone always to the same copy does not solve it.

**What is missing:** see findings 3 to 5 and the next section. Timing per page can be read from the log. `/metrics` has no response times per page and no pool numbers. That is enough for the trial.

The app sends no crash reports. [The task tracker](../../management/product/TASK_TRACKER.md) already lists this as open (step 5). Without them, we hear of a crash only if the tester tells us.

## 6. The deployment documents

There is no server yet, so this compares documents and code. The server choice is open; nothing here depends on it. **WRONG** means the text contradicts the code or another document. "Guide" is [DEPLOYMENT.md](../deployment/DEPLOYMENT.md), with line numbers of today.

| Subject | Verdict | Proposed edit | When |
|---|---|---|---|
| Uptime and alerts (707, 782) | MISSING | The health check and the script of finding 3 | trial |
| Address limit and the API's own database address (section 6) | MISSING | The limit is done in the code (600). Separate the API's address from the migrations' (finding 5) | trial |
| Logs, swap, memory (section 6) | MISSING | Log size limit, swap | trial |
| Settings file `.env` | MISSING | It is in no backup. Keep a copy in a password manager. `CLOSED_EMAIL_KEY` cannot be replaced without losing its purpose | trial |
| Cloudflare "Bot Fight Mode ON" (1224) | WRONG | OFF. It can ask a phone app to prove it is a browser, which it cannot | trial |
| Restore test | MISSING | The steps are good but were never run for real. Do one restore on the new server and write down the date and time taken | trial |
| Networks that allow only port 443 | MISSING | The guide opens 7881 and 7882 for sound and has no TURN relay. On such a network people enter the room and hear nothing. [ADR-008](../architecture/adr/ADR-008-webrtc-solution.md) counts on TURN. Write it down now; add TURN only if the trial shows a need | trial (text) |
| Chat files (1022, 1033) | WRONG | "Daily snapshots" have no setup step, and the backup script copies only the database. A lost disk loses every voice note, picture and PDF. Add a nightly copy, with the same erasure periods | launch, or trial if its files matter (section 9) |
| Audit log (824) | WRONG | It lives only in the container's log and goes when the container is replaced. A restore needs it to repeat staff closures. Send logs to the host and archive them daily | launch |
| Files after a restore | MISSING | Files newer than the restored database have no row, so erasure never finds them. Add one restore step that removes them | launch |
| "Only the last hour can be lost" (1194) | WRONG | True for deletion requests only. The database can lose up to 24 hours. Files lose everything today | launch (text) |
| Metrics, tracing, dashboards (7.5, 7.6) | OUTDATED | Mark as not built. Images `minio/mc` and `certbot` should have fixed versions | launch |
| Growth to many copies, "add read replica" (phases 3 and 4, 744) | WRONG | The code cannot use either. Mark as an outline that needs a new ADR | text now, work when it grows |
| Provider names and prices | OUTDATED | One note at the top: not decided, names and prices are examples | launch (text) |
| TLS, proxy count, WebSocket times, body sizes, signed links, secrets, migration order, "fix forward, no rollback", restart | FINE | none | - |

**Growth from one server.** Keep this order: a larger server first, then move LiveKit to its own server, then move the database. A second API copy comes last and needs the ADR above. The guide's first two phases already say most of this.

**The deployed system.** The guide has one diagram (87-107). It is almost right: it draws LiveKit's signalling through Cloudflare, although its own text says that name is "DNS only", and it leaves out Firebase and the backups. Proposed replacement:

```mermaid
graph LR
    Phone["Phone app"]
    CF["Cloudflare<br/>TLS, protection"]
    FB["Firebase<br/>sign-in, push"]
    Store[("Backup storage<br/>outside the server")]
    subgraph Server["One server, Docker Compose"]
        NG["nginx"]
        API["Go API<br/>REST and WebSocket, one copy"]
        LK["LiveKit<br/>live sound"]
        PG[("PostgreSQL")]
        MO[("MinIO<br/>chat files")]
    end
    Phone -->|"api, files: 443"| CF --> NG
    Phone -->|"lk: 443, DNS only"| NG
    Phone -->|"sound: 7882 UDP, 7881 TCP"| LK
    Phone --> FB
    NG --> API
    NG --> MO
    NG --> LK
    API --> PG
    API --> MO
    API --> LK
    API --> FB
    PG -->|"daily copy"| Store
    MO -.->|"missing today"| Store
```

## 7. What is good and should stay

- PostgreSQL as the only store, and permissions read fresh on every request.
- One API copy, with the decision written down.
- Changes and their events saved together, so a crash does not lose an event. The two senders that look every 100 ms cost about 2 ms each time, over millions of old rows (*measured*). Leave them.
- Paging by position, not by page number, in chat, notices and history.
- Keys that make chat messages, schedules, grades and queue steps safe to repeat.
- One error form, one HTTP client, state apart from data in every feature.
- The release steps: stop, back up, migrate, start closed, check, open.
- Limits that refuse a flood before it touches the database.

## 8. Proposed order

Done items are marked. Each line can be its own small change.

**Before the trial**

1. Fresh token on circle pages (finding 1). **Done.**
2. Circle and member pages load again when opened (the circle part of finding 9). **Done.**
3. Chat read marks, the small part (finding 2). **Done.**
4. Health check that asks the database (**done**), and the server script (finding 3).
5. The API's own database address with pool size and time limits (finding 5).
6. The other guide edits marked "trial": the address limit at 600 (**done in the code**), log limits (finding 4), `.env` copy, Bot Fight Mode off.
7. One real restore on the new server.
8. Crash reports: choose a tool, or agree that the five testers report crashes by message. A tool is a new library and needs its own decision and a line in the privacy text.

**Before launch**

9. Queue commands on one connection (6). **Done.**
10. The two repeating jobs (7, 8). **Done.**
11. Update page, unknown values, and the rule for old apps (10). **Done.**
12. Home's own next session (the rest of 9).
13. Repeat-safe circle, session and direct message; replies kept (11).
14. "Read up to here" (2, **done**), time limits (13), a separate limit for LiveKit's calls, and a live room that keeps trying to reconnect (section 5; **done** in the mobile app).
15. Copies of chat files and the audit log; guide edits marked "launch".
16. Cleaning job (12).
17. The shared step in the app's HTTP client, feature by feature.

**When it grows:** finding 14, chat pictures on the phone, TURN if the trial shows a need, then the triggers in section 1.

Two texts of approved decisions need an edit later: ADR-001 (shared tables) and ADR-037 (live events). Neither changes what is built.

## 9. Decisions for Karim

| Decision | Recommendation |
|---|---|
| Keep "no Redis, no server cache" for the first version? | **Yes.** Look again only at the triggers in section 1 |
| May chat pictures stay on the phone after they are opened? | **Not now.** If people complain about data use, yes, in the app's private storage, removed with the message |
| May the voice notes and pictures of the trial be lost if the disk fails? | **Yes, if the testers are told.** Otherwise do the nightly copy before the trial |
| Do the eight trial items first? | **Yes** |

## 10. How this was checked, and what was not

- Two agents collected evidence, one for the database and one for the API, structure and deployment. The main claims were then read again in the code, and finding 1 and finding 13 were tested separately.
- A tech lead who did not write it attacked the first draft and scored it 77 out of 100: the diagnosis held, but several fixes were unsafe or incomplete. They are corrected here. The second score was 88, with two more corrections, which are applied. With them the reviewer gives 91, not more, because nothing was tried on a real server or on a phone. The load numbers and the reconnect point were added after that review, from the load session's document, and were not scored again.
- The database for the measurements was made for this review and dropped. The database `halaqaty` was not used.
- **Not checked:** a phone, a real server, a real Cloudflare account, or real LiveKit and file store times. Row counts for a year are assumptions. This was not a security review.
