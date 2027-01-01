import { describe, expect, it } from 'vitest'
import { fromNewerServer } from '@/test/show'
import type { Participant } from './events'
import { speakRequestText, stageWords, studentTurnWords } from './labels'
import { othersWithoutManager } from './participants'
import { testEntry, testQueue } from './testQueue'
import { canCorrectGrade, roomSeats, studentTurn, teacherStep } from './turns'

describe('studentTurn', () => {
  it('counts the waiting turns before one, without the chosen one', () => {
    const queue = testQueue({ selected_entry_id: 'e1' })
    expect(studentTurn(queue, 'u1')).toMatchObject({ kind: 'chosen', canAskToSkip: true })
    expect(studentTurn(queue, 'u2')).toMatchObject({ kind: 'waiting', before: 0, isNext: true })
    expect(studentTurn(queue, 'u3')).toMatchObject({ before: 1, isNext: false })
  })

  it('offers nothing before the round starts and says when the teacher ended it', () => {
    expect(studentTurn(testQueue({ lifecycle: 'prepared' }), 'u1')).toMatchObject({ isNext: false, canAskToSkip: false })
    expect(studentTurn(testQueue({ lifecycle: 'finalized' }), 'u1').kind).toBe('finishedByTeacher')
    expect(studentTurn(testQueue(), 'stranger').kind).toBe('notInRound')
  })
})

describe('teacherStep', () => {
  const step = (change: Parameters<typeof testQueue>[0], grading: string | null = null) => teacherStep(testQueue(change), 'teacher', grading)

  it('leads through a round', () => {
    expect(teacherStep(null, 'teacher', null).main).toBe('prepareRound')
    expect(step({})).toMatchObject({ main: 'next', entry: { id: 'e1' } })
    expect(step({ selected_entry_id: 'e1' })).toMatchObject({ main: 'start', beside: 'skip' })
    const reciting = { entries: [testEntry(1, { status: 'reciting' })] }
    expect(step(reciting)).toMatchObject({ main: 'finishRecitation', beside: 'skip' })
    expect(step(reciting, 'e1')).toMatchObject({ main: 'saveGrade', beside: 'back' })
    const done = { entries: [testEntry(1, { status: 'completed' })] }
    expect(step(done).main).toBe('prepareNewRound')
    expect(step({ ...done, next_prepared_round: { round_number: 2 } as never })).toMatchObject({ main: 'startRound', roundNumber: 2 })
  })

  it('does not let staff grade themselves or an erased student', () => {
    for (const student_id of ['teacher', null]) {
      const entries = [testEntry(1, { status: 'reciting', student_id })]
      expect(step({ entries, grading_required: true }, 'e1')).toMatchObject({ main: 'finishRecitation', isEnabled: false })
      expect(step({ entries }).isEnabled).toBe(true)
      expect(canCorrectGrade(testQueue(), testEntry(1, { status: 'completed', student_id }), 'teacher')).toBe(false)
    }
  })
})

describe('roomSeats', () => {
  it('shows the people around the current turn when there are too many', () => {
    const entries = Array.from({ length: 20 }, (_, index) => testEntry(index + 1))
    const { shown, hidden } = roomSeats(testQueue({ entries, selected_entry_id: 'e15' }), [])
    expect(shown).toHaveLength(12)
    expect(hidden).toBe(8)
    expect(shown.find((seat) => seat.look === 'now')?.name).toBe('Student 15')
  })
})

describe('a round of a newer server', () => {
  const unknownEntry = testEntry(1, { status: fromNewerServer })

  it('shows a student an unknown turn as unknown, with nothing to ask', () => {
    const turn = studentTurn(testQueue({ entries: [unknownEntry] }), 'u1')
    expect(turn).toMatchObject({ kind: 'unknown', canAskToSkip: false })
    expect(studentTurnWords(turn, true).title[1]).toBe('Your turn: Unknown')
  })

  it('never ends a round in one press over a turn that may still be open', () => {
    const queue = testQueue({ entries: [unknownEntry, testEntry(2, { status: 'completed' })], next_prepared_round: { round_number: 2 } as never })
    expect(teacherStep(queue, 'teacher', null).main).toBeNull()
  })

  it('says and offers nothing about an unknown stage of the round', () => {
    const queue = testQueue({ lifecycle: fromNewerServer, entries: [testEntry(1, { status: 'completed' })] })
    expect(stageWords(queue).headline[1]).toBe('Unknown')
    expect(teacherStep(queue, 'teacher', null).main).toBeNull()
    expect(canCorrectGrade(queue, queue.entries[0]!, 'teacher')).toBe(false)
  })

  it('does not say who asks to speak when the role is unknown', () =>
    expect(speakRequestText(fromNewerServer)[1]).toBe('You are asked to speak'))

  it('keeps a person of an unknown role in the circle', () => {
    const person: Participant = { user_id: 'a', role: fromNewerServer, display_name: 'A', is_currently_present: true, hand_raised_at: null }
    expect(roomSeats(null, [person]).shown).toEqual([{ name: 'A', look: 'plain' }])
    expect(roomSeats(testQueue({ entries: [unknownEntry] }), []).shown[0]?.look).toBe('plain')
  })
})

describe('othersWithoutManager', () => {
  const person = (user_id: string, role: Participant['role'], is_currently_present = true): Participant => ({ user_id, role, display_name: user_id, is_currently_present, hand_raised_at: null })

  it('counts who stays only when the last manager is known to leave', () => {
    const students = [person('a', 'student'), person('b', 'student', false)]
    expect(othersWithoutManager([person('t', 'teacher'), ...students], 't')).toBe(1)
    expect(othersWithoutManager([person('t', 'teacher'), person('s', 'supervisor'), ...students], 't')).toBeNull()
    expect(othersWithoutManager(students, 't')).toBeNull()
  })
})
