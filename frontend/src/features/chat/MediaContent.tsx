import { useMutation, useQuery } from '@tanstack/react-query'
import { Download, FileText, ImageOff, Pause, Play } from 'lucide-react'
import { useState } from 'react'
import { api, unwrap } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { Button, IconButton, Spinner } from '@/ui'
import { isAccessLost } from './conversation'
import type { Message } from './history'
import { useVoicePlayer } from './useVoicePlayer'
import { fileText, imageText, minutesAndSeconds, unknownMessageText, voiceText } from './words'

const renewUrl = async (messageId: string) =>
  unwrap(api.POST('/messages/{messageId}/media-url', { params: { path: { messageId } } }))

/** The voice, image or PDF of a message. A type of a newer server is only named as such. */
export function MediaContent({ message }: { message: Message }) {
  const { pick } = useLocale()
  if (message.message_type === 'voice') return <VoiceContent message={message} />
  if (message.message_type === 'image') return <ImageContent message={message} />
  if (message.message_type === 'file') return <FileContent message={message} />
  return <p className="text-muted italic">{pick(unknownMessageText)}</p>
}

function Problem({ isDenied }: { isDenied: boolean }) {
  const { t } = useLocale()
  return (
    <p role="alert" className="text-sm">
      {isDenied ? t('لا تملك صلاحية الوصول إلى هذه الوسائط', 'You do not have access to this media') : t('تعذر تحميل الوسائط', 'Could not load the media')}
    </p>
  )
}

/** A play button with the time and how far the voice is. Also used for a recording before it is sent. */
export function VoicePlayer({ load, seconds, playLabel }: { load: () => Promise<string>; seconds: number; playLabel: string }) {
  const { t } = useLocale()
  const { phase, position, play, pause } = useVoicePlayer(load)
  if (phase === 'denied') return <Problem isDenied />
  const isPlaying = phase === 'playing'
  return (
    <div>
      <div className="flex w-60 max-w-full items-center gap-2">
        {phase === 'loading'
          ? <span role="status" aria-label={t('جارٍ التحضير...', 'Preparing...')} className="grid size-12 shrink-0 place-items-center"><Spinner /></span>
          : <IconButton icon={isPlaying ? Pause : Play} label={isPlaying ? t('إيقاف مؤقت', 'Pause') : playLabel} onClick={() => (isPlaying ? pause() : void play())} className="bg-primary text-on-primary enabled:hover:bg-primary-hover" />}
        <div className="min-w-0 flex-1">
          <div className="h-1.5 overflow-hidden rounded-full bg-outline/40">
            <div className="h-full rounded-full bg-primary" style={{ width: `${Math.min((position / Math.max(seconds, 1)) * 100, 100)}%` }} />
          </div>
          <p className="mt-1 text-sm tabular-nums">{minutesAndSeconds(phase === 'idle' || phase === 'failed' ? seconds : position)}</p>
        </div>
      </div>
      {phase === 'failed' && <Problem isDenied={false} />}
    </div>
  )
}

function VoiceContent({ message }: { message: Message }) {
  const { t, pick } = useLocale()
  return (
    <div role="group" aria-label={pick(voiceText)}>
      <VoicePlayer load={async () => (await renewUrl(message.id)).url} seconds={message.voice_duration_seconds ?? 0} playLabel={t('تشغيل الرسالة الصوتية', 'Play voice message')} />
    </div>
  )
}

interface Access { url?: string | null; expiresAt?: string | null }
const isUsable = ({ url, expiresAt }: Access) => Boolean(url && expiresAt && Date.parse(expiresAt) > Date.now())

function ImageContent({ message }: { message: Message }) {
  const { t, pick } = useLocale()
  const given: Access = { url: message.media_url, expiresAt: message.media_url_expires_at }
  // Each history load signs a new address. Keeping the first one stops the image from loading again.
  const [kept, setKept] = useState(given)
  if (!isUsable(kept) && isUsable(given)) setKept(given)
  const [isBroken, setIsBroken] = useState(false)
  const renewal = useQuery({
    queryKey: ['chat', 'media', message.id],
    enabled: !isUsable(kept),
    queryFn: () => renewUrl(message.id),
  })
  const url = renewal.data?.url ?? (isUsable(kept) ? kept.url : undefined)

  if (renewal.isError && isAccessLost(renewal.error)) return <Problem isDenied />
  if (isBroken || renewal.isError) {
    return (
      <div className="flex flex-col items-start gap-1">
        <ImageOff className="size-8" aria-hidden />
        <Problem isDenied={false} />
        <Button variant="text" busy={renewal.isFetching} onClick={() => void renewal.refetch().then(({ isSuccess }) => isSuccess && setIsBroken(false))}>{t('تجديد الرابط', 'Renew link')}</Button>
      </div>
    )
  }
  if (!url) return <span role="status" aria-label={t('جارٍ التحضير...', 'Preparing...')} className="grid h-40 w-56 max-w-full place-items-center"><Spinner /></span>
  return (
    <a href={url} target="_blank" rel="noreferrer" className="block">
      <img src={url} alt={pick(imageText)} onError={() => setIsBroken(true)} className="max-h-80 min-h-16 max-w-full rounded-lg object-contain" />
    </a>
  )
}

/** Saves a file under its own name. Object storage that forbids reading from this site opens it in a new tab instead. */
async function saveFile(url: string, name: string) {
  let blobUrl: string
  try {
    const response = await fetch(url)
    if (!response.ok) throw new Error(`Media download failed (${response.status})`)
    blobUrl = URL.createObjectURL(await response.blob())
  } catch {
    window.open(url, '_blank', 'noopener')
    return
  }
  Object.assign(document.createElement('a'), { href: blobUrl, download: name }).click()
  setTimeout(() => URL.revokeObjectURL(blobUrl), 60_000)
}

function FileContent({ message }: { message: Message }) {
  const { t, pick } = useLocale()
  const name = message.file_name ?? pick(fileText)
  const download = useMutation({
    mutationFn: async () => saveFile((await renewUrl(message.id)).url, name),
  })
  if (download.isError && isAccessLost(download.error)) return <Problem isDenied />
  return (
    <div>
      <div className="flex max-w-72 items-center gap-2">
        <FileText className="size-8 shrink-0 text-primary" aria-hidden />
        <div className="min-w-0 flex-1">
          <p className="truncate font-semibold" title={name}><bdi>{name}</bdi></p>
          {message.media_size != null && <p dir="ltr" className="text-start text-sm rtl:text-end">{fileSize(message.media_size)}</p>}
        </div>
        {download.isPending
          ? <span className="grid size-12 shrink-0 place-items-center"><Spinner /></span>
          : <IconButton icon={Download} label={t('تنزيل الملف', 'Download file')} onClick={() => download.mutate()} />}
      </div>
      {download.isError && <Problem isDenied={false} />}
    </div>
  )
}

const fileSize = (bytes: number) => (bytes < 1024 * 1024 ? `${Math.ceil(bytes / 1024)} KB` : `${(bytes / 1024 / 1024).toFixed(1)} MB`)
