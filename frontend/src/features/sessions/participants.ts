import type { Participant, SessionEvent } from './events'

/** The people of the room after an event about one of them. */
export function withEvent(people: Participant[], event: SessionEvent): Participant[] {
  switch (event.kind) {
    case 'snapshot':
      return event.participants
    case 'joined': {
      const joined: Participant = { user_id: event.userId, display_name: event.name, role: event.role, is_currently_present: true, hand_raised_at: null }
      return people.some((person) => person.user_id === event.userId)
        ? people.map((person) => (person.user_id === event.userId ? joined : person))
        : [...people, joined]
    }
    case 'left':
      return people.map((person) => (person.user_id === event.userId ? { ...person, is_currently_present: false } : person))
    // A hand of someone not listed yet comes with the next snapshot.
    case 'hand':
      return people.map((person) => (person.user_id === event.userId ? { ...person, hand_raised_at: event.raisedAt } : person))
    default:
      return people
  }
}

export const presentPeople = (people: Participant[]) => people.filter((person) => person.is_currently_present)

/** A teacher or a supervisor manages the room (the server's own rule). */
export const isManager = (person: Participant) => person.role === 'teacher' || person.role === 'supervisor'

/**
 * How many would stay without a teacher or supervisor if this person left, or
 * null when they are not known to be the last one.
 */
export function othersWithoutManager(people: Participant[], userId: string | null): number | null {
  const present = presentPeople(people)
  const others = present.filter((person) => person.user_id !== userId)
  const isPresent = others.length < present.length
  return isPresent && !others.some(isManager) ? others.length : null
}

/** Another teacher or supervisor who is present, teachers first. */
export const otherManager = (people: Participant[], userId: string | null) =>
  presentPeople(people)
    .filter((person) => person.user_id !== userId && person.display_name !== null && isManager(person))
    .sort((a, b) => Number(b.role === 'teacher') - Number(a.role === 'teacher'))[0] ?? null
