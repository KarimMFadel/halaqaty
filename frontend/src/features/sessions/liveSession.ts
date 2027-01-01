import { useSyncExternalStore } from 'react'
import { api, apiBase, authHeaders, unwrap, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import { authState, onSessionClosed } from '@/auth/store'
import { voiceGate } from '@/lib/voiceGate'
import { realtime, type RealtimeEvent } from '@/realtime/realtime'
import { decodeSessionEvent, type Participant, type SessionEvent } from './events'
import { LivekitMediaSession } from './livekitMediaSession'
import type { MediaChange, MediaSession } from './mediaSession'
import { microphoneDisclosure } from './microphoneDisclosure'
import { isManager, othersWithoutManager, presentPeople, withEvent } from './participants'
import { QueueStore, type QueueView } from './queueStore'

/** Why the microphone is closed, or did not open. */
export type MicrophoneNotice =
  | 'muted' | 'openFailed' | 'noDevice' | 'denied' | 'blocked' | 'voiceMessage' | 'refusedOffline' | 'refusedVoiceMessage'

export interface LiveView {
  /** `loading`: entering, or coming back after a lost connection. */
  status: 'idle' | 'loading' | 'connected' | 'error' | 'ended'
  sessionId: string | null
  circleId: string | null
  session: Schema<'Session'> | null
  userId: string | null
  /** Why `error` shows. `tooEarly`, `removed` and `refused` cannot be retried. */
  problem: 'lost' | 'timedOut' | 'elsewhere' | 'locked' | 'full' | 'tooEarly' | 'removed' | 'refused' | null
  participants: Participant[]
  isLocked: boolean
  isModerator: boolean
  hasActionError: boolean
  /** The sound of the room is connected. */
  isAudioLive: boolean
  isSoundBlocked: boolean
  isMicrophoneOn: boolean
  isMicrophonePending: boolean
  asksDisclosure: boolean
  isVoiceBusy: boolean
  notice: MicrophoneNotice | null
  speakRequest: { id: string; role: Participant['role'] } | null
  /** People asked to speak a moment ago. */
  asked: ReadonlySet<string>
  /** The server is being told about leaving or ending. */
  isDeparting: boolean
  queue: QueueView | null
}

const idle: LiveView = {
  status: 'idle', sessionId: null, circleId: null, session: null, userId: null, problem: null, participants: [], isLocked: false,
  isModerator: false, hasActionError: false, isAudioLive: false, isSoundBlocked: false, isMicrophoneOn: false,
  isMicrophonePending: false, asksDisclosure: false, isVoiceBusy: false, notice: null, speakRequest: null,
  asked: new Set(), isDeparting: false, queue: null,
}

/** Leaving waits this long for the server, and never longer. */
const departureWait = 3_000
const enterLimit = 30_000
const speakRequestLifetime = 20_000
const askAgainAfter = 15_000
/** The shared connection also reopens for another page, which nobody needs to see. */
const quietReconnect = 2_000
/** After this long without a connection the person is offered to try again. */
const reconnectLimit = 12_000
const peopleRefreshDelay = 1_000
/** Some changes come with no event: a role given meanwhile, and a graded turn for the other students. */
const rereadEvery = 10_000

const isInside = (view: LiveView) => view.session !== null && (view.status === 'connected' || view.status === 'loading' || (view.status === 'error' && view.problem === 'lost'))
/** Whether the person is in the room, also while it reconnects, so that leaving asks first. */
export const asksBeforeLeaving = isInside

const at = (sessionId: string) => ({ params: { path: { sessionId } } })
const within = <T>(promise: Promise<T>, milliseconds: number) =>
  Promise.race([promise, new Promise<never>((_, reject) => setTimeout(() => reject(new Error('timeout')), milliseconds))])
const statusOf = (error: unknown) => (error instanceof ApiError ? error.status : null)

/**
 * The one live session of this tab. It lives outside React, so the sound and
 * the microphone go on while the person opens other pages.
 */
export class LiveSession {
  view: LiveView = idle
  queue: QueueStore | null = null
  private readonly listeners = new Set<() => void>()
  private attempt = 0
  private microphoneAttempt = 0
  private departure: Promise<unknown> | null = null
  private follows: (() => void)[] = []
  private lastEvent = ''
  /** Grows with every change of `participants`. */
  private peopleVersion = 0
  private readonly seenRequests = new Set<string>()
  private readonly timers = new Map<string, ReturnType<typeof setTimeout>>()
  /** The sound is coming back after a drop. */
  private isSoundAway = false
  private leaveHeaders: Record<string, string> = {}

  constructor(private readonly media: MediaSession) {
    media.onChange((change) => this.followMedia(change))
    onSessionClosed(() => void this.leave())
    voiceGate.register(() => this.closeForVoice())
    voiceGate.subscribe(() => this.followVoiceGate())
    addEventListener('pagehide', () => this.leaveWithPage())
    addEventListener('beforeunload', (event) => isInside(this.view) && event.preventDefault())
    document.addEventListener('visibilitychange', () => (document.hidden ? void this.keepLeaveHeaders() : this.rereadQueue()))
  }

  subscribe = (listener: () => void) => {
    this.listeners.add(listener)
    return () => void this.listeners.delete(listener)
  }
  read = () => this.view

  // Entering ---------------------------------------------------------------

  /** Joins a session, or starts it first. The room that was open must be left before. */
  async enter({ sessionId, circleId, starts }: { sessionId: string; circleId: string; starts: boolean }) {
    this.forget()
    this.set({ ...idle, status: 'loading', sessionId, circleId, userId: authState().user?.id ?? null, isVoiceBusy: voiceGate.isBusy() })
    await this.connect(starts)
  }

  /** Tries again after a lost connection or a failed entry. */
  retry = () => this.connect(this.view.session === null && this.startsNext)
  private startsNext = false

  private async connect(starts: boolean) {
    const { sessionId } = this.view
    if (!sessionId) return
    this.startsNext = starts
    const attempt = ++this.attempt
    const isAbandoned = () => attempt !== this.attempt
    this.unfollow()
    this.dismissSpeakRequest()
    this.set({ status: 'loading', problem: null, notice: null })
    this.after('enter', enterLimit, () => void this.giveUpEntering())
    try {
      await this.closeMicrophone()
      // A departure that arrives after this join would undo it.
      if (this.departure) await within(this.departure, departureWait).catch(() => {})
      if (isAbandoned()) return
      this.departure = null
      const entry = await unwrap(starts ? api.POST('/sessions/{sessionId}/start', at(sessionId)) : api.POST('/sessions/{sessionId}/join', at(sessionId)))
      if (isAbandoned()) return
      this.startsNext = false
      this.set({ isAudioLive: false })
      await this.media.connect(entry.media_connection)
      if (isAbandoned()) {
        // A newer attempt replaces this sound itself.
        if (!isInside(this.view) && this.view.status !== 'loading') await this.media.disconnect()
        return
      }
      this.isSoundAway = false
      this.set({ isAudioLive: true, isSoundBlocked: this.media.state.isSoundBlocked })
      const participants = await this.loadPeople(sessionId)
      if (isAbandoned()) return
      this.cancel('enter')
      this.lastEvent = ''
      const me = participants.find((person) => person.user_id === this.view.userId)
      this.set({
        status: 'connected', session: entry.session, participants, isLocked: entry.session.is_locked,
        isModerator: entry.is_moderator && (!me || isManager(me)), hasActionError: false,
      })
      this.openQueue(sessionId)
      this.follow(sessionId)
      void this.keepLeaveHeaders()
    } catch (error) {
      if (!isAbandoned()) await this.failEntering(error, sessionId)
    } finally {
      if (!isAbandoned()) this.cancel('enter')
    }
  }

  private async failEntering(error: unknown, sessionId: string) {
    const attempt = this.attempt
    // A conflict alone does not say whether the session ended, is locked or is full.
    const listed = statusOf(error) === 409 && !(error as ApiError).code.includes('TOO_EARLY') ? await this.listed(sessionId) : null
    if (attempt !== this.attempt) return
    if (listed?.status === 'ended') return this.showEnded()
    const problem =
      listed?.status === 'active' ? (listed.is_locked ? 'locked' : 'full') :
      error instanceof ApiError && error.code === 'ERR_SESSION_TOO_EARLY' ? 'tooEarly'
      : [401, 403, 404].includes(statusOf(error) ?? 0) ? 'refused' : 'lost'
    this.set({ status: 'error', problem, isAudioLive: this.media.state.isConnected })
    // Before entering, or without access any more, there must be no sound either.
    if (problem !== 'lost' || !this.view.session) await this.stopMedia()
  }

  private async giveUpEntering() {
    this.attempt++
    const isHeard = this.view.isAudioLive && this.view.session !== null
    this.set({ status: 'error', problem: this.view.session ? 'lost' : 'timedOut' })
    if (!isHeard) await this.stopMedia()
  }

  /** The session as the circle lists it now. */
  private async listed(sessionId: string) {
    const { circleId } = this.view
    if (!circleId) return null
    try {
      const { data } = await unwrap(api.GET('/circles/{circleId}/sessions', { params: { path: { circleId } } }))
      return data?.find((session) => session.id === sessionId) ?? null
    } catch {
      return null
    }
  }

  private openQueue(sessionId: string) {
    if (!this.queue) {
      const queue = new QueueStore(sessionId, () => this.queue === queue && this.set({ queue: queue.view }), () => void this.refreshPeople(sessionId))
      this.queue = queue
      this.set({ queue: queue.view })
    }
    this.queue.setManager(this.view.isModerator)
    void this.queue.refresh()
  }

  // Following the server ----------------------------------------------------

  /** Whether the events of this session arrive. An open connection alone does not say so. */
  private get isFollowing() {
    return realtime.connected && realtime.isAccepted(`session.${this.view.sessionId}`)
  }

  private follow(sessionId: string) {
    this.follows = [
      realtime.listen((event) => this.followEvent(event)),
      realtime.subscribe(`session.${sessionId}`),
      realtime.onStatus(() => this.followConnection()),
    ]
    if (!this.isFollowing) this.awaitConnection()
    this.rereadLater()
  }

  /** Staff hear of every grade; the other students do not. */
  private rereadQueue() {
    if (this.view.status === 'connected' && !this.view.isModerator && this.view.queue?.queue?.lifecycle === 'active') void this.queue?.reread()
  }

  /** A whole school can share one address and its request limit, so this reads only what somebody looks at. */
  private rereadLater(turn = 1) {
    this.after('reread', rereadEvery, () => {
      if (this.view.status === 'connected' && !document.hidden) {
        if (turn % 2 === 0) this.refreshShownPeople()
        this.rereadQueue()
      }
      this.rereadLater(turn + 1)
    })
  }

  private unfollow() {
    this.follows.forEach((stop) => stop())
    this.follows = []
    for (const name of ['quiet', 'reconnect', 'people', 'reread']) this.cancel(name)
  }

  private followConnection() {
    if (!isInside(this.view)) return
    if (!this.isFollowing) return this.awaitConnection()
    if (!this.timers.has('quiet') && this.view.status === 'connected') return
    this.cancel('quiet')
    this.cancel('reconnect')
    void this.recover()
  }

  /** The sound plays on meanwhile, and the microphone can close but not open. */
  private awaitConnection() {
    if (this.timers.has('reconnect')) return
    this.after('quiet', quietReconnect, () => {
      this.dismissSpeakRequest()
      if (this.view.status === 'connected') this.set({ status: 'loading' })
    })
    this.after('reconnect', reconnectLimit, () => this.set({ status: 'error', problem: 'lost' }))
  }

  /** Reads what changed while events could be missed. */
  private async recover() {
    const { sessionId } = this.view
    const attempt = this.attempt
    if (!sessionId) return
    try {
      const participants = await this.loadPeople(sessionId)
      if (attempt !== this.attempt || !isInside(this.view)) return
      this.lastEvent = ''
      this.set({ participants })
      this.followRole()
      if (this.view.isAudioLive && !this.isSoundAway) this.set({ status: 'connected', problem: null, notice: this.view.notice === 'refusedOffline' ? null : this.view.notice })
      await this.queue?.refresh()
    } catch (error) {
      if (attempt !== this.attempt || !isInside(this.view)) return
      if ([401, 403, 404].includes(statusOf(error) ?? 0)) {
        this.set({ status: 'error', problem: 'refused' })
        await this.stopMedia()
      } else {
        this.set({ status: 'error', problem: 'lost' })
      }
    }
  }

  private followEvent(event: RealtimeEvent) {
    const { sessionId } = this.view
    const change = sessionId && decodeSessionEvent(event, sessionId)
    if (!change) return
    if (change.kind === 'queue') return this.queue?.apply(change.id, change.change)
    if (change.kind === 'speak') return this.showSpeakRequest(change)
    if (change.kind === 'ended') return this.showEnded()
    if (this.isRepeated(change)) return
    this.set({
      participants: withEvent(this.view.participants, change),
      ...((change.kind === 'snapshot' || change.kind === 'lock') && { isLocked: change.isLocked }),
    })
  }

  /** Delivery can repeat an event. A snapshot is the whole truth, so it always counts. */
  private isRepeated(event: SessionEvent) {
    const key = event.kind === 'snapshot' ? '' : JSON.stringify(event.kind === 'hand' ? [event.userId, event.raisedAt !== null] : event)
    const isRepeated = key !== '' && key === this.lastEvent
    this.lastEvent = key
    return isRepeated
  }

  private showSpeakRequest({ id, role }: { id: string; role: Participant['role'] }) {
    if (!this.view.isAudioLive || this.seenRequests.has(id)) return
    this.seenRequests.add(id)
    this.set({ speakRequest: { id, role } })
    this.after('speak', speakRequestLifetime, this.dismissSpeakRequest)
  }

  dismissSpeakRequest = () => {
    this.cancel('speak')
    if (this.view.speakRequest) this.set({ speakRequest: null })
  }

  private showEnded() {
    this.attempt++
    this.unfollow()
    this.queue?.close('ended')
    this.set({ status: 'ended', problem: null, isDeparting: false })
    void this.stopMedia()
  }

  private loadPeople = async (sessionId: string) =>
    (await unwrap(api.GET('/sessions/{sessionId}/participants', at(sessionId)))).data

  /** Follows the role the server shows for this person. */
  private followRole() {
    const me = this.view.participants.find((person) => person.user_id === this.view.userId)
    if (!me) return
    const isNewManager = isManager(me) && !this.view.isModerator
    this.set({ isModerator: isManager(me) })
    this.queue?.setManager(isManager(me))
    // The queue a student was given leaves out grades and requests.
    if (isNewManager) void this.queue?.reread()
  }

  // Sound and microphone ----------------------------------------------------

  private followMedia(change: MediaChange) {
    if (change === 'people') return this.after('people', peopleRefreshDelay, () => this.refreshShownPeople())
    const { isConnected, isReconnecting, isMicrophoneOn, isSoundBlocked, wasRemoved, isElsewhere } = this.media.state
    // The server drops the sound of someone who left or ended the session.
    if (!this.view.isAudioLive || this.view.isDeparting) return
    const isBack = this.isSoundAway && !isReconnecting
    this.isSoundAway = isReconnecting
    if (!isConnected) {
      this.set({ status: 'error', problem: wasRemoved ? 'removed' : isElsewhere ? 'elsewhere' : 'lost' })
      void this.stopMedia()
      return
    }
    // While it changes on this person's own press, the press says how it ended.
    const wasMuted = this.view.isMicrophoneOn && !isMicrophoneOn && !this.view.isMicrophonePending
    this.set({ isSoundBlocked, isMicrophoneOn, ...(wasMuted && { notice: 'muted' }), ...(isMicrophoneOn && { notice: null }) })
    if (isReconnecting && this.view.status === 'connected') this.set({ status: 'loading' })
    if (!isBack) return
    // The server follows only people whose sound it has, so it may have refused the events meanwhile.
    if (this.isFollowing) void this.recover()
    else realtime.askAgain()
  }

  private refreshShownPeople() {
    if (this.view.sessionId && this.view.status === 'connected') void this.refreshPeople(this.view.sessionId)
  }

  /** Reads who is here, and this person's own role. An answer that something newer overtook is read again. */
  private async refreshPeople(sessionId: string) {
    for (let attempt = 0; attempt < 3; attempt++) {
      const { peopleVersion } = this
      const participants = await this.loadPeople(sessionId).catch(() => null)
      if (!participants || this.view.sessionId !== sessionId || !isInside(this.view)) return
      if (peopleVersion !== this.peopleVersion) continue
      this.set({ participants })
      this.followRole()
      return
    }
  }

  /** Stops sending and receiving sound, and abandons a microphone that is opening. */
  private async stopMedia() {
    this.microphoneAttempt++
    this.dismissSpeakRequest()
    this.set({ isAudioLive: false, isMicrophoneOn: false, isMicrophonePending: false, isSoundBlocked: false, asksDisclosure: false, notice: null })
    await this.media.disconnect().catch(() => {})
  }

  private get canOpenMicrophone() {
    return this.view.isAudioLive && this.view.status === 'connected'
  }

  /** Opens this person's own microphone, or says why not. Only their own press may call it. */
  openMicrophone = async () => {
    const { userId } = this.view
    if (!userId || this.view.isMicrophoneOn || this.view.isMicrophonePending) return
    if (!this.canOpenMicrophone) return this.set({ notice: 'refusedOffline' })
    if (this.view.isVoiceBusy) return this.set({ notice: 'refusedVoiceMessage' })
    if (!microphoneDisclosure.isAgreed(userId)) return this.set({ asksDisclosure: true })
    const attempt = ++this.microphoneAttempt
    this.set({ isMicrophonePending: true, notice: null })
    let notice: MicrophoneNotice | null = null
    try {
      await this.media.setMicrophone(true)
      // The browser's question can stay open while the connection drops.
      if (attempt === this.microphoneAttempt && !this.canOpenMicrophone) {
        await this.media.setMicrophone(false)
        notice = 'refusedOffline'
      } else if (!this.media.state.isMicrophoneOn) notice = 'openFailed'
    } catch (error) {
      notice = await refusal(error)
      if (notice === 'denied' || notice === 'blocked') microphoneDisclosure.forget(userId)
    }
    if (attempt !== this.microphoneAttempt) {
      // Cancelled while it was opening: it must not stay open.
      if (!this.view.isMicrophoneOn && this.media.state.isMicrophoneOn) await this.media.setMicrophone(false).catch(() => {})
      return
    }
    const isMicrophoneOn = this.media.state.isMicrophoneOn
    this.set({ isMicrophonePending: false, isMicrophoneOn, notice })
    if (isMicrophoneOn) this.dismissSpeakRequest()
  }

  answerDisclosure = async (isAgreed: boolean) => {
    const { userId, asksDisclosure } = this.view
    if (!asksDisclosure || !userId) return
    this.set({ asksDisclosure: false })
    if (!isAgreed) return
    microphoneDisclosure.agree(userId)
    await this.openMicrophone()
  }

  /** Closes the microphone. If it cannot be closed, the sound is disconnected instead of staying open. */
  closeMicrophone = async () => {
    if (!this.view.isMicrophoneOn && !this.view.isMicrophonePending) return
    const attempt = ++this.microphoneAttempt
    this.set({ isMicrophonePending: true, notice: null })
    try {
      await this.media.setMicrophone(false)
      if (attempt === this.microphoneAttempt) this.set({ isMicrophonePending: false, isMicrophoneOn: this.media.state.isMicrophoneOn })
    } catch {
      if (attempt !== this.microphoneAttempt) return
      this.set({ status: 'error', problem: 'lost' })
      await this.stopMedia()
    }
  }

  private async closeForVoice() {
    const wasOn = this.view.isMicrophoneOn || this.view.isMicrophonePending
    await this.closeMicrophone()
    if (wasOn && this.view.isVoiceBusy) this.set({ notice: 'voiceMessage' })
    return !this.view.isMicrophoneOn && !this.view.isMicrophonePending
  }

  private followVoiceGate() {
    const isVoiceBusy = voiceGate.isBusy()
    if (isVoiceBusy === this.view.isVoiceBusy) return
    const { notice } = this.view
    const saysVoice = notice === 'voiceMessage' || notice === 'refusedVoiceMessage'
    this.set({ isVoiceBusy, notice: !isVoiceBusy && saysVoice ? null : notice })
  }

  unlockSound = () => this.media.unlockSound().catch(() => {})
  microphones = () => this.media.microphones()
  useMicrophone = (deviceId: string | null) => this.media.useMicrophone(deviceId)

  // Hand and moderation -----------------------------------------------------

  setHand = (isRaised: boolean) => {
    const wasSent = realtime.send({ type: isRaised ? 'cmd.raise_hand' : 'cmd.lower_hand', payload: { session_id: this.view.sessionId } })
    this.set({ hasActionError: !wasSent })
  }

  setLock = (locked: boolean) =>
    this.moderate(async (sessionId) => {
      const session = await unwrap(api.POST('/sessions/{sessionId}/lock', { ...at(sessionId), body: { locked } }))
      this.set({ isLocked: session.is_locked })
    })

  muteAll = () => this.moderate((sessionId) => unwrap(api.POST('/sessions/{sessionId}/participants/mute-all', at(sessionId))))

  mute = (userId: string) =>
    this.moderate((sessionId) => unwrap(api.POST('/sessions/{sessionId}/participants/{userId}/mute', { params: { path: { sessionId, userId } } })))

  remove = (userId: string) =>
    this.moderate((sessionId) => unwrap(api.POST('/sessions/{sessionId}/participants/{userId}/remove', { params: { path: { sessionId, userId } } })))

  askToSpeak = (userId: string) =>
    this.moderate(async (sessionId) => {
      try {
        await unwrap(api.POST('/sessions/{sessionId}/participants/{userId}/speak-request', { params: { path: { sessionId, userId } } }))
      } catch (error) {
        // Too soon: someone has just asked, so the request is there.
        if (statusOf(error) !== 429) throw error
      }
      if (this.view.sessionId !== sessionId) return
      this.set({ asked: new Set([...this.view.asked, userId]) })
      this.after(`asked:${userId}`, askAgainAfter, () => this.set({ asked: new Set([...this.view.asked].filter((id) => id !== userId)) }))
    })

  private async moderate(action: (sessionId: string) => Promise<unknown>) {
    const { sessionId, isModerator } = this.view
    if (!isModerator || !sessionId) return
    try {
      await action(sessionId)
      this.set({ hasActionError: false })
    } catch (error) {
      if (this.view.sessionId !== sessionId) return
      this.set({ hasActionError: true })
      // A refusal may mean that the role changed.
      if (statusOf(error) === 403) await this.refreshPeople(sessionId)
    }
  }

  // Leaving -----------------------------------------------------------------

  /** Who would stay without a teacher or supervisor, from a fresh list. Changes nothing on the server. */
  async othersIfLastManager(): Promise<number | null> {
    const { sessionId, isModerator, isDeparting } = this.view
    if (!sessionId || !isModerator || isDeparting) return null
    this.set({ isDeparting: true })
    const participants = await within(this.loadPeople(sessionId), departureWait).catch(() => this.view.participants)
    if (this.view.sessionId !== sessionId) return null
    this.set({ participants, isDeparting: false })
    this.followMedia('state')
    return othersWithoutManager(participants, this.view.userId)
  }

  /**
   * Tells the server that this manager leaves, unless that makes them the last
   * one after all; then returns how many would stay. A failure or a slow
   * answer never blocks leaving.
   */
  async othersLeftWithoutManager(): Promise<number | null> {
    const { sessionId, isDeparting } = this.view
    if (!sessionId || isDeparting) return null
    this.set({ isDeparting: true })
    const departure = await within(this.reportLeave(sessionId, true), departureWait).catch(() => null)
    if (this.view.sessionId !== sessionId) return null
    this.set({ isDeparting: false })
    if (!departure || departure.left || this.view.status === 'ended') return null
    this.followMedia('state')
    return departure.others_present
  }

  private reportLeave = (sessionId: string, asks: boolean) =>
    unwrap(api.POST('/sessions/{sessionId}/leave', { ...at(sessionId), body: { ask_if_last_manager: asks } }))

  /** Leaves the room, or closes what is left of it. Safe to repeat. */
  leave = async () => {
    const { sessionId, status, session, problem } = this.view
    if (!sessionId) return
    this.forget()
    // Leaving is about the person, not this tab: the room they opened elsewhere goes on.
    if (status !== 'ended' && problem !== 'elsewhere' && (session || status === 'loading')) this.departure = this.reportLeave(sessionId, false).catch(() => {})
    await this.stopMedia()
  }

  /** For a list that is read next: the server has counted this person out, or took too long. */
  departed = () => (this.departure ? within(this.departure, departureWait).catch(() => {}) : Promise.resolve())

  /** Forgets the room at once, so nothing of it answers later. */
  private forget() {
    this.attempt++
    this.unfollow()
    this.queue?.close()
    this.queue = null
    this.timers.forEach(clearTimeout)
    this.timers.clear()
    this.set(idle)
  }

  endSession = () =>
    this.moderate(async (sessionId) => {
      this.set({ isDeparting: true })
      try {
        await unwrap(api.POST('/sessions/{sessionId}/end', at(sessionId)))
      } catch (error) {
        // Someone else, or a time limit, ended it first.
        if (statusOf(error) !== 409) {
          this.set({ isDeparting: false })
          this.followMedia('state')
          throw error
        }
      }
      if (this.view.sessionId === sessionId) this.showEnded()
    })

  /** A closing page cannot wait for a token, so the headers are kept ready in memory. */
  private async keepLeaveHeaders() {
    if (isInside(this.view)) this.leaveHeaders = await authHeaders().catch(() => this.leaveHeaders)
  }

  private leaveWithPage() {
    const { sessionId } = this.view
    if (!sessionId || !isInside(this.view)) return
    void fetch(`${apiBase}/sessions/${sessionId}/leave`, {
      method: 'POST',
      keepalive: true,
      headers: { ...this.leaveHeaders, 'Content-Type': 'application/json' },
      body: '{}',
    }).catch(() => {})
    this.forget()
    void this.stopMedia()
  }

  // -------------------------------------------------------------------------

  private after(name: string, milliseconds: number, run: () => void) {
    this.cancel(name)
    this.timers.set(name, setTimeout(() => {
      this.timers.delete(name)
      run()
    }, milliseconds))
  }

  private cancel(name: string) {
    clearTimeout(this.timers.get(name))
    this.timers.delete(name)
  }

  private set(change: Partial<LiveView>) {
    if (change.participants) this.peopleVersion++
    this.view = { ...this.view, ...change }
    this.listeners.forEach((listener) => listener())
  }
}

async function refusal(error: unknown): Promise<MicrophoneNotice> {
  const name = (error as Error).name
  if (name === 'NotFoundError' || name === 'OverconstrainedError') return 'noDevice'
  if (name !== 'NotAllowedError' && name !== 'SecurityError') return 'openFailed'
  // Not every browser can tell whether it will ask again.
  const permission = await navigator.permissions?.query({ name: 'microphone' as PermissionName }).catch(() => null)
  return permission?.state === 'denied' ? 'blocked' : 'denied'
}

export const liveSession = new LiveSession(new LivekitMediaSession())

export const useLiveSession = () => useSyncExternalStore(liveSession.subscribe, liveSession.read)

export const raisedHands = (people: Participant[]) => presentPeople(people).filter((person) => person.hand_raised_at !== null).length
