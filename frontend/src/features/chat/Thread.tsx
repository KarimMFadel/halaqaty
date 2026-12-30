import { ArrowDown, Pin, PinOff, Reply, Trash2 } from 'lucide-react'
import { useEffect, useRef, useState } from 'react'
import { useUser } from '@/auth/store'
import type { CircleRole } from '@/features/circles/useCircle'
import { useLocale } from '@/i18n/locale'
import { localDate } from '@/lib/dates'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Dialog, IconButton, TextArea, type MenuItem } from '@/ui'
import type { Conversation } from './conversation'
import type { Message } from './history'
import { MessageBubble, OutgoingBubble } from './MessageBubble'
import { editAndSend, useOutgoing, type Outgoing } from './outbox'
import { canDelete, canPin, canReply, isSendable } from './rules'
import { useSafetyActions } from './safety'
import { previewOf, senderName } from './words'

interface ThreadProps {
  conversation: Conversation
  /** Newest first, as the history keeps them. */
  messages: Message[]
  role?: CircleRole
  readOnly: boolean
  /** Names of the circle's members: live messages and read marks carry only IDs. */
  names?: ReadonlyMap<string, string>
  older: { hasOlder: boolean; load: () => void; isLoading: boolean; failed: boolean }
  onReply: (message: Message, name: string) => void
  onDelete: (message: Message) => void
  onTogglePin?: (message: Message) => void
}

/** Menus of this many last messages open upwards. */
const lastRows = 4

export function Thread({ conversation, messages, role, readOnly, names, older, onReply, onDelete, onTogglePin }: ThreadProps) {
  const { t, pick } = useLocale()
  const { id: myId } = useUser()
  const { zone, date } = useDateTexts()
  const outgoing = useOutgoing(conversation)
  const [editing, setEditing] = useState<Outgoing | null>(null)
  const { itemsFor, dialog } = useSafetyActions()
  const { scroller, isAway, hasUnseen, onScroll, toNewest } = useNewest(messages, outgoing.length, myId)

  const nameOf = (message: Message) => pick(senderName(message.sender_name ?? names?.get(message.sender_id)))
  const viewer = { myId, role, readOnly }
  const actionsFor = (message: Message): MenuItem[] => {
    const name = nameOf(message)
    const isOwn = message.sender_id === myId
    return [
      ...(canReply(message, viewer) ? [{ label: t('رد', 'Reply'), icon: Reply, onSelect: () => onReply(message, name) }] : []),
      ...(onTogglePin && canPin(message, viewer)
        ? [message.pinned_at
          ? { label: t('إلغاء تثبيت الرسالة', 'Unpin message'), icon: PinOff, onSelect: () => onTogglePin(message) }
          : { label: t('تثبيت الرسالة', 'Pin message'), icon: Pin, onSelect: () => onTogglePin(message) }]
        : []),
      ...(canDelete(message, viewer) ? [{ label: t('حذف الرسالة', 'Delete message'), icon: Trash2, danger: true, onSelect: () => onDelete(message) }] : []),
      ...(isOwn || message.deleted_at ? [] : itemsFor({ userId: message.sender_id, name, messageId: message.id })),
    ]
  }

  const rows = messages.toReversed()
  const newestOfOthers = messages.find((message) => message.sender_id !== myId && !message.deleted_at)
  return (
    <div className="relative flex min-h-0 flex-1 flex-col">
      {/* The reversed box keeps the newest message in view while the list inside stays in reading order. */}
      {/* eslint-disable-next-line jsx-a11y/no-noninteractive-tabindex -- a scroll area must be reachable by keyboard */}
      <div ref={scroller} onScroll={onScroll} tabIndex={0} role="region" aria-label={t('الرسائل', 'Messages')} className="flex min-h-0 flex-1 flex-col-reverse overflow-x-hidden overflow-y-auto overscroll-contain px-3 py-2 sm:px-4">
        {rows.length + outgoing.length === 0
          ? <p className="m-auto p-6 text-center text-muted">{t('لا توجد رسائل بعد؛ ابدأ المحادثة', 'No messages yet; start the conversation')}</p>
          : (
            <div className="mt-auto">
              {older.hasOlder && <OlderButton {...older} />}
              <ol className="flex flex-col gap-1">
                {rows.map((message, index) => {
                  const before = rows[index - 1]
                  const isNewDay = !before || localDate(before.sent_at, zone) !== localDate(message.sent_at, zone)
                  const isOwn = message.sender_id === myId
                  return (
                    <li key={message.id}>
                      {isNewDay && <p className="my-3 text-center text-sm text-muted"><span className="rounded-full bg-surface-variant px-3 py-1">{date(message.sent_at)}</span></p>}
                      <MessageBubble
                        message={message}
                        isOwn={isOwn}
                        name={!isOwn && conversation.kind === 'circle' && (isNewDay || before?.sender_id !== message.sender_id) ? nameOf(message) : undefined}
                        readers={isOwn && conversation.kind === 'circle' ? message.read_receipts?.map(({ reader_id, read_at }) => ({ name: pick(senderName(names?.get(reader_id ?? ''))), readAt: read_at })) : undefined}
                        actions={actionsFor(message)}
                        opensUp={index >= rows.length - lastRows}
                      />
                    </li>
                  )
                })}
                {outgoing.map((item) => <li key={item.key}><OutgoingBubble item={item} onEdit={() => setEditing(item)} /></li>)}
              </ol>
            </div>
          )}
      </div>
      <p aria-live="polite" className="sr-only">
        {newestOfOthers && `${nameOf(newestOfOthers)}: ${pick(previewOf(newestOfOthers))}`}
      </p>
      {isAway && (
        <div className="absolute end-4 bottom-3">
          <IconButton icon={ArrowDown} label={hasUnseen ? t('رسائل جديدة', 'New messages') : t('إلى أحدث رسالة', 'To the newest message')} onClick={toNewest} className="rounded-full border border-line bg-surface shadow-lg" />
          {hasUnseen && <span aria-hidden className="absolute end-0 top-0 size-3.5 rounded-full bg-primary" />}
        </div>
      )}
      {dialog}
      {editing && <EditDialog item={editing} onClose={() => setEditing(null)} />}
    </div>
  )
}

/** Follows whether the person reads older messages, and whether something new came below meanwhile. */
function useNewest(messages: Message[], outgoingCount: number, myId: string) {
  const scroller = useRef<HTMLDivElement>(null)
  const [isAway, setIsAway] = useState(false)
  const [seenId, setSeenId] = useState(messages[0]?.id)
  const newest = messages[0]
  if (!isAway && newest && newest.id !== seenId) setSeenId(newest.id)
  const toNewest = () => scroller.current?.scrollTo({ top: 0 })

  // An own message is always shown when it is sent.
  useEffect(() => {
    if (outgoingCount > 0) scroller.current?.scrollTo({ top: 0 })
  }, [outgoingCount])
  return {
    scroller,
    isAway,
    hasUnseen: isAway && newest?.id !== seenId && newest?.sender_id !== myId,
    // In a reversed box the newest message is at zero and older ones are below zero.
    onScroll: () => setIsAway((scroller.current?.scrollTop ?? 0) < -150),
    toNewest,
  }
}

/** Loads older messages when it comes into view, or when pressed. */
function OlderButton({ load, isLoading, failed }: ThreadProps['older']) {
  const { t } = useLocale()
  const ref = useRef<HTMLDivElement>(null)
  useEffect(() => {
    if (!ref.current || isLoading || failed) return
    const watch = new IntersectionObserver(([entry]) => entry?.isIntersecting && load())
    watch.observe(ref.current)
    return () => watch.disconnect()
  }, [load, isLoading, failed])
  return (
    <div ref={ref} className="flex flex-col items-center py-2">
      <Button variant="outlined" onClick={load} busy={isLoading}>{t('تحميل الرسائل الأقدم', 'Load older messages')}</Button>
      {failed && <p role="alert" className="text-sm text-danger">{t('تعذر تنفيذ الإجراء', 'Action failed')}</p>}
    </div>
  )
}

function EditDialog({ item, onClose }: { item: Outgoing; onClose: () => void }) {
  const { t } = useLocale()
  const [text, setText] = useState(item.content)
  const title = t('تعديل الرسالة', 'Edit message')
  const send = () => {
    editAndSend(item.key, text)
    onClose()
  }
  return (
    <Dialog
      title={title}
      onClose={onClose}
      actions={
        <>
          <Button variant="text" onClick={onClose}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={send} disabled={!isSendable(text)}>{t('إرسال', 'Send')}</Button>
        </>
      }
    >
      <TextArea label={title} rows={5} dir="auto" value={text} onChange={({ target }) => setText(target.value)} />
    </Dialog>
  )
}
