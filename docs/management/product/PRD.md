# Halaqaty — Product Requirements Document (PRD)

> Version: 1.0  
> Status: Draft for alignment  
> Owner: Karim Fadel (product owner)  
> Related: [PRD_AR.md](../arabic/PRD_AR.md) · [PROJECT_PLAN.md](../planning/PROJECT_PLAN.md) · [FEATURES.md](./FEATURES.md) · [ARCHITECTURE.md](../../engineering/architecture/ARCHITECTURE.md) · [DEPLOYMENT.md](../../engineering/deployment/DEPLOYMENT.md) · [DEVELOPMENT.md](../../../DEVELOPMENT.md) · [AGENT_COLLABORATION_GUIDE.md](../../engineering/collaboration/AGENT_COLLABORATION_GUIDE.md)

---

## 1) Product Vision

Halaqaty (حِلْقَتي) is a mobile-first platform built specifically for Quran memorization circles, replacing fragmented tools (WhatsApp/Telegram + Zoom/Meet + manual tracking) with one unified experience.

**Vision:** Become the default platform for Quran circles globally, from individual teachers to institutions.

---

## 2) Business Problem

Across the Muslim world, tens of thousands of Quran memorization circles operate today using a patchwork of general-purpose tools:

| Pain Point | Current Workaround | Cost/Limitation |
|------------|-------------------|-----------------|
| Group communication | WhatsApp / Telegram groups | No role hierarchy, no structured data |
| Live sessions | Zoom / Google Meet | **40-minute limit** on free Zoom; expensive paid plans |
| Progress tracking | Paper notebooks / Excel | Manual, error-prone, not shared in real-time |
| Recitation management | Verbal ordering during session | Chaotic; no records; hard to scale |
| Attendance tracking | Manual headcount | Forgotten entries; no historical data |
| Quran-specific features | None | None of these apps understand Surahs or Ayahs |

**The result:** Teachers spend significant time managing logistics rather than teaching. Students miss sessions without automated reminders. Progress data is scattered or lost entirely.

---

## 3) Product Goals (12 months)

| Goal | Metric | Target |
|---|---|---|
| Prove product-market fit for individual teachers | Monthly Active Teachers | 300+ |
| Drive recurring student usage | Student WAU/MAU | > 60% |
| Validate core differentiator (queue) | Sessions using queue | > 80% |
| Build retention moat | 90-day teacher retention | > 55% |
| Prepare institution expansion | Pilot institutions | 5+ |

---

## 4) Target Users and Jobs-to-be-Done

### Primary Segments

1. **Teacher / Reciter (مُقرئ/محفظ)**
   - JTBD: run circles efficiently, evaluate students, track outcomes
2. **Student (طالب)**
   - JTBD: attend sessions, recite in order, track progress
3. **Institution Admin (future)**
   - JTBD: operate many circles with centralized reporting

### Core User Insights

- Students may belong to **multiple circles** with different teachers.
- Teachers need audio quality suitable for Quran recitation, not generic voice chat.
- Solo teachers are the initial priority, while preserving a future path for institutions.
- Pilot circles will start small (5–7 students) with size-limit policy left open for now.

### Future: Institutional Platform (منصة المؤسسات)

> **See [ROLES.md](./ROLES.md)** for detailed role capabilities, authorization rules, and the full permission matrix.

One of the most significant long-term growth vectors is the **Institutional Platform**.Quran memorization institutions — schools, centers, mosques, and national organizations — manage dozens or hundreds of circles simultaneously.

The Institutional Platform will allow organizations to:

- Register as an institution with centralized admin control
- Onboard all teachers and students under one roof
- View institution-wide analytics: memorization rates, attendance, teacher performance
- Set institution-wide schedules and academic calendars
- Custom branding (institution logo, colors)
- Bulk enrollment of students from spreadsheets
- Generate reports for students, donors, or regulatory bodies

Like the rest of Halaqaty, it is not for profit (see [section 9](#9-funding-model)).

---

## 5) Value Proposition

### Why users choose Halaqaty

- One app for circle operations end-to-end
- No arbitrary session limits
- Quran-native recitation workflow
- Actionable progress visibility
- Institution-ready growth path

### Differentiator

**Recitation Queue System** is the core wedge: structured turns, live status, repeatable rounds, grading history.

---

## 6) Scope

### In Scope (MVP / P0)

- Authentication and role-based access
- Circle creation and membership
- Recitation queue with rounds and statuses
- Real-time chat + voice notes
- Live sessions (audio-only via LiveKit for MVP)
- Scheduling + reminders + attendance basics
- Next assignment for each student (F-021): set on the student's progress page or right after their turn, seen by the student, and filled in on their next turn
- Password reset by email (OQ-079, built 2026-12-23)
- Full student progress tracking via F-007: Quran Map (114 Surahs), attendance vs practiced history, recitation log, and analytics

### Out of Scope (MVP)

- Memorization planning (F-014)
- Full institution control center
- Live session video (post-MVP, feature-flagged rollout)
- Session recording (post-MVP only; high privacy risk and explicit consent framework required)
- Comparative dashboards and student rankings

### Feature Flag & Privacy Policies

- **Recording Policy**: Recording remains disabled in MVP for privacy reasons. Any future recording rollout requires explicit participant consent UX, retention policy, and access-control rules.
- **Rollout Control**: `live_session_video` and `session_recording` feature flags must remain OFF in MVP and require PM + architect sign-off before activation.

---

## 7) Business Requirements

### BR-1 Growth & Adoption

- onboarding must allow first circle creation in <10 minutes
- invite flow must support link/code sharing in common messaging apps

### BR-2 Retention

- teachers must get weekly progress visibility for each student
- students must receive clear turn reminders and session reminders
- grading policy must be configurable per circle (required vs optional per completed turn)

### BR-3 Non-Profit and Low Running Cost

- no profit, no investor, and no paid tiers; money received only covers running costs
- prefer the cheaper option that meets the requirement

### BR-4 Trust & Brand Fit

- no ads model
- respectful UX for religious/educational context
- clear privacy boundaries for teacher/student data
- no server-side live-session recording in MVP

---

## 8) Success Metrics (North Star + Supporting)

### North Star

**Weekly completed recitation rounds**

### Supporting KPIs

- circles created per week
- average active students per circle
- session attendance rate
- queue completion rate per session
- messages and voice notes per active circle
- teacher churn rate
- running cost per active circle

---

## 9) Funding Model

**Halaqaty is charitable work: no profit, no investor, no paid tiers, and no ads** (Karim, 2026-12-20; [ADR-036](../../engineering/architecture/adr/ADR-036-non-profit-funding.md)).

- The first version is free, on the simplest infrastructure that serves it.
- If it grows, donations may cover running costs only.
- The starting limits (10 circles per user, 30 students per circle) protect running costs. They do not sell an upgrade.

**Not decided:** whether the first version is open or limited in users, how donations are collected, and whether a large organization makes a symbolic contribution towards the extra capacity it needs.

---

## 10) Go-To-Market (GTM)

### Phase A — Pilot

- recruit 10–20 Quran teachers in Egypt first
- run closed cohort with weekly feedback cycles

### Phase B — Early Public

- Android-first launch and referral-driven invites
- teacher ambassador program

### Phase C — Trust Expansion

- selective institution pilots
- partnerships with Quran centers and online academies

---

## 11) Risks and Mitigation

| Risk | Impact | Mitigation |
|---|---|---|
| Low teacher activation | High | improve first-session setup, templates, concierge onboarding |
| Audio quality complaints | High | audio-only defaults, device guidance, session diagnostics |
| Audio-only perceived as "less than Zoom/Meet" | Medium | message queue-centric value in onboarding and GTM, and position video as intentional post-MVP upgrade |
| Premature enablement of video/recording | High | keep both behind feature flags off by default; require privacy framework sign-off before rollout |
| Multi-circle scheduling conflicts | Medium | conflict warnings, unified student calendar |
| Slow institutional adoption | Medium | prove teacher traction first, then run institution pilots |
| App Store / Play Store rejection | High | Pre-submission checklist for audio/video apps; minimum 2-week TestFlight beta before App Store submission; follow Apple HIG for religious/educational apps; avoid keywords that trigger automatic review holds |

---

## 12) Milestones

| Milestone | Outcome | Acceptance Gates |
|---|---|---|
| M1 | MVP scope sign-off + pilot readiness | F-001 through F-006 all `✅ Shipped`; internal alpha APK tested by ≥1 pilot teacher with ≥5 students; zero P0 bugs open; Hetzner server live with all services running |
| M2 | Pilot launch with queue-centric workflows | Google Play Open Beta deployed; 5–10 active pilot teachers onboarded; queue used in ≥3 real sessions; session audio quality rated ≥4/5 by pilot teachers; error rate <1% on auth + queue + session paths |
| M3 | Public beta with retention instrumentation | Apple TestFlight deployed; 50+ MAT; student WAU/MAU ≥40%; analytics instrumented (circles, session count, queue completion rate); P0 bug SLA <48 h |
| M4 | Institution pilot + running costs covered | 150+ MAT; running costs measured and a way to cover them approved by Karim; 2–3 institution pilots running; teacher churn <15%/month; infrastructure scaled to Phase 2 (DEPLOYMENT.md) |

---

## 13) Product Decisions (Resolved)

All six open product decisions have been resolved. Full rationale is in [`MVP_DECISION_REGISTER.md`](MVP_DECISION_REGISTER.md).

| # | Decision | Resolution |
|---|---|---|
| 1 | Starting limits | **10 circles per user, 30 students/circle** (2026-12-20), the same for everyone. |
| 2 | Order of later features | **Recording before analytics** (post-MVP, once privacy framework approved). |
| 3 | Institution onboarding model | **Self-serve in MVP.** Admin receives invite code, manages own school. |
| 4 | Co-teacher model | **Deferred post-pilot.** MVP: teacher + supervisor only. |
| 5 | Video feature-flag rollout | **Not tied to payment** (2026-12-20). Off for everyone until explicitly approved and enabled. |
| 6 | Recording consent and retention | **Explicit consent screen before every session.** Consent stored per-session. Default retention: 7 days. |

---

## 14) PM Notes

This PRD is intentionally business-first. Detailed technical implementation remains in:

- [ARCHITECTURE.md](../../engineering/architecture/ARCHITECTURE.md)
- [DEPLOYMENT.md](../../engineering/deployment/DEPLOYMENT.md)
