import type { Schema } from '@/api/client'

/** What a live session needs from its sound, whatever provider carries it (ADR-015). */
export interface MediaSession {
  /** Joins the sound. Sound that already plays goes on until its replacement is ready. */
  connect(connection: Schema<'MediaConnection'>): Promise<void>
  /** Closes the microphone first, then leaves. Safe to repeat. */
  disconnect(): Promise<void>
  setMicrophone(isOn: boolean): Promise<void>
  /** Plays the sound the browser held back. Call it from a press. */
  unlockSound(): Promise<void>
  microphones(): Promise<MediaDeviceInfo[]>
  /** Null is the browser's own choice. */
  useMicrophone(deviceId: string | null): Promise<void>
  onChange(listener: (change: MediaChange) => void): void
  readonly state: MediaState
}

/** `people`: someone's sound came or went. `state`: this person's own did. */
export type MediaChange = 'state' | 'people'

export interface MediaState {
  isConnected: boolean
  /** The connection dropped and is coming back by itself: nothing is heard meanwhile. */
  isReconnecting: boolean
  isMicrophoneOn: boolean
  /** The server ended the sound because staff removed this person. */
  wasRemoved: boolean
  /** The same person entered from another tab or device, which has the sound now. */
  isElsewhere: boolean
  /** The browser plays nothing until the person presses something. */
  isSoundBlocked: boolean
}

export const silent: MediaState = { isConnected: false, isReconnecting: false, isMicrophoneOn: false, wasRemoved: false, isElsewhere: false, isSoundBlocked: false }
