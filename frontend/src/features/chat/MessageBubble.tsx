import { CheckCheck, CircleAlert, Eye, Hourglass, Check, Reply } from 'lucide-react'
import { useEffect, useRef, useState, type ReactNode } from 'react'
import { useLocale, type Text } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, cx, Menu, type MenuItem } from '@/ui'
import { discardSend, retrySend, type Outgoing } from './outbox'
import type { Message } from './history'
import { MediaContent } from './MediaContent'
import { deletedText, retryText, senderName } from './words'

type Status = 'pending' | 'sent' | 'delivered' | 'read'
const statuses: Partial<Record<Status, { text: Text; icon: typeof Check }>> = {
  pending: { text: ['قيد الإرسال', 'Sending'], icon: Hourglass },
  sent: { text: ['أُرسلت', 'Sent'], icon: Check },
  delivered: { text: ['تم التسليم', 'Delivered'], icon: CheckCheck },
  read: { text: ['تمت القراءة', 'Read'], icon: Eye },
}

/** The words of a quoted message above a reply. A deleted message shows no words. */
export function QuoteView({ name, preview, isDeleted }: { name?: string | null; preview?: string; isDeleted?: boolean }) {
  const { t, pick } = useLocale()
  const sender = pick(senderName(name))
  return (
    <div role="group" aria-label={t(`الرد على ${sender}`, `Reply to ${sender}`)} className="mb-1 flex min-w-0 gap-2 rounded-lg border-s-4 border-primary bg-canvas/70 px-3 py-1.5 text-sm">
      <Reply className="mt-1 size-4 shrink-0 rtl:-scale-x-100" aria-hidden />
      <div className="min-w-0">
        <p className="truncate font-semibold"><bdi>{sender}</bdi></p>
        <p dir="auto" className="line-clamp-2 text-start break-words">{isDeleted ? t('الرسالة الأصلية محذوفة', 'Original message deleted') : preview}</p>
      </div>
    </div>
  )
}

function Frame({ isOwn, children, menu }: { isOwn: boolean; children: ReactNode; menu?: ReactNode }) {
  return (
    <div className={cx('group relative flex items-start gap-1 pt-1', isOwn && 'flex-row-reverse')}>
      <div className={cx('max-w-[82%] min-w-0 rounded-2xl px-4 py-2 sm:max-w-[70%]', isOwn ? 'rounded-se-md bg-soft text-on-soft' : 'rounded-ss-md border border-line bg-surface')}>{children}</div>
      {menu}
    </div>
  )
}

function BubbleText({ text }: { text: string }) {
  return <p dir="auto" className="text-start break-words whitespace-pre-wrap text-ink">{text}</p>
}

function StatusMark({ status }: { status: Status }) {
  const { pick } = useLocale()
  const known = statuses[status]
  if (!known) return null
  const { text, icon: Icon } = known
  return <span className="inline-flex items-center gap-1"><Icon className="size-4" aria-hidden />{pick(text)}</span>
}

interface BubbleProps {
  message: Message
  isOwn: boolean
  /** Written above the message, or left out when the message before is by the same person. */
  name?: string
  /** Who read an own group message. The read mark then opens the list. */
  readers?: { name: string; readAt: string }[]
  actions: MenuItem[]
  /** Opens the menu upwards for the last messages, where there is no room below. */
  opensUp: boolean
}

export function MessageBubble({ message, isOwn, name, readers = [], actions, opensUp }: BubbleProps) {
  const { t, pick } = useLocale()
  const { time } = useDateTexts()
  const { reply_preview: quote } = message
  const menu = actions.length > 0 && (
    // The list hangs from the whole row, so it never leaves the chat on a narrow screen.
    <div className={cx(
      'shrink-0 text-muted opacity-0 group-focus-within:opacity-100 group-hover:opacity-100 has-aria-expanded:opacity-100 pointer-coarse:opacity-100 [&>div]:static',
      isOwn ? '[&_[role=menu]]:end-2' : '[&_[role=menu]]:start-2 [&_[role=menu]]:end-auto',
      opensUp && '[&_[role=menu]]:top-auto [&_[role=menu]]:bottom-12',
    )}>
      <Menu label={t('خيارات الرسالة', 'Message options')} items={actions} />
    </div>
  )
  return (
    <Frame isOwn={isOwn} menu={menu}>
      {name && <p className="text-sm font-bold text-title"><bdi>{name}</bdi></p>}
      {message.deleted_at ? <p className="text-muted italic">{pick(deletedText)}</p> : (
        <>
          {quote && <QuoteView name={quote.sender_name} preview={quote.preview} isDeleted={quote.deleted} />}
          {message.message_type === 'text' ? <BubbleText text={message.content ?? ''} /> : <MediaContent message={message} />}
        </>
      )}
      <p className="mt-0.5 flex flex-wrap items-center gap-x-3 text-sm text-muted">
        <time dateTime={message.sent_at}>{time(message.sent_at)}</time>
        {message.pinned_at && <span>{t('مثبتة', 'Pinned')}</span>}
        {isOwn && !message.deleted_at && (readers.length > 0 ? <Readers readers={readers} opensUp={opensUp} /> : <StatusMark status={message.delivery_status} />)}
      </p>
    </Frame>
  )
}

/** The read mark, and the small list of who read the message and when (FR-014). */
function Readers({ readers, opensUp }: { readers: { name: string; readAt: string }[]; opensUp: boolean }) {
  const { t } = useLocale()
  const { time, date, zone } = useDateTexts()
  const [isOpen, setIsOpen] = useState(false)
  const root = useRef<HTMLSpanElement>(null)
  useEffect(() => {
    if (!isOpen) return
    const close = (event: Event) => {
      if (event instanceof KeyboardEvent ? event.key === 'Escape' : !root.current?.contains(event.target as Node)) setIsOpen(false)
    }
    document.addEventListener('pointerdown', close)
    document.addEventListener('keydown', close)
    return () => {
      document.removeEventListener('pointerdown', close)
      document.removeEventListener('keydown', close)
    }
  }, [isOpen])
  const title = t('قرأها', 'Read by')
  const dayOf = (value: Date | string) => new Date(value).toLocaleDateString('en-CA', { timeZone: zone })
  const readTime = (readAt: string) => (dayOf(readAt) === dayOf(new Date()) ? time(readAt) : `${date(readAt)} ${time(readAt)}`)
  return (
    <span ref={root} className="relative">
      <button type="button" aria-expanded={isOpen} aria-label={title} title={title} onClick={() => setIsOpen(!isOpen)} className="-my-2 inline-flex min-h-12 items-center rounded-lg underline decoration-dotted underline-offset-4">
        <StatusMark status="read" />
      </button>
      {isOpen && (
        <span className={cx('absolute end-0 z-30 block max-h-60 w-56 overflow-y-auto rounded-xl border border-line bg-surface p-3 text-ink shadow-lg', opensUp ? 'bottom-full' : 'top-full')}>
          <span className="block font-semibold">{title}</span>
          {readers.map(({ name, readAt }, index) => <span key={index} className="block py-1"><bdi>{name}</bdi> · {readTime(readAt)}</span>)}
        </span>
      )}
    </span>
  )
}

/** A text the server has not accepted yet, with what can be done after a failure. */
export function OutgoingBubble({ item, onEdit }: { item: Outgoing; onEdit: () => void }) {
  const { t, pick } = useLocale()
  return (
    <>
      <Frame isOwn>
        {item.quote && <QuoteView name={item.quote.senderName} preview={item.quote.preview} />}
        <BubbleText text={item.content} />
        {item.phase !== 'failed' && <p className="mt-0.5 text-sm text-muted"><StatusMark status={item.phase === 'sending' ? 'sent' : 'pending'} /></p>}
      </Frame>
      {item.phase === 'failed' && (
        <div className="flex flex-wrap items-center justify-end gap-x-1">
          <p role="alert" className="flex items-center gap-1 text-sm text-danger"><CircleAlert className="size-4" aria-hidden />{t('فشل الإرسال', 'Send failed')}</p>
          <Button variant="text" onClick={onEdit}>{t('تعديل الرسالة', 'Edit message')}</Button>
          <Button variant="text" onClick={() => discardSend(item.key)}>{t('تجاهل الرسالة', 'Discard message')}</Button>
          <Button variant="text" onClick={() => retrySend(item.key)}>{pick(retryText)}</Button>
        </div>
      )}
    </>
  )
}
