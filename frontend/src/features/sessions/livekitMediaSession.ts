import type { AudioCaptureOptions, RemoteTrack, Room } from 'livekit-client'
import { silent, type MediaChange, type MediaSession, type MediaState } from './mediaSession'

// A recitation is judged by its sound, so nothing may clean it up: the same
// capture and bitrate as mobile/lib/features/sessions/data/livekit_media_session.dart.
const rawCapture: AudioCaptureOptions = {
  autoGainControl: false,
  echoCancellation: false,
  noiseSuppression: false,
  voiceIsolation: false,
  channelCount: 1,
}
const recitationBitrate = 48_000
/** A dead network must not keep the microphone. */
const closeWithin = 2_000

/** Loaded with the first room, because most visits never open one. */
const loadLivekit = () => import('livekit-client')
type Livekit = Awaited<ReturnType<typeof loadLivekit>>

/** The only file that knows LiveKit (ADR-015). */
export class LivekitMediaSession implements MediaSession {
  state: MediaState = silent
  private room: Room | null = null
  private leaving: Promise<void> | null = null
  private deviceId: string | null = null
  private readonly listeners = new Set<(change: MediaChange) => void>()
  private readonly speakers = document.createElement('div')

  onChange(listener: (change: MediaChange) => void) {
    this.listeners.add(listener)
  }

  async connect({ endpoint, credential }: { endpoint: string; credential: string }) {
    await this.leaving
    const livekit = await loadLivekit()
    // Its own messages name the room and the person (ADR-015 keeps those out of logs).
    livekit.setLogLevel('silent')
    const room = new livekit.Room({
      audioCaptureDefaults: this.capture,
      publishDefaults: { audioPreset: { maxBitrate: recitationBitrate }, stopMicTrackOnMute: true },
      disconnectOnPageLeave: false, // The live session decides what leaving the page means.
    })
    const earlier = this.room
    this.room = room
    this.listen(room, livekit)
    try {
      await room.connect(endpoint, credential)
    } catch (error) {
      if (this.room === room) this.room = earlier
      room.removeAllListeners()
      await room.disconnect()
      throw error
    }
    earlier?.removeAllListeners()
    await earlier?.disconnect()
    if (this.room !== room) return void room.disconnect()
    this.update({ isConnected: true, isReconnecting: false, isMicrophoneOn: false, wasRemoved: false, isElsewhere: false, isSoundBlocked: !room.canPlaybackAudio })
  }

  disconnect() {
    this.leaving ??= this.close().finally(() => (this.leaving = null))
    return this.leaving
  }

  private async close() {
    const room = this.room
    this.room = null
    if (!room) return
    room.removeAllListeners()
    // Others must stop hearing this person before anything can go wrong.
    await Promise.race([
      room.localParticipant.setMicrophoneEnabled(false).catch(() => {}),
      new Promise((resolve) => setTimeout(resolve, closeWithin)),
    ])
    room.localParticipant.trackPublications.forEach(({ track }) => track?.stop())
    this.update({ ...silent })
    await room.disconnect()
    this.speakers.replaceChildren()
  }

  async setMicrophone(isOn: boolean) {
    if (!this.room) throw new Error('no-room')
    await this.room.localParticipant.setMicrophoneEnabled(isOn, this.capture)
    // The person's own press counts at once, also while the sound comes back.
    this.update({ isMicrophoneOn: this.room?.localParticipant.isMicrophoneEnabled ?? false })
  }

  async unlockSound() {
    await this.room?.startAudio()
  }

  async microphones() {
    const { Room } = await loadLivekit()
    return Room.getLocalDevices('audioinput', false)
  }

  async useMicrophone(deviceId: string | null) {
    this.deviceId = deviceId
    await this.room?.switchActiveDevice('audioinput', deviceId ?? 'default')
  }

  private get capture(): AudioCaptureOptions {
    return this.deviceId ? { ...rawCapture, deviceId: this.deviceId } : rawCapture
  }

  private listen(room: Room, { DisconnectReason, RoomEvent }: Livekit) {
    const readMicrophone = () => this.room === room && this.readMicrophone()
    const beAway = () => this.room === room && this.update({ isReconnecting: true })
    const announcePeople = () => this.room === room && this.notify('people')
    room
      .on(RoomEvent.LocalTrackPublished, readMicrophone)
      .on(RoomEvent.LocalTrackUnpublished, readMicrophone)
      .on(RoomEvent.TrackMuted, readMicrophone)
      .on(RoomEvent.TrackUnmuted, readMicrophone)
      .on(RoomEvent.Reconnecting, beAway)
      .on(RoomEvent.SignalReconnecting, beAway)
      .on(RoomEvent.Reconnected, () => {
        if (this.room !== room) return
        this.update({ isReconnecting: false })
        this.readMicrophone()
      })
      .on(RoomEvent.ParticipantConnected, announcePeople)
      .on(RoomEvent.ParticipantDisconnected, announcePeople)
      .on(RoomEvent.TrackSubscribed, (track) => this.play(track))
      .on(RoomEvent.TrackUnsubscribed, (track) => track.detach().forEach((element) => element.remove()))
      .on(RoomEvent.AudioPlaybackStatusChanged, () => this.room === room && this.update({ isSoundBlocked: !room.canPlaybackAudio }))
      .on(RoomEvent.Disconnected, (reason) => {
        // Before the first connection the caller hears about the failure itself.
        if (this.room !== room || !this.state.isConnected) return
        this.room = null
        this.speakers.replaceChildren()
        this.update({
          ...silent,
          wasRemoved: reason === DisconnectReason.PARTICIPANT_REMOVED,
          isElsewhere: reason === DisconnectReason.DUPLICATE_IDENTITY,
        })
      })
  }

  private play(track: RemoteTrack) {
    if (track.kind !== 'audio') return
    this.speakers.hidden = true
    document.body.append(this.speakers)
    this.speakers.append(track.attach())
  }

  private readMicrophone() {
    // Coming back, the microphone is published again, which would look like someone else's mute.
    if (this.state.isReconnecting) return
    this.update({ isMicrophoneOn: this.room?.localParticipant.isMicrophoneEnabled ?? false })
  }

  private update(change: Partial<MediaState>) {
    this.state = { ...this.state, ...change }
    this.notify('state')
  }

  private notify(change: MediaChange) {
    this.listeners.forEach((listener) => listener(change))
  }
}
