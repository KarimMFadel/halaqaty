import { beforeEach, describe, expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import { voiceGate } from '@/lib/voiceGate'
import { LiveSession } from './liveSession'
import { silent, type MediaChange, type MediaSession } from './mediaSession'

const answers = vi.hoisted(() => ({ GET: vi.fn(), POST: vi.fn() }))
vi.mock('@/api/client', () => ({ api: answers, unwrap: (answer: unknown) => answer, apiBase: '', authHeaders: async () => ({}) }))
vi.mock('@/auth/store', () => ({ authState: () => ({ user: { id: 'me' } }), onSessionClosed: () => {} }))
vi.mock('./livekitMediaSession', async () => {
  const { silent } = await import('./mediaSession')
  return { LivekitMediaSession: class { state = silent; onChange() {} } }
})
const connection = vi.hoisted(() => ({ hear: (() => {}) as (event: unknown) => void, isAccepted: true, change: () => {}, askAgain: vi.fn() }))
vi.mock('@/realtime/realtime', () => ({
  realtime: {
    connected: true, send: () => true, subscribe: () => () => {}, isAccepted: () => connection.isAccepted, askAgain: connection.askAgain,
    onStatus: (listener: () => void) => { connection.change = listener; return () => {} },
    listen: (listener: (event: unknown) => void) => { connection.hear = listener; return () => {} },
  },
}))

class FakeMedia implements MediaSession {
  state = silent
  private listener: (change: MediaChange) => void = () => {}
  connect = vi.fn(async () => void (this.state = { ...silent, isConnected: true }))
  disconnect = vi.fn(async () => void (this.state = silent))
  setMicrophone = vi.fn(async (isMicrophoneOn: boolean) => this.become({ isMicrophoneOn }))
  unlockSound = async () => {}
  microphones = async () => []
  useMicrophone = async () => {}
  onChange(listener: (change: MediaChange) => void) { this.listener = listener }
  become(change: Partial<typeof silent>) {
    this.state = { ...this.state, ...change }
    this.listener('state')
  }
}

const person = (user_id: string, role: string) => ({ user_id, display_name: user_id, role, is_currently_present: true, hand_raised_at: null })
const refusal = (status: number, code = 'ERR_CONFLICT') => new ApiError(status, { error: { code } })

describe('LiveSession', () => {
  let media: FakeMedia
  let live: LiveSession
  let people: ReturnType<typeof person>[]
  let entry: () => unknown
  let listed: { id: string; status: string; is_locked?: boolean }
  const enter = () => live.enter({ sessionId: 's1', circleId: 'c1', starts: false })

  beforeEach(() => {
    localStorage.clear()
    connection.isAccepted = true
    listed = { id: 's1', status: 'ended' }
    people = [person('me', 'teacher'), person('a', 'student')]
    entry = () => ({ session: { id: 's1', is_locked: false }, media_connection: {}, is_moderator: true })
    answers.GET.mockImplementation(async (path: string) => {
      if (path.endsWith('/participants')) return { data: people }
      if (path.endsWith('/sessions')) return { data: [listed] }
      throw refusal(404)
    })
    answers.POST.mockReset().mockImplementation(async (path: string) => {
      if (path.endsWith('/join')) return entry()
      return path.endsWith('/leave') ? { left: false, others_present: 1 } : {}
    })
    media = new FakeMedia()
    live = new LiveSession(media)
  })
  const agreed = async () => {
    localStorage.setItem('halaqaty_microphone_disclosure_me', 'agreed')
    await enter()
    await live.openMicrophone()
  }

  it('enters with the microphone closed', async () => {
    await enter()
    expect(live.view).toMatchObject({ status: 'connected', isAudioLive: true, isMicrophoneOn: false, isModerator: true })
    expect(media.setMicrophone).not.toHaveBeenCalled()
  })

  it('gives a role this version does not know no controls of staff', async () => {
    people = [person('me', 'from_newer_server')]
    await enter()
    expect(live.view.isModerator).toBe(false)
  })

  it('shows an ended session when a refused join finds it ended', async () => {
    entry = () => { throw refusal(409) }
    await enter()
    expect(live.view.status).toBe('ended')
  })

  it.each([[true, 'locked'], [false, 'full']])('tells a locked session from a full one: %s', async (isLocked, problem) => {
    listed = { id: 's1', status: 'active', is_locked: isLocked }
    entry = () => { throw refusal(409) }
    await enter()
    expect(live.view).toMatchObject({ status: 'error', problem })
  })

  it('does not let an older list of people win over an event', async () => {
    vi.useFakeTimers()
    try {
      await enter()
      let release: () => void = () => {}
      const earlier = people
      let isFirst = true
      answers.GET.mockImplementation(async (path: string) => {
        if (!path.endsWith('/participants')) throw refusal(404)
        if (!isFirst) return { data: people }
        isFirst = false
        await new Promise<void>((resolve) => { release = resolve })
        return { data: earlier }
      })
      await vi.advanceTimersByTimeAsync(20_200)
      people = [people[0]!]
      connection.hear({ type: 'session.participant_left', event_id: 'l1', payload: { session_id: 's1', user_id: 'a' } })
      const shown = live.view.participants
      release()
      await vi.advanceTimersByTimeAsync(0)
      expect(isFirst).toBe(false)
      expect(shown).not.toBe(earlier)
      expect(live.view.participants).toEqual(people)
    } finally {
      vi.useRealTimers()
    }
  })

  it('notices a role given during the session', async () => {
    vi.useFakeTimers()
    try {
      people = [person('me', 'student')]
      entry = () => ({ session: { id: 's1', is_locked: false }, media_connection: {}, is_moderator: false })
      await enter()
      people = [person('me', 'supervisor')]
      const reads = () => answers.GET.mock.calls.filter(([path]) => path.endsWith('/queue')).length
      await vi.advanceTimersByTimeAsync(19_000)
      const before = reads()
      await vi.advanceTimersByTimeAsync(1_200)
      expect(live.view.isModerator).toBe(true)
      // Staff see more of the queue than the student was given.
      expect(reads()).toBe(before + 1)
    } finally {
      vi.useRealTimers()
    }
  })

  it.each([[409, 'ERR_SESSION_TOO_EARLY', 'tooEarly'], [403, 'ERR_FORBIDDEN', 'refused'], [0, 'ERR_NETWORK', 'lost']])('says why entering failed: %s %s', async (status, code, problem) => {
    entry = () => { throw refusal(status, code) }
    await enter()
    expect(live.view).toMatchObject({ status: 'error', problem })
    expect(media.state.isConnected).toBe(false)
  })

  it('says what the microphone does before its first use, once', async () => {
    await enter()
    await live.openMicrophone()
    expect(live.view).toMatchObject({ asksDisclosure: true, isMicrophoneOn: false })
    await live.answerDisclosure(true)
    expect(live.view.isMicrophoneOn).toBe(true)
    await live.closeMicrophone()
    await live.openMicrophone()
    expect(live.view).toMatchObject({ asksDisclosure: false, isMicrophoneOn: true })
  })

  it('asks again after a denied permission', async () => {
    localStorage.setItem('halaqaty_microphone_disclosure_me', 'agreed')
    await enter()
    media.setMicrophone.mockRejectedValueOnce(Object.assign(new Error(), { name: 'NotAllowedError' }))
    await live.openMicrophone()
    expect(live.view).toMatchObject({ notice: 'denied', isMicrophoneOn: false, isMicrophonePending: false })
    expect(localStorage).toHaveLength(0)
  })

  it('says when someone else closed the microphone, and never opens it again', async () => {
    await agreed()
    media.become({ isMicrophoneOn: false })
    expect(live.view).toMatchObject({ isMicrophoneOn: false, notice: 'muted' })
    expect(media.setMicrophone).toHaveBeenCalledTimes(1)
  })

  it('closes the microphone for a voice message', async () => {
    await agreed()
    const release = await voiceGate.acquire()
    expect(live.view).toMatchObject({ isMicrophoneOn: false, notice: 'voiceMessage' })
    await live.openMicrophone()
    expect(live.view).toMatchObject({ isMicrophoneOn: false, notice: 'refusedVoiceMessage' })
    if (typeof release === 'function') release()
    expect(live.view.notice).toBeNull()
  })

  it('disconnects the sound when the microphone cannot be closed', async () => {
    await agreed()
    media.setMicrophone.mockRejectedValueOnce(new Error())
    await live.closeMicrophone()
    expect(live.view).toMatchObject({ status: 'error', problem: 'lost', isMicrophoneOn: false })
    expect(media.disconnect).toHaveBeenCalled()
  })

  it('tells a removal from a lost connection', async () => {
    await enter()
    media.become({ isConnected: false, wasRemoved: true })
    expect(live.view).toMatchObject({ status: 'error', problem: 'removed' })
    await enter()
    media.become({ isConnected: false, wasRemoved: false })
    expect(live.view).toMatchObject({ status: 'error', problem: 'lost' })
  })

  it('leaves the room open where the person entered it again', async () => {
    await agreed()
    media.become({ isConnected: false, isMicrophoneOn: false, isElsewhere: true })
    expect(live.view).toMatchObject({ status: 'error', problem: 'elsewhere', isMicrophoneOn: false })
    answers.POST.mockClear()
    await live.leave()
    expect(answers.POST).not.toHaveBeenCalled()
    expect(live.view.status).toBe('idle')
  })

  it('does not say connected while the server refuses the events', async () => {
    vi.useFakeTimers()
    try {
      connection.isAccepted = false
      await enter()
      await vi.advanceTimersByTimeAsync(2_100)
      expect(live.view.status).toBe('loading')
      await vi.advanceTimersByTimeAsync(10_000)
      expect(live.view).toMatchObject({ status: 'error', problem: 'lost' })
      people = [...people, person('b', 'student')]
      connection.isAccepted = true
      connection.change()
      await vi.advanceTimersByTimeAsync(0)
      expect(live.view).toMatchObject({ status: 'connected', problem: null })
      expect(live.view.participants).toHaveLength(3)
    } finally {
      vi.useRealTimers()
    }
  })

  it('asks for the events again when the sound is back before them', async () => {
    await enter()
    media.become({ isReconnecting: true })
    connection.isAccepted = false
    connection.change()
    media.become({ isReconnecting: false })
    expect(connection.askAgain).toHaveBeenCalled()
  })

  it('waits while the sound comes back, and keeps the microphone', async () => {
    await agreed()
    media.become({ isReconnecting: true })
    expect(live.view).toMatchObject({ status: 'loading', isMicrophoneOn: true })
    media.become({ isReconnecting: false })
    await vi.waitFor(() => expect(live.view).toMatchObject({ status: 'connected', isMicrophoneOn: true, notice: null }))
  })

  it('counts who stays when the last manager leaves', async () => {
    await enter()
    expect(await live.othersIfLastManager()).toBe(1)
    expect(await live.othersLeftWithoutManager()).toBe(1)
    people = [...people, person('b', 'supervisor')]
    expect(await live.othersIfLastManager()).toBeNull()
    await live.leave()
    expect(live.view.status).toBe('idle')
    expect(media.state.isConnected).toBe(false)
  })

  it('shows a request to speak once, and drops it when the microphone opens', async () => {
    localStorage.setItem('halaqaty_microphone_disclosure_me', 'agreed')
    await enter()
    const request = { type: 'session.speak_requested', event_id: 'r1', payload: { session_id: 's1', requested_by_role: 'teacher' } }
    connection.hear(request)
    expect(live.view.speakRequest).toMatchObject({ role: 'teacher' })
    await live.openMicrophone()
    connection.hear(request)
    expect(live.view.speakRequest).toBeNull()
  })

  it('ends for everyone, also when someone else ended it first', async () => {
    await enter()
    answers.POST.mockRejectedValueOnce(refusal(409))
    await live.endSession()
    expect(live.view.status).toBe('ended')
    expect(media.state.isConnected).toBe(false)
  })
})
