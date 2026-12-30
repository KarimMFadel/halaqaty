import { useEffect, useEffectEvent, useRef, useState } from 'react'
import { voiceGate } from '@/lib/voiceGate'
import { isAccessLost } from './conversation'
import { usePageVisible } from './useConversation'

type Phase = 'idle' | 'loading' | 'playing' | 'paused' | 'failed' | 'denied'

/** Pauses the voice that plays now, so two never play together. */
let pauseCurrent: (() => void) | null = null
/** Counts presses on play, so one that is still loading gives way to a later one. */
let lastPlay = 0

/** Plays one voice message. `load` gives its address, asked again for each play from the start. */
export function useVoicePlayer(load: () => Promise<string>) {
  const [phase, setPhase] = useState<Phase>('idle')
  const [position, setPosition] = useState(0)
  const audio = useRef<HTMLAudioElement | null>(null)
  const giveBack = useRef<(() => void) | null>(null)
  const isGone = useRef(false)
  const isVisible = usePageVisible()

  const releaseSound = () => {
    giveBack.current?.()
    giveBack.current = null
  }

  const open = (url: string) => {
    const player = new Audio(url)
    player.ontimeupdate = () => setPosition(player.currentTime)
    player.onpause = () => {
      releaseSound()
      if (!player.ended) setPhase('paused')
    }
    player.onended = () => {
      releaseSound()
      audio.current = null
      setPosition(0)
      setPhase('idle')
    }
    audio.current = player
    return player
  }

  const play = async () => {
    if (phase === 'loading' || phase === 'playing') return
    const thisPlay = ++lastPlay
    setPhase('loading')
    pauseCurrent?.()
    try {
      const release = await voiceGate.acquire()
      if (!release) throw new Error('The microphone did not close')
      giveBack.current = release
      const player = audio.current ?? open(await load())
      if (isGone.current) return releaseSound()
      if (thisPlay !== lastPlay) {
        releaseSound()
        return setPhase('paused')
      }
      await player.play()
      if (thisPlay !== lastPlay) return player.pause()
      pauseCurrent = () => player.pause()
      setPhase('playing')
    } catch (error) {
      releaseSound()
      audio.current = null
      setPhase(isAccessLost(error) ? 'denied' : 'failed')
    }
  }
  const pause = () => audio.current?.pause()

  const onHidden = useEffectEvent(pause)
  useEffect(() => {
    if (!isVisible) onHidden()
  }, [isVisible])
  useEffect(() => {
    isGone.current = false
    return () => {
      isGone.current = true
      audio.current?.pause()
      giveBack.current?.()
    }
  }, [])

  return { phase, position, play, pause }
}
