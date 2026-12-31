import { CircleAlert, Hand, MicOff, Volume2, WifiOff, type LucideIcon } from 'lucide-react'
import { useState, type ReactNode } from 'react'
import { useLocale } from '@/i18n/locale'
import { Button, Dialog, Spinner } from '@/ui'
import { microphoneNotices, skipRequestsText, speakRequestText } from '../labels'
import { liveSession, type LiveView } from '../liveSession'
import { teacherStep } from '../turns'

/** What the person needs to know now, in every view of the room. Each clears by itself. */
export function RoomNotices({ view, isOrderShown }: { view: LiveView; isOrderShown: boolean }) {
  const { t, pick } = useLocale()
  const [asksHelp, setAsksHelp] = useState(false)
  const { queue, notice, speakRequest, status } = view
  const skipRequests = view.isModerator ? (queue?.queue?.entries.filter((entry) => entry.opt_out_request?.status === 'pending').length ?? 0) : 0
  const isGrading = teacherStep(queue?.queue ?? null, view.userId, queue?.gradingEntryId ?? null).main === 'saveGrade'
  const place = isGrading && queue?.queue?.grading_required ? 'grading' : isOrderShown && !isGrading && !queue?.completedTurn ? 'inOrder' : 'elsewhere'

  return (
    <div className="on-stage flex flex-col gap-2 bg-(--stage) px-4 pt-1 pb-2 empty:hidden">
      {status === 'loading' && <Notice leading={<Spinner className="text-primary" />} text={t('جارٍ إعادة الاتصال...', 'Reconnecting...')} />}
      {status === 'error' && (
        <Notice icon={WifiOff} text={t('تعذر الاتصال', 'Connection was interrupted')} action={<Button variant="outlined" onClick={() => void liveSession.retry()}>{t('إعادة المحاولة', 'Retry')}</Button>} />
      )}
      {view.isSoundBlocked && (
        <Notice icon={Volume2} text={t('أوقف المتصفح صوت الجلسة.', 'Your browser is holding back the sound.')} action={<Button onClick={() => void liveSession.unlockSound()}>{t('تشغيل الصوت', 'Turn on sound')}</Button>} />
      )}
      {view.hasActionError && <Notice icon={CircleAlert} text={t('تعذر تنفيذ الإجراء', 'Action failed')} />}
      {queue?.hasActionError && (
        <Notice
          icon={CircleAlert}
          text={view.isModerator ? t('تعذر تحديث قائمة التلاوة', 'Unable to update queue') : t('تعذر تأكيد تحديث قائمة التلاوة', 'Could not confirm the queue update')}
        />
      )}
      {notice && (view.isAudioLive || notice === 'refusedOffline') && (
        <Notice
          icon={MicOff}
          text={pick(microphoneNotices[notice])}
          action={notice === 'blocked' && <Button variant="outlined" onClick={() => setAsksHelp(true)}>{t('كيف أسمح به؟', 'How do I allow it?')}</Button>}
        />
      )}
      {skipRequests > 0 && <Notice icon={Hand} text={pick(skipRequestsText(skipRequests, place))} />}
      {speakRequest && (
        <Notice
          leading={<span className="grid size-10 place-items-center rounded-full bg-primary text-on-primary motion-safe:animate-pulse"><Volume2 className="size-5" aria-hidden /></span>}
          text={`${pick(speakRequestText(speakRequest.role))}${view.isMicrophoneOn ? t('. ميكروفونك مفتوح.', '. Your microphone is on.') : ''}`}
          isStrong
          action={
            <>
              {!view.isMicrophoneOn && <Button onClick={() => void liveSession.openMicrophone()} busy={view.isMicrophonePending}>{t('فتح الميكروفون', 'Turn on microphone')}</Button>}
              <Button variant="outlined" onClick={liveSession.dismissSpeakRequest}>{view.isMicrophoneOn ? t('حسنًا', 'OK') : t('ليس الآن', 'Not now')}</Button>
            </>
          }
        />
      )}
      {asksHelp && <PermissionHelp onClose={() => setAsksHelp(false)} />}
    </div>
  )
}

interface NoticeProps { icon?: LucideIcon; leading?: ReactNode; text: string; isStrong?: boolean; action?: ReactNode }

function Notice({ icon: Icon, leading, text, isStrong, action }: NoticeProps) {
  return (
    <div className="mx-auto flex w-full max-w-3xl flex-wrap items-center gap-x-3 gap-y-2 rounded-2xl border border-outline bg-surface px-4 py-2 text-ink">
      {leading ?? (Icon && <Icon className="size-5 shrink-0" aria-hidden />)}
      <p role="status" className={isStrong ? 'min-w-40 flex-1 py-1 font-semibold' : 'min-w-40 flex-1 py-1'}>{text}</p>
      {action && <div className="flex flex-wrap gap-2">{action}</div>}
    </div>
  )
}

function PermissionHelp({ onClose }: { onClose: () => void }) {
  const { t } = useLocale()
  const steps = [
    t('اضغط على الرمز بجوار عنوان الموقع في أعلى المتصفح.', "Press the icon beside the site's address at the top of the browser."),
    t('اختر السماح بالميكروفون.', 'Choose to allow the microphone.'),
    t('ارجع إلى هنا واضغط على فتح الميكروفون.', 'Come back here and press Turn on microphone.'),
  ]
  return (
    <Dialog title={t('السماح بالميكروفون', 'Allow the microphone')} onClose={onClose} actions={<Button onClick={onClose}>{t('حسنًا', 'OK')}</Button>}>
      <ol className="list-decimal space-y-2 ps-5">{steps.map((step) => <li key={step}>{step}</li>)}</ol>
      <p className="text-muted">{t('إذا ظل الميكروفون ممنوعًا، فاسمح للمتصفح باستخدامه من إعدادات جهازك.', 'If it is still blocked, allow your browser to use the microphone in your device settings.')}</p>
    </Dialog>
  )
}
