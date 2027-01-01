import type { Schema } from '@/api/client'
import { makeRange, type AyahRange } from './quran'

export type OpenPart = Schema<'AssignmentPart'>
export type AssignmentPartName = OpenPart['part']

/** The parts of a next assignment, in the order shown. A part has the name of the round it is recited in. */
export const assignmentParts: readonly AssignmentPartName[] = ['new_memorization', 'revision', 'old_revision']

export const partOf = (parts: OpenPart[], name: string | undefined) => parts.find((open) => open.part === name)

/** Open parts in the order shown, whatever order the server used. Parts this version does not know come last. */
export const inPartOrder = (parts: OpenPart[]) =>
  [...assignmentParts.flatMap((name) => partOf(parts, name) ?? []), ...parts.filter(({ part }) => !assignmentParts.includes(part))]

/**
 * What is left of a part for a turn in a session that began at `sessionStart`.
 * A part set later is for the next session, and nothing is known to be due
 * while the start is unknown.
 */
export function dueRange(parts: OpenPart[], roundType: string | undefined, sessionStart: string | null | undefined): AyahRange | null {
  const open = partOf(parts, roundType)
  if (!open || !sessionStart || Date.parse(open.set_at) >= Date.parse(sessionStart)) return null
  return open.rest ?? open.range
}

/** What staff changed in one student's assignment, before it is saved. */
export interface AssignmentDraft {
  /** Parts that were confirmed, accepted, or cleared (null). Only these are sent, so saving never undoes someone else's change. */
  changes: Schema<'UpdateAssignmentRequest'>
  /** The part whose range is being chosen. It is no change until it is confirmed. */
  opened: { part: AssignmentPartName; range: AyahRange } | null
}

export const emptyDraft: AssignmentDraft = { changes: {}, opened: null }

/** Offered for a part that has no range yet. */
const firstRange = makeRange(1, 1, 1, 7)

/** An open range has to be confirmed or closed first, or it would be left out without notice. */
export const canSave = ({ changes, opened }: AssignmentDraft) => opened === null && Object.keys(changes).length > 0

/** Opens a part from its current range, or closes it unchanged. While another part is open nothing happens. */
export function togglePart(draft: AssignmentDraft, part: AssignmentPartName, current: AyahRange | null): AssignmentDraft {
  if (draft.opened && draft.opened.part !== part) return draft
  return { ...draft, opened: draft.opened ? null : { part, range: current ?? firstRange } }
}

const closing = ({ opened }: AssignmentDraft, part: AssignmentPartName) => (opened?.part === part ? null : opened)

export const setPart = (draft: AssignmentDraft, part: AssignmentPartName, range: AyahRange): AssignmentDraft =>
  ({ changes: { ...draft.changes, [part]: range }, opened: closing(draft, part) })

/** Clears a part. One that was never stored only loses its new range. */
export function clearPart(draft: AssignmentDraft, part: AssignmentPartName, isStored: boolean): AssignmentDraft {
  const changes = { ...draft.changes }
  delete changes[part]
  if (isStored) changes[part] = null
  return { changes, opened: closing(draft, part) }
}

/** The range to show for a part: the change if there is one, otherwise what is stored. */
export const shownRange = (draft: AssignmentDraft, part: AssignmentPartName, stored: OpenPart | undefined): AyahRange | null =>
  draft.changes[part] === undefined ? (stored?.range ?? null) : draft.changes[part]
