import { useQueryClient } from '@tanstack/react-query'
import { Download, Pause, Play } from 'lucide-react'
import { useState } from 'react'
import { useVoicePlayer } from '@/features/chat/useVoicePlayer'
import { unknownMessageText } from '@/features/chat/words'
import { RetryNote } from '@/features/progress/parts'
import { useLocale } from '@/i18n/locale'
import { useDateTexts } from '@/lib/useDateTexts'
import { Button, Card } from '@/ui'
import { reportQuery } from './queries'
import type { StaffReport } from './rules'

type Message = NonNullable<StaffReport['message']>
const mediaTypes: readonly Message['type'][] = ['image', 'voice', 'file']

/** The reported text, picture, voice message or file, as the server kept it. */
export function ReportedMessage({ report }: { report: StaffReport }) {
  const { t } = useLocale()
  const { dateTime } = useDateTexts()
  const { message } = report
  return (
    <Card className="flex flex-col items-start gap-2 p-5">
      <h2 className="font-semibold">{t('الرسالة المبلَّغ عنها', 'Reported message')}</h2>
      {!message ? <p>{t('لم تعد الرسالة موجودة.', 'The message no longer exists.')}</p> : (
        <>
          {message.content && <p dir="auto" className="w-full rounded-xl bg-surface-variant px-4 py-3 whitespace-pre-wrap wrap-anywhere">{message.content}</p>}
          {message.type !== 'text' && <Media key={message.id} reportId={report.id} message={message} />}
          {message.deleted && <p className="text-sm text-muted">{t('حُذفت هذه الرسالة من المحادثة.', 'This message was deleted from the chat.')}</p>}
          <p className="text-sm text-muted">{t('أُرسلت', 'Sent')}: {dateTime(message.sent_at)}</p>
        </>
      )}
    </Card>
  )
}

function Media({ reportId, message }: { reportId: string; message: Message }) {
  const { t, pick } = useLocale()
  const url = message.media_url
  if (!mediaTypes.includes(message.type)) return <p>{pick(unknownMessageText)}</p>
  if (!url) return <p>{t('الملف المرفق غير متاح.', 'The attached file is not available.')}</p>
  if (message.type === 'image') return <Picture reportId={reportId} url={url} />
  if (message.type === 'voice') return <Voice reportId={reportId} />
  return (
    <>
      {message.file_name && <p dir="auto" className="wrap-anywhere">{message.file_name}</p>}
      <a href={url} target="_blank" rel="noreferrer" className="inline-flex min-h-12 items-center gap-2 rounded-xl border border-outline px-5 font-semibold text-primary hover:bg-soft"><Download className="size-5" aria-hidden />{t('تنزيل الملف', 'Download file')}</a>
    </>
  )
}

function Picture({ reportId, url }: { reportId: string; url: string }) {
  const { t } = useLocale()
  const client = useQueryClient()
  const [brokenUrl, setBrokenUrl] = useState<string | null>(null)
  if (brokenUrl === url) {
    return <RetryNote message={t('تعذر عرض الصورة.', 'Could not show the image.')} onRetry={() => void client.refetchQueries({ queryKey: reportQuery(reportId).queryKey }).then(() => setBrokenUrl(null))} />
  }
  return <img src={url} alt={t('الصورة المبلَّغ عنها', 'Reported image')} onError={() => setBrokenUrl(url)} className="max-h-96 max-w-full rounded-xl object-contain" />
}

function Voice({ reportId }: { reportId: string }) {
  const { t } = useLocale()
  const client = useQueryClient()
  const { phase, play, pause } = useVoicePlayer(async () => {
    const { message } = await client.fetchQuery({ ...reportQuery(reportId), networkMode: 'always' })
    if (!message?.media_url) throw new Error('The voice message has no file')
    return message.media_url
  })
  const isPlaying = phase === 'playing'
  return (
    <>
      <Button variant="outlined" icon={isPlaying ? Pause : Play} busy={phase === 'loading'} onClick={() => (isPlaying ? pause() : void play())}>
        {isPlaying ? t('إيقاف', 'Stop') : t('تشغيل الرسالة الصوتية', 'Play voice message')}
      </Button>
      {(phase === 'failed' || phase === 'denied') && <p role="alert" className="text-sm text-danger">{t('تعذر فتح الملف. حاول مرة أخرى.', 'Could not open the file. Try again.')}</p>}
    </>
  )
}
