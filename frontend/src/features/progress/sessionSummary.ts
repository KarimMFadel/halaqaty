import type { Schema } from '@/api/client'
import type { Recitation } from './labels'

type Attendance = Schema<'Attendance'>

/** One student of an ended session. */
export interface SessionStudent {
  id: string
  /** As the server sends it: "Member" for a person who gave no name. */
  name: string
  /** Undefined in a session that was held before attendance was recorded. */
  attendance?: Attendance
  /** Completed turns, oldest first. */
  turns: Recitation[]
}

/**
 * Joins attendance with the completed turns, each group by name. Deleted people
 * keep no ID, so nobody can say whether they recited.
 */
export function summarizeSession(records: Attendance[], turns: Schema<'SessionRecitation'>[]) {
  const students = new Map<string, SessionStudent>()
  for (const { student_id: id, student_name: name, recitation } of turns) {
    const student = students.get(id) ?? { id, name, turns: [] }
    student.turns.push(recitation)
    students.set(id, student)
  }
  for (const record of records) {
    if (record.user_id === null) continue
    students.set(record.user_id, {
      id: record.user_id, name: record.display_name || 'Member', attendance: record, turns: students.get(record.user_id)?.turns ?? [],
    })
  }
  const byName = [...students.values()].sort((a, b) => a.name.localeCompare(b.name))
  return {
    recited: byName.filter((student) => student.turns.length > 0),
    notRecited: byName.filter((student) => student.turns.length === 0),
    deleted: records.filter((record) => record.user_id === null),
  }
}
