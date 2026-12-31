import { useMutation, useQueryClient } from '@tanstack/react-query'
import { ArrowUp, FileText, ImageIcon, Mic, Paperclip, Square, X } from 'lucide-react'
import { useEffect, useMemo, useRef, useState, type ClipboardEvent, type KeyboardEvent } from 'react'
import { useLocale, type Text } from '@/i18n/locale'
import { Button, IconButton, Menu } from '@/ui'
import { fitImage, mediaKindOf, mediaProblem, upload, type MediaKind } from './attachments'
import { historyKey, isAccessLost, newKey, postMessage, sendTyping, type Conversation } from './conversation'
import { addMessage, type History } from './history'
import { VoicePlayer } from './MediaContent'
import { sendText, type Quote } from './outbox'
import { isSendable, maxTextLength, textLength } from './rules'
import { useDraft } from './useConversation'
import { useVoiceRecorder, type RecorderState } from './useVoiceRecorder'
import { minutesAndSeconds, retryText } from './words'

/** Repeats the typing signal before the five seconds of the last one end. */
const typingEvery = 4_000

interface ComposerProps {
  conversation: Conversation
  quote: Quote | null
  onQuoteUsed: () => void
  attachment: File | null
  onAttach: (file: File | null) => void
}

/** Writes a text, records a voice message, or sends a chosen image or PDF. */
export function Composer({ conversation, quote, onQuoteUsed, attachment, onAttach }: ComposerProps) {
  const { t, pick } = useLocale()
  const recorder = useVoiceRecorder()
  // First, whatever else is waiting: an open microphone always shows its stop button.
  if (recorder.state.phase === 'recording') return <RecordingPanel state={recorder.state} onStop={recorder.stop} />
  if (attachment) return <AttachmentPanel key={attachment.name + attachment.lastModified} conversation={conversation} file={attachment} onDone={() => onAttach(null)} />
  if (recorder.state.phase === 'recorded') return <VoicePanel conversation={conversation} {...recorder.state.note} onDone={recorder.reset} />
  const problem = recorderProblems[recorder.state.phase]
  return (
    <div className="border-t border-line p-2 sm:p-3">
      {problem && <p role="alert" className="px-2 pb-2 text-sm text-danger">{pick(problem)}</p>}
      <TextRow conversation={conversation} quote={quote} onQuoteUsed={onQuoteUsed} onAttach={onAttach}>
        <AttachMenu onAttach={onAttach} />
        <IconButton icon={Mic} label={t('تسجيل رسالة صوتية', 'Record voice note')} onClick={() => void recorder.start()} disabled={recorder.state.phase === 'asking'} />
      </TextRow>
    </div>
  )
}

const recorderProblems: Partial<Record<RecorderState['phase'], Text>> = {
  denied: ['يتطلب التسجيل إذن الميكروفون. اسمح به من إعدادات المتصفح.', 'Recording needs microphone permission. Allow it in the browser settings.'],
  failed: ['تعذر التسجيل', 'Recording failed'],
}

function TextRow({ conversation, quote, onQuoteUsed, onAttach, children }: Omit<ComposerProps, 'attachment'> & { children: React.ReactNode }) {
  const { t } = useLocale()
  const [text, setText] = useDraft(conversation)
  const input = useRef<HTMLTextAreaElement>(null)
  const signalTyping = useTypingSignal(conversation)
  const length = textLength(text)

  // The box grows with the text, up to the height the class sets.
  useEffect(() => {
    const box = input.current
    if (!box) return
    box.style.height = 'auto'
    box.style.height = `${box.scrollHeight + 2}px`
  }, [text])
  useEffect(() => {
    if (quote) input.current?.focus()
  }, [quote])

  const send = () => {
    if (!isSendable(text)) return
    sendText(conversation, text, quote ?? undefined)
    setText('')
    signalTyping('')
    onQuoteUsed()
    input.current?.focus()
  }
  const onKeyDown = (event: KeyboardEvent) => {
    // On a touch keyboard Enter starts a new line; the button sends.
    if (event.key !== 'Enter' || event.shiftKey || event.nativeEvent.isComposing || matchMedia('(pointer: coarse)').matches) return
    event.preventDefault()
    send()
  }
  const onPaste = (event: ClipboardEvent) => {
    const file = event.clipboardData.files[0]
    if (!file) return
    event.preventDefault()
    onAttach(file)
  }
  return (
    <>
      <div className="flex items-end gap-1">
        {children}
        <textarea
          ref={input}
          rows={1}
          dir={text ? 'auto' : undefined}
          value={text}
          aria-label={t('اكتب رسالة', 'Write a message')}
          placeholder={t('اكتب رسالة', 'Write a message')}
          aria-invalid={length > maxTextLength || undefined}
          onChange={({ target }) => { setText(target.value); signalTyping(target.value) }}
          onKeyDown={onKeyDown}
          onPaste={onPaste}
          className="max-h-40 min-h-12 min-w-0 flex-1 resize-none rounded-2xl border border-outline bg-surface px-4 py-2.5 aria-invalid:border-danger"
        />
        <IconButton icon={ArrowUp} label={t('إرسال', 'Send')} onClick={send} disabled={!isSendable(text)} className="bg-primary text-on-primary enabled:hover:bg-primary-hover disabled:hover:bg-primary" />
      </div>
      {length > maxTextLength && <p role="alert" className="px-2 pt-1 text-sm text-danger">{t('الرسالة طويلة جدًا؛ الحد الأقصى 4000 حرف', 'Message is too long; limit is 4000 characters')}</p>}
      {length >= maxTextLength * 0.8 && <p dir="ltr" className="px-2 text-end text-sm text-muted tabular-nums">{length}/{maxTextLength}</p>}
    </>
  )
}

/** Tells the others that this person writes, and that they stopped. */
function useTypingSignal(conversation: Conversation) {
  const sentAt = useRef(0)
  const { kind, id } = conversation
  useEffect(() => () => {
    if (sentAt.current) sendTyping({ kind, id }, false)
  }, [kind, id])
  return (text: string) => {
    if (text && Date.now() - sentAt.current >= typingEvery) {
      sentAt.current = Date.now()
      sendTyping(conversation, true)
    } else if (!text && sentAt.current) {
      sentAt.current = 0
      sendTyping(conversation, false)
    }
  }
}

function AttachMenu({ onAttach }: { onAttach: (file: File) => void }) {
  const { t } = useLocale()
  const input = useRef<HTMLInputElement>(null)
  const choose = (accept: string) => {
    if (!input.current) return
    input.current.accept = accept
    input.current.click()
  }
  return (
    <div className="[&_[role=menu]]:start-0 [&_[role=menu]]:end-auto [&_[role=menu]]:top-auto [&_[role=menu]]:bottom-full">
      <Menu
        label={t('إرفاق', 'Attach')}
        icon={Paperclip}
        items={[
          { label: t('إرفاق صورة', 'Attach photo'), icon: ImageIcon, onSelect: () => choose('image/jpeg,image/png') },
          { label: t('إرفاق ملف PDF', 'Attach PDF file'), icon: FileText, onSelect: () => choose('application/pdf') },
        ]}
      />
      <input
        ref={input}
        type="file"
        hidden
        aria-label={t('إرفاق', 'Attach')}
        onChange={({ target }) => {
          const file = target.files?.[0]
          target.value = ''
          if (file) onAttach(file)
        }}
      />
    </div>
  )
}

/** Uploads a file and sends it as one message. A retry goes on from the step that failed, with the same key. */
function useSendMedia(conversation: Conversation, onDone: () => void) {
  const client = useQueryClient()
  const [percent, setPercent] = useState(0)
  const [attempt] = useState<{ key: string; uploadId?: string }>(() => ({ key: newKey() }))
  const canceller = useRef<AbortController>(undefined)
  useEffect(() => () => canceller.current?.abort(), [])
  const send = useMutation({
    mutationFn: async ({ kind, file, seconds }: { kind: MediaKind; file: File; seconds?: number }) => {
      canceller.current = new AbortController()
      setPercent(attempt.uploadId ? 100 : 0)
      attempt.uploadId ??= await upload({ conversation, kind, file: kind === 'image' ? await fitImage(file) : file, seconds, onProgress: setPercent, signal: canceller.current.signal })
      return postMessage(conversation, { message_type: kind, upload_id: attempt.uploadId }, attempt.key)
    },
    onSuccess: (message) => {
      client.setQueryData<History>(historyKey(conversation), (history) => history && addMessage(history, message))
      onDone()
    },
    onError: (error) => isAccessLost(error) && client.invalidateQueries({ queryKey: historyKey(conversation) }),
  })
  // Once uploaded, the message itself is on its way and cannot be called back.
  return { send, percent, isPosting: send.isPending && percent >= 100 }
}

function Progress({ percent }: { percent: number }) {
  const { t } = useLocale()
  const isUploaded = percent >= 100
  return (
    <div role="status" className="flex items-center gap-3 text-sm">
      <progress value={percent} max={100} aria-label={t('جارٍ الرفع', 'Uploading')} className="h-2 flex-1 accent-primary" />
      {isUploaded ? t('جارٍ إرفاق الرسالة...', 'Attaching...') : `${t('جارٍ الرفع', 'Uploading')} ${percent}%`}
    </div>
  )
}

function AttachmentPanel({ conversation, file, onDone }: { conversation: Conversation; file: File; onDone: () => void }) {
  const { t, pick } = useLocale()
  const { send, percent, isPosting } = useSendMedia(conversation, onDone)
  const checked = useMemo(() => {
    try {
      return { kind: mediaKindOf(file) }
    } catch (error) {
      return { problem: mediaProblem(error, 'file') }
    }
  }, [file])
  const { kind } = checked
  const preview = useObjectUrl(file)
  const problem = checked.problem ?? (send.isError && kind ? mediaProblem(send.error, kind) : undefined)
  return (
    <div className="flex flex-col gap-2 border-t border-line p-3">
      <div className="flex items-center gap-3">
        {kind === 'image' && preview ? <img src={preview} alt="" className="size-20 rounded-lg object-cover" /> : <FileText className="size-10 shrink-0 text-primary" aria-hidden />}
        <p className="min-w-0 flex-1 truncate font-semibold"><bdi>{file.name}</bdi></p>
      </div>
      {send.isPending && <Progress percent={percent} />}
      {problem && <p role="alert" className="text-danger">{pick(problem.text)}</p>}
      <div className="flex justify-end gap-2">
        <Button variant="text" onClick={onDone} disabled={isPosting}>{t('إلغاء', 'Cancel')}</Button>
        {kind && (!problem || problem.canRetry) && (
          <Button onClick={() => send.mutate({ kind, file })} busy={send.isPending}>{problem ? pick(retryText) : t('إرسال', 'Send')}</Button>
        )}
      </div>
    </div>
  )
}

function useObjectUrl(file: File) {
  const [url, setUrl] = useState<string>()
  useEffect(() => {
    const made = URL.createObjectURL(file)
    setUrl(made)
    return () => URL.revokeObjectURL(made)
  }, [file])
  return url
}

function RecordingPanel({ state, onStop }: { state: Extract<RecorderState, { phase: 'recording' }>; onStop: () => void }) {
  const { t } = useLocale()
  return (
    <div className="flex items-center gap-3 border-t border-line p-3">
      <span className="flex items-center gap-2 text-danger"><span aria-hidden className="size-3 animate-pulse rounded-full bg-danger" /><span role="status">{t('جارٍ التسجيل', 'Recording')}</span></span>
      <span role="timer" aria-label={t('مدة التسجيل', 'Recording duration')} className="tabular-nums">{minutesAndSeconds(state.seconds)}</span>
      <span aria-hidden className="flex h-10 min-w-0 flex-1 items-center justify-end gap-0.5 overflow-hidden">
        {state.levels.map((level, index) => <span key={index} className="w-1 shrink-0 rounded-full bg-primary" style={{ height: `${Math.max(level * 100, 8)}%` }} />)}
      </span>
      <Button variant="danger" icon={Square} onClick={onStop}><span className="max-sm:sr-only">{t('إيقاف التسجيل', 'Stop recording')}</span></Button>
    </div>
  )
}

function VoicePanel({ conversation, file, seconds, onDone }: { conversation: Conversation; file: File; seconds: number; onDone: () => void }) {
  const { t, pick } = useLocale()
  const { send, percent, isPosting } = useSendMedia(conversation, onDone)
  const url = useObjectUrl(file)
  const problem = send.isError ? mediaProblem(send.error, 'voice') : undefined
  return (
    <div className="flex flex-col gap-2 border-t border-line p-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <VoicePlayer load={async () => url ?? ''} seconds={seconds} playLabel={t('استماع', 'Preview')} />
        <div className="ms-auto flex flex-wrap gap-2">
          <IconButton icon={X} label={t('تجاهل التسجيل', 'Discard recording')} onClick={onDone} disabled={isPosting} />
          {(!problem || problem.canRetry) && (
            <Button onClick={() => send.mutate({ kind: 'voice', file, seconds })} busy={send.isPending}>{problem ? pick(retryText) : t('إرسال التسجيل', 'Send recording')}</Button>
          )}
        </div>
      </div>
      {send.isPending && <Progress percent={percent} />}
      {problem && <p role="alert" className="text-danger">{t('تعذر إرسال التسجيل', 'Could not send the recording')}. {pick(problem.text)}</p>}
    </div>
  )
}
