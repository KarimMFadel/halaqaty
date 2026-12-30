import { Mic, MicOff } from 'lucide-react'
import { useLocale } from '@/i18n/locale'
import { cx, Spinner } from '@/ui'
import { liveSession, type LiveView } from '../liveSession'
import { isUpNow, studentTurn } from '../turns'

/** Opens and closes the microphone. Gold while the student's own turn waits for it. */
export function MicrophoneButton({ view, className }: { view: LiveView; className?: string }) {
  const { t } = useLocale()
  const isOn = view.isMicrophoneOn
  const isAwaited = !isOn && !view.isModerator && isUpNow(studentTurn(view.queue?.queue ?? null, view.userId))
  const Icon = isOn ? Mic : MicOff
  return (
    <button
      type="button"
      disabled={view.isMicrophonePending || view.isDeparting}
      onClick={() => void (isOn ? liveSession.closeMicrophone() : liveSession.openMicrophone())}
      className={cx(
        'flex min-h-16 flex-col items-center justify-center gap-0.5 rounded-2xl border-2 px-3 text-xs font-semibold disabled:opacity-60',
        isOn ? 'border-primary bg-primary text-on-primary' : isAwaited ? 'border-on-gold bg-gold text-on-gold' : 'border-primary text-primary hover:bg-soft',
        className,
      )}
    >
      {view.isMicrophonePending ? <Spinner className="size-6" /> : <Icon className="size-6" aria-hidden />}
      {isOn ? t('إغلاق الميكروفون', 'Turn off mic') : t('فتح الميكروفون', 'Turn on mic')}
    </button>
  )
}
