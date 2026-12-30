import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { ArrowRight, Lock, Search, X } from 'lucide-react'
import { useMemo, useState, type DragEvent, type ReactNode } from 'react'
import { Link } from 'react-router'
import { useUser } from '@/auth/store'
import { circleMembersQuery, circleQuery } from '@/features/circles/useCircle'
import { useLocale, type Text } from '@/i18n/locale'
import { ConfirmDialog, cx, EmptyState, IconButton, LinkButton, LoadError, Loading, Menu, toast } from '@/ui'
import { Composer } from './Composer'
import { conversationKey, deleteMessage, historyKey, isAccessLost, isConflict, pinnedKey, setPinned, type Conversation } from './conversation'
import { markPinned, type History, type Message } from './history'
import { QuoteView } from './MessageBubble'
import type { Quote } from './outbox'
import { PinnedMessages } from './PinnedMessages'
import { BlockedPeer, blocksQuery, useSafetyActions } from './safety'
import { SearchDialog } from './SearchDialog'
import { Thread } from './Thread'
import { useHistory, usePageVisible, useReadMarks, useTypingCount } from './useConversation'
import { previewOf } from './words'

const actionFailed: Text = ['تعذر تنفيذ الإجراء', 'Action failed']
const pinLimitReached: Text = ['تم تثبيت خمس رسائل بالفعل', 'Five messages are already pinned']

interface HeaderProps {
  title?: string
  /** Where the back arrow of a narrow screen goes, when the list of chats is not beside the conversation. */
  back?: string
}

/** The group chat of a circle. It can be placed in any page, such as the live room. */
export function CircleConversation({ circleId, ...header }: HeaderProps & { circleId: string }) {
  const { id: myId } = useUser()
  const circle = useQuery(circleQuery(circleId))
  const members = useQuery(circleMembersQuery(circleId))
  const conversation = useMemo<Conversation>(() => ({ kind: 'circle', id: circleId }), [circleId])
  const names = useMemo(() => new Map(members.data?.map((member) => [member.user_id ?? '', member.display_name ?? ''])), [members.data])

  const error = circle.error ?? members.error
  if (isAccessLost(error)) return <AccessLost />
  if (!circle.data || !members.data) {
    return error ? <LoadError error={error} onRetry={() => { void circle.refetch(); void members.refetch() }} /> : <LoadingChat />
  }
  return (
    <OpenConversation
      {...header}
      conversation={conversation}
      role={members.data.find((member) => member.user_id === myId)?.role}
      readOnly={circle.data.is_archived ?? false}
      names={names}
    />
  )
}

/** The private chat with one person. A person one has blocked shows only the way to unblock. */
export function DirectConversation({ userId, title, back }: HeaderProps & { userId: string; title: string }) {
  const blocks = useQuery(blocksQuery)
  const conversation = useMemo<Conversation>(() => ({ kind: 'direct', id: userId }), [userId])
  if (blocks.isPending) return <LoadingChat />
  // Without the list the server still refuses a blocked pair, so the chat may open.
  if (blocks.data?.some((person) => person.user_id === userId)) {
    return <><Header title={title} back={back} /><BlockedPeer userId={userId} /></>
  }
  return <OpenConversation title={title} back={back} conversation={conversation} readOnly={false} />
}

function LoadingChat() {
  const { t } = useLocale()
  return <Loading label={t('جارٍ تحميل المحادثة...', 'Loading chat history...')} />
}

function AccessLost() {
  const { t } = useLocale()
  return (
    <div className="m-auto p-4">
      <EmptyState icon={Lock} title={t('لم تعد لديك صلاحية الوصول إلى هذه المحادثة', 'You no longer have access to this conversation')} action={<LinkButton to="/chats" variant="outlined">{t('رجوع', 'Back')}</LinkButton>} />
    </div>
  )
}

function Header({ title, back, children }: HeaderProps & { children?: ReactNode }) {
  const { t } = useLocale()
  return (
    <header className="flex min-h-14 items-center gap-2 border-b border-line px-2">
      {back && (
        <Link to={back} aria-label={t('رجوع', 'Back')} title={t('رجوع', 'Back')} className="grid size-12 shrink-0 place-items-center rounded-xl hover:bg-soft lg:hidden">
          <ArrowRight className="flip size-5" aria-hidden />
        </Link>
      )}
      <h2 className="min-w-0 flex-1 truncate px-2 text-lg font-semibold text-title"><bdi>{title ?? t('المحادثة', 'Chat')}</bdi></h2>
      {children}
    </header>
  )
}

interface OpenProps extends HeaderProps {
  conversation: Conversation
  role?: 'teacher' | 'supervisor' | 'student'
  readOnly: boolean
  names?: ReadonlyMap<string, string>
}

function OpenConversation({ conversation, role, readOnly, names, title, back }: OpenProps) {
  const { t, pick } = useLocale()
  const history = useHistory(conversation)
  const messages = history.data?.messages
  const isLost = isAccessLost(history.error)
  useReadMarks(conversation, messages, usePageVisible() && !readOnly && !isLost)
  const { onDelete, onTogglePin, dialog } = useMessageActions(conversation, history.showDeleted)
  const [quote, setQuote] = useState<Quote | null>(null)
  const [attachment, setAttachment] = useState<File | null>(null)
  const [isSearching, setIsSearching] = useState(false)
  const drop = useFileDrop(setAttachment, !readOnly && Boolean(messages))
  const safety = useSafetyActions()
  const isCircle = conversation.kind === 'circle'

  if (isLost) return <AccessLost />
  const shownQuote = quote && messages?.some(({ id, deleted_at }) => id === quote.id && !deleted_at) ? quote : null
  return (
    <section aria-label={title ?? t('المحادثة', 'Chat')} {...drop.handlers} className="relative flex min-h-0 flex-1 flex-col">
      <Header title={title} back={back}>
        {isCircle
          ? <IconButton icon={Search} label={t('بحث في المحادثة', 'Search chat')} onClick={() => setIsSearching(true)} />
          : <Menu label={t('خيارات المحادثة', 'Chat options')} items={safety.itemsFor({ userId: conversation.id, name: title ?? '' })} />}
      </Header>
      {isCircle && <PinnedMessages circleId={conversation.id} />}
      {!messages && (history.isError
        ? <div className="p-4"><LoadError error={history.error} title={t('تعذر تحميل المحادثة', 'Could not load chat history')} onRetry={() => void history.refetch()} /></div>
        : <LoadingChat />)}
      {messages && (
        <Thread
          conversation={conversation}
          messages={messages}
          role={role}
          readOnly={readOnly}
          names={names}
          older={{ hasOlder: history.hasOlder, load: history.loadOlder, isLoading: history.isLoadingOlder, failed: history.olderFailed }}
          onReply={(message, senderName) => setQuote({ id: message.id, senderName, preview: pick(previewOf(message)) })}
          onDelete={onDelete}
          onTogglePin={isCircle ? onTogglePin : undefined}
        />
      )}
      <TypingLine conversation={conversation} />
      {readOnly && <p className="flex items-center justify-center gap-2 border-t border-line p-4 text-center text-muted"><Lock className="size-4 shrink-0" aria-hidden />{t('هذه المحادثة للقراءة فقط؛ الحلقة مؤرشفة', 'This conversation is read-only; the circle is archived')}</p>}
      {messages && !readOnly && (
        <>
          {shownQuote && (
            <div className="flex items-center gap-1 border-t border-line px-3 pt-2">
              <div className="min-w-0 flex-1"><QuoteView name={shownQuote.senderName} preview={shownQuote.preview} /></div>
              <IconButton icon={X} label={t('إلغاء الرد', 'Cancel reply')} onClick={() => setQuote(null)} />
            </div>
          )}
          <Composer conversation={conversation} quote={shownQuote} onQuoteUsed={() => setQuote(null)} attachment={attachment} onAttach={setAttachment} />
        </>
      )}
      {drop.isOver && <p className="pointer-events-none absolute inset-2 z-20 grid place-items-center rounded-xl border-2 border-dashed border-primary bg-soft/95 text-lg font-semibold text-on-soft">{t('أفلت الصورة أو ملف PDF هنا', 'Drop the photo or PDF here')}</p>}
      {isSearching && <SearchDialog circleId={conversation.id} onClose={() => setIsSearching(false)} />}
      {safety.dialog}
      {dialog}
    </section>
  )
}

function TypingLine({ conversation }: { conversation: Conversation }) {
  const { t } = useLocale()
  const count = useTypingCount(conversation)
  return (
    <p aria-live="polite" className={cx('px-4 text-sm text-muted', count > 0 && 'pb-1')}>
      {count === 1 && t('جارٍ الكتابة…', 'Typing…')}
      {count > 1 && t('أكثر من شخص يكتب الآن…', 'Several people are typing…')}
    </p>
  )
}

/** Deleting after a question, and pinning at once. */
function useMessageActions(conversation: Conversation, showDeleted: (messageId: string) => void) {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const [toDelete, setToDelete] = useState<Message | null>(null)
  const reload = () => client.invalidateQueries({ queryKey: conversationKey(conversation) })

  const remove = useMutation({
    mutationFn: (message: Message) => deleteMessage(conversation, message.id),
    onSuccess: (_, message) => {
      showDeleted(message.id)
      setToDelete(null)
      void client.invalidateQueries({ queryKey: pinnedKey(conversation.id) })
    },
  })
  const pin = useMutation({
    mutationFn: (message: Message) => setPinned(conversation.id, message.id, !message.pinned_at),
    onSuccess: (_, message) => {
      // The re-read covers only the newest page; the message may be older.
      client.setQueryData<History>(historyKey(conversation), (history) => history && markPinned(history, message.id, message.pinned_at ? null : new Date().toISOString()))
      void reload()
    },
    onError: (error, message) => {
      toast(pick(isConflict(error) && !message.pinned_at ? pinLimitReached : actionFailed))
      void reload()
    },
  })
  const dialog = toDelete && (
    <ConfirmDialog
      title={t('حذف الرسالة؟', 'Delete message?')}
      confirm={t('حذف الرسالة', 'Delete message')}
      danger
      busy={remove.isPending}
      error={remove.isError ? pick(actionFailed) : null}
      onConfirm={() => remove.mutate(toDelete)}
      onClose={() => { remove.reset(); setToDelete(null) }}
    >
      <p dir="auto" className="line-clamp-3 text-start text-muted">{pick(previewOf(toDelete))}</p>
    </ConfirmDialog>
  )
  return { onDelete: setToDelete, onTogglePin: (message: Message) => pin.mutate(message), dialog }
}

/** Takes one file dropped anywhere on the conversation. */
function useFileDrop(onFile: (file: File) => void, isEnabled: boolean) {
  const [isOver, setIsOver] = useState(false)
  const hasFile = (event: DragEvent) => isEnabled && event.dataTransfer.types.includes('Files')
  return {
    isOver,
    handlers: {
      onDragOver: (event: DragEvent) => {
        if (!hasFile(event)) return
        event.preventDefault()
        setIsOver(true)
      },
      onDragLeave: (event: DragEvent) => {
        if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setIsOver(false)
      },
      onDrop: (event: DragEvent) => {
        if (!hasFile(event)) return
        event.preventDefault()
        setIsOver(false)
        const file = event.dataTransfer.files[0]
        if (file) onFile(file)
      },
    },
  }
}
