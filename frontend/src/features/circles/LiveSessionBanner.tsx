import { Radio } from 'lucide-react'
import { useLocale } from '@/i18n/locale'
import { LinkButton } from '@/ui'

/** Says that a session is live and opens its room. */
export function LiveSessionBanner({ circleId, sessionId, circleName }: { circleId: string; sessionId: string; circleName?: string }) {
  const { t } = useLocale()
  return (
    <div className="flex flex-wrap items-center gap-3 rounded-xl bg-room p-4 text-on-room">
      <Radio className="size-6 shrink-0" aria-hidden />
      <div className="min-w-0 flex-1">
        <p className="font-semibold">{t('الجلسة مباشرة الآن', 'The session is live')}</p>
        {circleName && <p className="break-words">{circleName}</p>}
      </div>
      <LinkButton to={`/circles/${circleId}/room/${sessionId}`} className="bg-gold! text-on-gold!">{t('انضمام', 'Join')}</LinkButton>
    </div>
  )
}
