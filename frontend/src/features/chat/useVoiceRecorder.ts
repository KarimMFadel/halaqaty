import { useEffect, useEffectEvent, useRef, useState } from 'react'
import { voiceGate } from '@/lib/voiceGate'
import { maxVoiceSeconds } from './attachments'
import { usePageVisible } from './useConversation'

/**
 * Formats the server accepts, in order of choice. MP4 is last, for browsers with
 * nothing else: Chrome writes its first packet without a length, and the server
 * refuses such a file.
 */
const formats = ['audio/webm;codecs=opus', 'audio/ogg;codecs=opus', 'audio/mp4']
/** The server rounds the length up and refuses more than the limit, so the last second is left out. */
const stopAt = maxVoiceSeconds - 1
const sampleEvery = 100
const shownSamples = 60

export interface VoiceNote { file: File; seconds: number }

export type RecorderState =
  | { phase: 'idle' | 'asking' | 'denied' | 'failed' }
  | { phase: 'recording'; seconds: number; levels: number[] }
  | { phase: 'recorded'; note: VoiceNote }

/** Records one voice message. The live room's microphone stays closed meanwhile (F-020). */
export function useVoiceRecorder() {
  const [state, setState] = useState<RecorderState>({ phase: 'idle' })
  const running = useRef<MediaRecorder | null>(null)
  const isGone = useRef(false)
  const isVisible = usePageVisible()

  const stop = () => {
    if (running.current?.state === 'recording') running.current.stop()
  }

  const start = async () => {
    if (state.phase === 'asking' || state.phase === 'recording') return
    setState({ phase: 'asking' })
    let stream: MediaStream
    try {
      stream = await navigator.mediaDevices.getUserMedia({ audio: true })
    } catch (error) {
      setState({ phase: (error as Error).name === 'NotAllowedError' ? 'denied' : 'failed' })
      return
    }
    const giveBack = await voiceGate.acquire()
    const release = () => {
      stream.getTracks().forEach((track) => track.stop())
      giveBack?.()
    }
    const format = formats.find((type) => MediaRecorder.isTypeSupported(type))
    if (isGone.current || !giveBack || !format) {
      release()
      setState({ phase: 'failed' })
      return
    }
    running.current = record(stream, format, release)
  }

  const record = (stream: MediaStream, format: string, release: () => void) => {
    const recorder = new MediaRecorder(stream, { mimeType: format })
    const parts: Blob[] = []
    const meter = soundMeter(stream)
    const startedAt = performance.now()
    const elapsed = () => (performance.now() - startedAt) / 1_000
    let levels: number[] = []
    setState({ phase: 'recording', seconds: 0, levels })

    const clock = setInterval(() => {
      levels = [...levels, meter.level()].slice(-shownSamples)
      setState({ phase: 'recording', seconds: Math.floor(elapsed()), levels })
      if (elapsed() >= stopAt) stop()
    }, sampleEvery)
    recorder.ondataavailable = ({ data }) => parts.push(data)
    recorder.onstop = () => {
      const seconds = Math.min(Math.max(Math.ceil(elapsed()), 1), maxVoiceSeconds)
      clearInterval(clock)
      meter.close()
      release()
      running.current = null
      const type = format.split(';')[0] ?? format
      const file = new File(parts, `voice.${type === 'audio/mp4' ? 'm4a' : type.slice('audio/'.length)}`, { type })
      if (!isGone.current) setState(file.size > 0 ? { phase: 'recorded', note: { file, seconds } } : { phase: 'failed' })
    }
    recorder.start()
    return recorder
  }

  const onHidden = useEffectEvent(stop)
  // As in the app: what was recorded so far is kept when the person leaves.
  useEffect(() => {
    if (!isVisible) onHidden()
  }, [isVisible])
  useEffect(() => {
    isGone.current = false
    return () => {
      isGone.current = true
      running.current?.stop() // Its stop event closes the microphone.
    }
  }, [])

  return { state, start, stop, reset: () => setState({ phase: 'idle' }) }
}

/** Reads how loud the microphone is now, from 0 to 1. */
function soundMeter(stream: MediaStream) {
  const context = new AudioContext()
  const analyser = context.createAnalyser()
  context.createMediaStreamSource(stream).connect(analyser)
  const samples = new Float32Array(analyser.fftSize)
  return {
    level() {
      analyser.getFloatTimeDomainData(samples)
      const power = samples.reduce((sum, sample) => sum + sample * sample, 0) / samples.length
      const decibels = 10 * Math.log10(power || 1e-6)
      return Math.min(Math.max((decibels + 60) / 60, 0), 1)
    },
    close: () => void context.close(),
  }
}
