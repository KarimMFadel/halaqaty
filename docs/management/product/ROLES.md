# Halaqaty — Role Definitions & Capability Matrix

> **Status:** Authoritative Reference | **Last Updated:** 2026  
> **Source:** Extracted from PROJECT_PLAN.md §2 as part of documentation deduplication (Phase: Planning)

**Related Documents:** [PRD.md](./PRD.md) · [FEATURES.md](./FEATURES.md) · [MVP_DECISION_REGISTER.md](./MVP_DECISION_REGISTER.md) · [ARCHITECTURE.md](../../engineering/architecture/ARCHITECTURE.md)

---

## Role Overview

| Role | Arabic Title | Description |
|------|-------------|-------------|
| Teacher / Reciter | مُقرئ / محفظ | Creates and manages circles; conducts sessions; evaluates students |
| Student | طالب | Joins circles; recites; tracks progress |
| Supervisor | مُشرف | Assigned during circle creation or by a circle manager; helps manage sessions, queue, and roles |
| Institution Admin | مدير مؤسسة | Manages entire institution (future — F-017) |

> **Authorization note:** Role boundaries are enforced server-side via Go backend authorization middleware. The `circle_members.role` column stores the assigned role per circle. See [ARCHITECTURE.md §4](../../engineering/architecture/ARCHITECTURE.md#4-database-schema) for schema detail.

---

## Teacher (مُقرئ / محفظ)

The primary power user of Halaqaty.

**Capabilities:**

- Create and configure circles (name, rules, capacity, privacy settings)
- Generate and share invite codes/links
- Invite a person to an active circle as a teacher or student
- Conduct live audio sessions (video is post-MVP behind feature flag)
- Manage the recitation queue during sessions (order, skip, grade)
- Change another member's role to supervisor or student, while retaining at least one teacher; making someone a teacher requires an invitation they accept
- Grade students' recitations (5-grade scale: Excellent → Good → Acceptable → Needs Review → Repeat)
- Send private messages and voice notes to students
- View session-level progress per student in MVP (comprehensive analytics post-MVP)
- Set and manage weekly schedules
- Pin important announcements in circle chat
- As the circle's owner, before closing their account or leaving: ask a teacher or supervisor of that circle to take ownership, or archive the circle (OQ-006). Ownership moves only when that person accepts

---

## Student (طالب)

> **Key design decision:** A student can join **multiple circles with different teachers simultaneously.** This is a common real-world scenario — a student may recite new memorization with one teacher and do revision sessions with another.

**Capabilities:**

- Join multiple circles with different teachers, and leave any of them
- Invite another person to an active circle as a student only
- Share the circle link (OQ-070)
- Participate in live sessions; join recitation queue
- Send and receive messages (group and private)
- View own progress via F-007: Quran Map (114 Surahs), attendance vs practiced history, recitation log, and progress analytics
- Receive schedule reminders and turn notifications (when it's their time to recite)
- View Quran map of memorized portions

---

## Supervisor (مُشرف)

A trusted member appointed during circle creation or by a circle manager to help manage sessions. The teacher decides and organises; the supervisor helps with everything else, mostly in larger circles while the teacher listens to recitation (Karim, 2026-12-23). MVP uses this assignable role model; a distinct co-teacher role remains deferred until after pilot.

> **Key design decision:** A supervisor can be assigned at circle creation or later by a teacher or supervisor. Multiple teachers may share the circle's authority.

**Capabilities (granted by a circle manager):**

- Start and end live sessions
- Manage the recitation queue (reorder, skip, add late joiners)
- Grade students' recitations
- Set and manage circle schedules
- Invite a person to an active circle as a teacher or student
- Mute participants in live sessions, including teachers; never unmute anyone else
- Track attendance
- Change another member's role to supervisor or student; making someone a teacher requires an invitation they accept
- Pin messages in circle chat

**Explicit restrictions — enforced by authorization middleware:**

- **Cannot change their own role**, and the owner cannot leave until the circle is transferred (accepted) or archived

> **Decision reference:** Co-teacher / Supervisor boundary — see [MVP_DECISION_REGISTER.md](./MVP_DECISION_REGISTER.md) entry PRD-4.

---

## Institution Admin (مدير مؤسسة) — *Future / F-017*

- Manages the entire institution's presence on Halaqaty
- Onboards teachers and students in bulk
- Views institution-wide dashboards and analytics
- Manages institution-level settings and branding
- Scoped to F-017 (Institutional Platform); not part of MVP

> **Future capabilities:** See [FEATURES.md F-017](./FEATURES.md#f-017-institutional-platform) for full institutional platform specification.

---

## App Staff

App staff are the people responsible for the application. This is a mark on an account, not a circle role, and it gives no rights inside a circle (OQ-080, F-022).

- Review reports, warn a person, close an account, and reverse a decision
- Remove a reported message, in a group or direct chat
- May not decide on a report about themselves, or act on another app staff account
- The mark is given and removed on the server only

---

## Role Assignment Rules

| Rule | Detail |
|------|--------|
| Circle-scoped | All roles (Teacher, Student, Supervisor) are scoped per circle, not globally |
| Circle creation | Any authenticated user may create a circle; their role in an existing circle does not restrict it |
| Multi-circle participation | A user can be a Teacher in one circle and a Student in another |
| Initial assignments | The creator becomes the circle's teacher and may select one existing registered user as an optional backup supervisor. Other teachers join by accepting a teacher invitation |
| Invitations | In an active circle, teachers and supervisors may invite a teacher or student; students may invite a student only. The invitation's role cannot be altered during acceptance. Any member may share the circle link; teachers and supervisors choose whether it joins at once or needs their approval (OQ-070) |
| Role management | A teacher or supervisor may change another member's role to supervisor or student. Promotion to teacher requires a named invitation accepted by that person. They cannot change their own role, remove the final teacher, or demote or remove the circle's owner: ownership moves only by a transfer the recipient accepts (OQ-006) |
| Supervisor timing | Can be assigned before session creation, before session start, or during a live session |
| Teacher count | A circle may have multiple teachers and must always retain at least one |
| Leaving | Every member may leave a circle. The owner cannot leave until the circle is transferred to a teacher or supervisor of that circle who accepts, or archived (OQ-006, OQ-067). History is kept |

---

## Role → Feature Access Matrix (MVP)

| Capability | Teacher | Student | Supervisor |
|-----------|---------|---------|------------|
| Create circle | Account-level (any authenticated user) | Account-level (any authenticated user) | Account-level (any authenticated user) |
| Invite members | ✅ Teacher/student | ✅ Student only | ✅ Teacher/student |
| Start live session | ✅ | ❌ | ✅ |
| Manage queue (reorder/skip) | ✅ | ❌ | ✅ |
| Grade recitation | ✅ | ❌ | ✅ |
| Set a student's next assignment (F-021) | ✅ | ❌ | ✅ |
| See the session summary and share a follow-up report (F-011) | ✅ | ❌ | ✅ |
| Mute other participants | ✅ | ❌ | ✅ |
| Open another person's microphone | ❌ | ❌ | ❌ |
| Pin messages | ✅ | ❌ | ✅ |
| Track attendance | ✅ | ❌ | ✅ |
| View own grades | ✅ (as teacher) | ✅ | ✅ |
| Manage another member's role | ✅ | ❌ | ✅ |
| Change own role / remove final teacher | ❌ | ❌ | ❌ |
| Set schedule | ✅ | ❌ | ✅ |
| Send messages | ✅ | ✅ | ✅ |
| Send voice notes | ✅ | ✅ | ✅ |
