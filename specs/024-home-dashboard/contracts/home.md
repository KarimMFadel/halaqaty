# Contract Proposal: Home

Went into `docs/contracts/openapi.yaml` (T002), which is the source of truth now. No WebSocket change. The
apps reload on the existing `notification.updated` event.

## `GET /users/me/home`

`operationId: getMyHome`. Any signed-in person who may use the app. No parameters. Answers
with `Cache-Control: no-store`.

| Status | When |
|---|---|
| `200` | `Home` |
| `401` | Not signed in |
| `403` | The account may not use the app now, as on other operations |
| `429`, `500`, `503` | As elsewhere |

The server sends facts and never a sentence. Optional parts are left out when their rule in
[data-model.md](../data-model.md) gives nothing.

```yaml
Home:
  type: object
  required: [generated_at, news]
  properties:
    generated_at: { type: string, format: date-time }
    learning: { $ref: "#/components/schemas/HomeLearning" }
    circles: { $ref: "#/components/schemas/HomeCircles" }
    start: { $ref: "#/components/schemas/HomeStart" }   # only when both sides are absent
    news: { type: array, maxItems: 3, items: { $ref: "#/components/schemas/HomeNews" } }

HomeSession:
  type: object
  required: [state, circle_id, circle_name, starts_at]
  properties:
    state: { type: string, enum: [upcoming, due, live] }
    circle_id: { type: string, format: uuid }
    circle_name: { type: string }
    session_id: { type: string, format: uuid, description: "Present when live." }
    starts_at: { type: string, format: date-time }
    ends_at: { type: string, format: date-time, description: "Present for a planned session. The apps load again at this time." }
    excuse_status: { $ref: "#/components/schemas/ExcuseStatus" }   # the caller's own, learning side only

HomeLearning:
  type: object
  required: [session_days, journey]
  properties:
    session: { $ref: "#/components/schemas/HomeSession" }
    session_days: { type: array, maxItems: 7, items: { type: string, format: date } }
    assignment:
      type: object
      required: [circle_id, circle_name, parts]
      properties:
        circle_id: { type: string, format: uuid }
        circle_name: { type: string }
        parts: { type: array, minItems: 1, maxItems: 3, items: { $ref: "#/components/schemas/AssignmentPart" } }
        completes_surah_id: { type: integer }
    weak_grade: { $ref: "#/components/schemas/HomePassage" }
    improvement: { $ref: "#/components/schemas/HomePassage" }
    proof: { $ref: "#/components/schemas/HomePassage" }
    milestone:
      type: object
      required: [surah_id, ayah_count, covered_ayahs]
      properties: { surah_id: { type: integer }, ayah_count: { type: integer }, covered_ayahs: { type: integer } }
    revision:
      type: object
      description: Memorised Surahs by days since the last revision.
      required: [up_to_7, up_to_14, up_to_21, under_30, stale]
    journey: { $ref: "#/components/schemas/HomeJourney" }
    steady_sessions: { type: integer, minimum: 3, maximum: 10 }

HomePassage:
  type: object
  required: [recitation_id, range, steps]
  properties:
    recitation_id: { type: string, format: uuid, description: "The latest one, which the card opens." }
    range: { $ref: "#/components/schemas/RecitedRange" }
    steps: { type: array, minItems: 1, maxItems: 3, items: { type: object, required: [grade, completed_at] }, description: "Oldest first. For proof, the weak grade and the latest." }
    note: { type: string, description: "The teacher's note on the latest one." }

HomeJourney:
  type: object
  required: [juz]
  properties:
    juz: { type: array, minItems: 30, maxItems: 30, items: { type: number, minimum: 0, maximum: 100 } }

HomeCircles:
  type: object
  required: [can_assess, session_days, waiting, needs_you]
  properties:
    can_assess: { type: boolean, description: "True for a teacher of at least one of the circles." }
    session: { $ref: "#/components/schemas/HomeSession" }
    session_days: { type: array, maxItems: 7, items: { type: string, format: date } }
    readiness:
      type: object
      required: [student_count, without_assignment]
      properties:
        student_count: { type: integer }
        without_assignment: { type: array, items: { $ref: "#/components/schemas/HomeStudent" } }
    waiting:
      type: object
      required: [join_requests, excuses, assessments]
      properties:
        join_requests: { type: array, items: { type: object, required: [circle_id, circle_name, count] } }
        excuses: { type: array, items: { type: object, required: [circle_id, circle_name, count] , properties: { request_id: { type: string, format: uuid, description: "Present when count is 1." } } } }
        assessments: { type: array, items: { type: object, required: [circle_id, circle_name, student, surah_id] } }
    needs_you:
      type: array
      maxItems: 3
      items: { type: object, required: [circle_id, circle_name, student, days_since, has_recited], properties: { has_recited: { type: boolean } } }
    last_sessions:
      type: object
      required: [circle_id, circle_name, sessions]
      properties:
        sessions: { type: array, minItems: 2, maxItems: 6, items: { type: object, required: [session_id, attended, recited, students] } }
    good_news:
      type: object
      required: [student_count, students]
      properties:
        student_count: { type: integer }
        students: { type: array, maxItems: 3, items: { type: object, required: [circle_id, student, surah_id] } }
    surah_to_watch: { type: object, required: [circle_id, circle_name, surah_id, weak_grade_count, student_count] }

HomeStart:
  type: object
  required: [invitations, join_requests, journey]
  properties:
    invitations: { type: integer }
    join_requests: { type: integer }
    journey: { $ref: "#/components/schemas/HomeJourney" }

HomeStudent: { type: object, required: [student_id, display_name] }

HomeNews:
  type: object
  required: [type, source_ref, count, created_at]
  properties:
    type: { type: string, description: "A notification type. An unknown one shows the general text of the notification list." }
    source_ref: { $ref: "#/components/schemas/NotificationSourceRef" }
    notification_id: { type: string, format: uuid, description: "Marked read when the line is opened. Left out for messages." }
    range: { $ref: "#/components/schemas/RecitedRange" }   # grade_posted
    excuse_status: { $ref: "#/components/schemas/ExcuseStatus" }   # excuse_decided
    session_starts_at: { type: string, format: date-time }   # excuse_decided
    count: { type: integer }
    circle_id: { type: string, format: uuid }
    circle_name: { type: string }
    person: { $ref: "#/components/schemas/HomePerson" }   # private_message only
    created_at: { type: string, format: date-time }
```

T002 writes the inner properties out in full and reuses a schema name that already exists
where it has the same fields. Unknown extra fields are ignored by both apps, so a card can be
added later without breaking an old app. A new value of `state` cannot, and needs care.

## Where each part opens

| Part | Phone | Web |
|---|---|---|
| Session, live | `openSessionRoom`, with the `isInLiveRoomProvider` check that `calendar_screen.dart` makes | `/circles/{id}/room/{sessionId}` |
| Session, due, staff; day strip | `/calendar` | `/calendar` |
| Assignment | `/home/progress` | `/progress` |
| Passages | `recitationPath('/home/progress', id)` | `/progress/recitations/{id}` |
| Milestone | `surahProgressPath('/home/progress', id)` | `/progress/surahs/{id}` |
| Revision, journey | `/home/progress?tab=map`, which `progressRoute` learns to read as the web does | `/progress?tab=map` |
| Join requests | `joinRequestsPath(circleId)` | `/circles/{id}/requests` |
| Excuses | `excuseReviewPath(id)` for one, else `CircleExcusesScreen` | `/excuses/{id}`, or `/circles/{id}/excuses` |
| Assessments | `SurahDetailScreen` of the student | `/circles/{id}/progress/students/{id}/surahs/{surahId}` |
| Readiness, needs you | `StudentProgressScreen` | `/circles/{id}/progress/students/{id}` |
| Last sessions | The summary, as the circle's sessions open it | `/circles/{id}/progress/sessions/{sessionId}` |
| Good news, Surah to watch | `CircleProgressScreen` | `/circles/{id}/progress` |
| News | None: the bell | `destinationOf`; messages open the chat, a new member `/circles/{id}/members`, others `/notifications` |
| Discover, invite link, create | The Discover tab, `CircleJoinScreen` and the create form of Circles | `/circles?tab=discover`, `/circles/join`, `/circles/new` |
| Waiting invitations, own join requests | `/my-invitations`, `/circles` | `/my-invitations`, `/circles` |
