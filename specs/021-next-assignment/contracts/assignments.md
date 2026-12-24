# Contract Proposal: Next Assignment

Goes into `docs/contracts/openapi.yaml` (task T002) before any handler. No WebSocket change and no change to a queue payload.

A range has the fields of the existing `RecitedRange`: `surah_id`, `from_ayah`, optional `to_surah_id`, `to_ayah`. It has its own schema, `AssignedRange`, because `RecitedRange` describes what was recited and says that leaving it out means the round's range.

## Schemas

```yaml
AssignmentPart:
  type: object
  additionalProperties: false
  required: [part, range, set_at]
  properties:
    part: { type: string, enum: [new_memorization, revision, old_revision] }
    range: { $ref: "#/components/schemas/AssignedRange" }
    rest:
      allOf: [{ $ref: "#/components/schemas/AssignedRange" }]
      description: What is left. Present when some of the part was recited. The range itself is unchanged.
    set_at: { type: string, format: date-time, description: The part applies to sessions whose actual_start is later. }
StudentAssignment:
  type: object
  additionalProperties: false
  required: [student_id, parts]
  properties:
    student_id: { type: string, format: uuid }
    parts: { type: array, maxItems: 3, items: { $ref: "#/components/schemas/AssignmentPart" } }
```

## `GET /students/me/assignments`

`operationId: listMyAssignments`. The caller's open parts in active circles where they are a student.

`200`: `{ "data": [ { "circle_id", "circle_name", "parts": [AssignmentPart] } ] }`. Circles with no open part are left out. The app shows `rest` on the student's own turn, and `range` everywhere else. Errors: `401`, `429`, `500`.

## `GET /circles/{circleId}/assignments`

`operationId: listCircleAssignments`. Current teacher or supervisor of an active circle.

`200`: `{ "data": [StudentAssignment] }` with every current student whose account is open, also with empty `parts`. Not paged: a circle holds 30 people. Errors: `400`, `401`, `403`, `429`, `500`.

## `PATCH /circles/{circleId}/assignments/{userId}`

`operationId: updateStudentAssignment`. Current teacher or supervisor of an active circle, for a current student with an open account.

```json
{ "new_memorization": { "surah_id": 67, "from_ayah": 11, "to_ayah": 15 }, "revision": null }
```

A range sets the part and its `set_at`, also when it equals the stored range. `null` clears it, and a missing part is unchanged. The app sends only the parts staff chose, cleared, or accepted. There is no version: for the same part, the last save wins. At least one part is required. All changes are saved together or not at all. `200` returns the student's `StudentAssignment`.

| Status | When |
|---|---|
| `400` | Bad ID, no part, or an unknown field |
| `401` | Not signed in |
| `403` | Anyone else, a missing or archived circle, or a person who is not a current student there. One answer, so that nothing is revealed |
| `422` | A range outside the Quran, or an end before its start |
| `429`, `500` | As elsewhere |
