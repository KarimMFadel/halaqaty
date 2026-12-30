import { useSyncExternalStore } from 'react'

/**
 * Lets a voice message ask for the sound without knowing about live sessions
 * (F-020 FR-017). Whatever must stay quiet meanwhile, such as the live room's
 * microphone, registers a way to close itself and must not reopen while busy.
 */
const quieters = new Set<() => Promise<boolean>>()
const listeners = new Set<() => void>()
let held = 0

const change = (by: number) => {
  held += by
  listeners.forEach((listener) => listener())
}

const subscribe = (listener: () => void) => {
  listeners.add(listener)
  return () => void listeners.delete(listener)
}

export const voiceGate = {
  isBusy: () => held > 0,
  subscribe,
  /** Registers what closes something and says whether it is confirmed closed. */
  register(quiet: () => Promise<boolean>) {
    quieters.add(quiet)
    return () => void quieters.delete(quiet)
  },
  /** Returns the call that gives the sound back, or null when something stayed open. */
  async acquire(): Promise<(() => void) | null> {
    change(1) // Held before closing, so nothing reopens while it closes.
    let released = false
    const release = () => {
      if (released) return
      released = true
      change(-1)
    }
    const closed = await Promise.all([...quieters].map((quiet) => quiet().catch(() => false)))
    if (closed.every(Boolean)) return release
    release()
    return null
  },
}

export const useVoiceGateBusy = () => useSyncExternalStore(subscribe, voiceGate.isBusy)
