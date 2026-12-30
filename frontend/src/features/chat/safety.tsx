import { queryOptions, useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Ban, Flag, UserRoundX } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap, type Schema } from '@/api/client'
import { useLocale, type Text } from '@/i18n/locale'
import { Button, ConfirmDialog, Dialog, Menu, TextArea, toast, type MenuItem } from '@/ui'
import { withoutSender, type History } from './history'

type Reason = Schema<'CreateChatReportRequest'>['reason']
type Report = Pick<Schema<'CreateChatReportRequest'>, 'message_id' | 'user_id'>

const maxNote = 300
const reasons: readonly (readonly [Reason, Text])[] = [
  ['spam', ['رسائل مزعجة', 'Spam']],
  ['harassment', ['إساءة أو تحرش', 'Abuse or harassment']],
  ['inappropriate', ['محتوى غير لائق', 'Inappropriate content']],
  ['other', ['سبب آخر', 'Something else']],
]
const actionFailed: Text = ['تعذر تنفيذ الإجراء، حاول مرة أخرى', 'That did not work. Try again.']

export const blocksQuery = queryOptions({
  queryKey: ['chat', 'blocks'],
  queryFn: async () => (await unwrap(api.GET('/users/me/blocks'))).data,
})

export function useBlockedIds(): ReadonlySet<string> {
  const { data } = useQuery({ ...blocksQuery, select: (people) => new Set(people.map((person) => person.user_id)) })
  return data ?? noOne
}
const noOne: ReadonlySet<string> = new Set()

const isHistory = ({ queryKey }: { queryKey: readonly unknown[] }) => queryKey[3] === 'history'

/** Blocks or unblocks a person, then reads the conversations again: both change what they show. */
export function useSetBlocked(isBlocked: boolean) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (userId: string) => {
      const options = { params: { path: { userId } } }
      return unwrap<unknown>(isBlocked ? api.PUT('/users/me/blocks/{userId}', options) : api.DELETE('/users/me/blocks/{userId}', options))
    },
    onSuccess: async (_, userId) => {
      // Reading again covers the newest page only, and older ones may be loaded too.
      // A read already on its way would bring them back.
      if (isBlocked) await client.cancelQueries({ queryKey: ['chat', 'circle'], predicate: isHistory })
      if (isBlocked) client.setQueriesData<History>({ queryKey: ['chat', 'circle'], predicate: isHistory }, (history) => history && withoutSender(history, userId))
      else await client.resetQueries({ queryKey: ['chat', 'circle'], predicate: isHistory })
      // The list comes first: it closes the private chat, which could only be refused now.
      await client.invalidateQueries(blocksQuery)
      await client.invalidateQueries({ queryKey: ['chat'], predicate: ({ queryKey }) => queryKey[1] !== 'blocks' })
    },
  })
}

function ReportDialog({ title, report, onClose }: { title: string; report: Report; onClose: () => void }) {
  const { t, pick } = useLocale()
  const [reason, setReason] = useState<Reason>()
  const [note, setNote] = useState('')
  const length = [...note].length
  const send = useMutation({
    mutationFn: (chosen: Reason) =>
      unwrap(api.POST('/reports', { body: { ...report, reason: chosen, ...(note.trim() && { note: note.trim() }) } })),
    onSuccess: () => {
      toast(t('تم إرسال البلاغ، شكرًا لك', 'Report sent. Thank you.'))
      onClose()
    },
  })
  return (
    <Dialog
      title={title}
      onClose={onClose}
      busy={send.isPending}
      actions={
        <>
          <Button variant="text" onClick={onClose} disabled={send.isPending}>{t('إلغاء', 'Cancel')}</Button>
          <Button onClick={() => reason && send.mutate(reason)} disabled={!reason} busy={send.isPending}>{t('إرسال البلاغ', 'Send report')}</Button>
        </>
      }
    >
      <fieldset>
        <legend className="font-semibold">{t('ما المشكلة؟', 'What is wrong?')}</legend>
        {reasons.map(([value, text]) => (
          <label key={value} className="flex min-h-12 items-center gap-3">
            <input type="radio" name="report-reason" checked={reason === value} onChange={() => setReason(value)} className="size-5 accent-primary" />
            {pick(text)}
          </label>
        ))}
      </fieldset>
      <TextArea label={t('ملاحظة (اختيارية)', 'Note (optional)')} dir="auto" value={note} onChange={({ target }) => [...target.value].length <= maxNote && setNote(target.value)} hint={`${length}/${maxNote}`} />
      <p className="text-sm text-muted">{t('يراجع المسؤولون البلاغ، ولا يُخبَر الشخص به.', 'Staff review the report; the person is not told.')}</p>
      {send.isError && <p role="alert" className="text-danger">{t('تعذر إرسال البلاغ، حاول مرة أخرى', 'Could not send the report. Try again.')}</p>}
    </Dialog>
  )
}

function BlockDialog({ userId, name, onClose }: { userId: string; name: string; onClose: () => void }) {
  const { t, pick } = useLocale()
  const block = useSetBlocked(true)
  return (
    <ConfirmDialog
      title={t(`حظر ${name}؟`, `Block ${name}?`)}
      confirm={t('حظر', 'Block')}
      danger
      busy={block.isPending}
      error={block.isError ? pick(actionFailed) : null}
      onClose={onClose}
      onConfirm={() => block.mutate(userId, { onSuccess: () => { toast(t('تم الحظر', 'Blocked')); onClose() } })}
    >
      <p>{t('لن ترى رسائل هذا الشخص في محادثات الحلقات، وتتوقف الرسائل الخاصة بينكما في الاتجاهين. لا يُخبَر بالحظر، ويمكنك إلغاؤه في أي وقت.', "You won't see this person's messages in circle chats, and direct messages stop both ways. They are not told, and you can unblock at any time.")}</p>
    </ConfirmDialog>
  )
}

export function useUnblock(userId: string) {
  const { t, pick } = useLocale()
  const unblock = useSetBlocked(false)
  return {
    isPending: unblock.isPending,
    run: () => unblock.mutate(userId, {
      onSuccess: () => toast(t('تم إلغاء الحظر', 'Unblocked')),
      onError: () => toast(pick(actionFailed)),
    }),
  }
}

/** Shown instead of a private chat with a person one has blocked. */
export function BlockedPeer({ userId }: { userId: string }) {
  const { t } = useLocale()
  const unblock = useUnblock(userId)
  return (
    <div className="grid flex-1 place-content-center justify-items-center gap-3 p-6 text-center">
      <Ban className="size-10 text-muted" aria-hidden />
      <p>{t('حظرت هذا الشخص، فلا تصل الرسائل بينكما.', 'You blocked this person, so no messages pass between you.')}</p>
      <Button variant="outlined" onClick={unblock.run} busy={unblock.isPending}>{t('إلغاء الحظر', 'Unblock')}</Button>
    </div>
  )
}

interface Target { userId: string; name: string; messageId?: string }
type Asked = Target & { action: 'message' | 'person' | 'block' }

/** The report and block actions for a menu, and the dialog that is open for one of them. */
export function useSafetyActions() {
  const { t } = useLocale()
  const blocked = useBlockedIds()
  const [asked, setAsked] = useState<Asked | null>(null)
  const onClose = () => setAsked(null)

  const itemsFor = (target: Target): MenuItem[] => [
    ...(target.messageId ? [{ label: t('الإبلاغ عن الرسالة', 'Report message'), icon: Flag, onSelect: () => setAsked({ ...target, action: 'message' }) }] : []),
    { label: t('الإبلاغ عن هذا الشخص', 'Report this person'), icon: UserRoundX, onSelect: () => setAsked({ ...target, action: 'person' }) },
    ...(blocked.has(target.userId) ? [] : [{ label: t(`حظر ${target.name}`, `Block ${target.name}`), icon: Ban, danger: true, onSelect: () => setAsked({ ...target, action: 'block' }) }]),
  ]

  const dialog = asked && (
    asked.action === 'block' ? <BlockDialog userId={asked.userId} name={asked.name} onClose={onClose} />
    : asked.action === 'message' ? <ReportDialog title={t('الإبلاغ عن رسالة', 'Report a message')} report={{ message_id: asked.messageId }} onClose={onClose} />
    : <ReportDialog title={t(`الإبلاغ عن ${asked.name}`, `Report ${asked.name}`)} report={{ user_id: asked.userId }} onClose={onClose} />
  )
  return { itemsFor, dialog }
}

/** Reports, blocks or unblocks one person outside a chat, such as in a list of members or the live room (OQ-075). */
export function PersonSafetyMenu({ userId, name }: { userId: string; name: string }) {
  const { t } = useLocale()
  const { itemsFor, dialog } = useSafetyActions()
  const isBlocked = useBlockedIds().has(userId)
  const unblock = useUnblock(userId)
  const items = itemsFor({ userId, name })
  return (
    <>
      <Menu
        label={t(`خيارات ${name}`, `Options for ${name}`)}
        items={isBlocked ? [...items, { label: t('إلغاء الحظر', 'Unblock'), icon: Ban, disabled: unblock.isPending, onSelect: unblock.run }] : items}
      />
      {dialog}
    </>
  )
}
