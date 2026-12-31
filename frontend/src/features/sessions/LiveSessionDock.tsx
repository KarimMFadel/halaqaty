import { useQueryClient } from '@tanstack/react-query'
import { Mic, MicOff, Volume2 } from 'lucide-react'
import { useLocale } from '@/i18n/locale'
import { Button, cx, LinkButton, Spinner } from '@/ui'
import { microphoneNotices } from './labels'
import { asksBeforeLeaving, liveSession, useLiveSession } from './liveSession'
import { roomPath } from './paths'
import { LeaveButton } from './room/LeaveButton'
import { MicrophoneDisclosure } from './room/MicrophoneDialogs'
import { standingWords } from './standing'

/** The live room that goes on while the person looks at other pages. */
export function LiveSessionDock() {
  const { t, pick } = useLocale()
  const client = useQueryClient()
  const view = useLiveSession()
  if (!view.circleId || !view.sessionId || !view.session) return null
  const { circleId } = view
  const isInside = asksBeforeLeaving(view)
  const { title, text, isMyTurn } = standingWords(view)
  // The standing already says the calm ones; a refusal needs its own words.
  const refusal = view.notice && view.notice !== 'muted' && view.notice !== 'voiceMessage' ? view.notice : null
  const microphoneLabel = view.isMicrophoneOn ? t('إغلاق الميكروفون', 'Turn off microphone') : t('فتح الميكروفون', 'Turn on microphone')
  const reloadList = () => void liveSession.departed().then(() => client.invalidateQueries({ queryKey: ['circle', circleId, 'sessions'] }))
  return (
    <aside
      aria-label={t('الجلسة المباشرة', 'Live session')}
      className={cx('sticky bottom-20 z-20 mx-2 mb-2 rounded-2xl border shadow-lg lg:bottom-3 lg:mx-8 lg:mb-3', isMyTurn ? 'border-on-gold bg-gold text-on-gold' : 'border-primary bg-surface')}
    >
      <div className="flex flex-wrap items-center gap-2 p-2 ps-4">
        <div role="status" className="min-w-44 flex-1 leading-snug">
          <p className="font-semibold">{pick(title)}</p>
          {(refusal || text) && <p className="text-sm">{refusal ? pick(microphoneNotices[refusal]) : text && pick(text)}</p>}
        </div>
        {isInside && view.isSoundBlocked && <Button icon={Volume2} onClick={() => void liveSession.unlockSound()}>{t('تشغيل الصوت', 'Turn on sound')}</Button>}
        {isInside && (
          <button
            type="button"
            aria-label={microphoneLabel}
            title={microphoneLabel}
            disabled={view.isMicrophonePending || view.isDeparting}
            onClick={() => void (view.isMicrophoneOn ? liveSession.closeMicrophone() : liveSession.openMicrophone())}
            className={cx('grid size-12 place-items-center rounded-full border-2 disabled:opacity-60', view.isMicrophoneOn ? 'border-primary bg-primary text-on-primary' : 'border-current')}
          >
            {view.isMicrophonePending ? <Spinner className="size-5" /> : view.isMicrophoneOn ? <Mic className="size-5" aria-hidden /> : <MicOff className="size-5" aria-hidden />}
          </button>
        )}
        {isInside && <LinkButton to={roomPath(circleId, view.sessionId)}>{t('العودة إلى الجلسة', 'Return to session')}</LinkButton>}
        {isInside
          ? <LeaveButton isAbove onLeft={reloadList} className="min-h-12 rounded-lg px-3 font-semibold hover:underline disabled:opacity-60">{t('مغادرة', 'Leave')}</LeaveButton>
          : <Button variant="outlined" onClick={() => { void liveSession.leave(); reloadList() }}>{t('إغلاق', 'Close')}</Button>}
      </div>
      <MicrophoneDisclosure />
    </aside>
  )
}
