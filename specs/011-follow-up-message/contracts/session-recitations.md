# Contract Proposal: A Session's Recitations

In `docs/contracts/openapi.yaml` (task T002). No WebSocket change.

## `GET /circles/{circleId}/sessions/{sessionId}/recitations`

`operationId: listSessionRecitations`, tag `Progress`. The completed turns of one ended session, for the circle's current teachers and supervisors.

`200`: `{ "data": [SessionRecitation] }`, oldest first. Not paged: a circle holds 30 students.

```yaml
SessionRecitation:
  type: object
  additionalProperties: false
  required: [student_id, student_name, recitation]
  properties:
    student_id: { type: string, format: uuid }
    student_name: { type: string }
    recitation: { $ref: "#/components/schemas/Recitation" }
```

`Recitation` is the existing schema. Its `notes` are shown to staff elsewhere already; the app does not put them in a report.

An erased person whose name was not kept is left out. A session with no completed turn, one that has not ended, a missing session, and a session of another circle all return an empty list.

| Status | When |
|---|---|
| `400` | Bad ID |
| `401` | Not signed in |
| `403` | Anyone else, also former staff and students, and a missing or archived circle. One answer, so that nothing is revealed |
| `429`, `500`, `503` | As elsewhere |
