import { useLocale } from '@/i18n/locale'
import { Button } from '@/ui'
import { liveSession } from '../liveSession'
import type { QueueView } from '../queueStore'

/** Why the order may be missing or old. A lost connection is said by the room's own notice. */
export function QueueStatusLine({ state }: { state: QueueView | null }) {
  const { t } = useLocale()
  if (!state || (state.status === 'loading' && !state.queue)) return <p role="status" className="py-2 text-muted">{t('جارٍ تحميل قائمة التلاوة...', 'Loading queue...')}</p>
  if (state.status === 'ended') return <p className="py-2">{t('انتهت جولة التلاوة', 'Recitation round ended')}</p>
  if (state.status !== 'error') return null
  return (
    <div role="alert" className="flex flex-wrap items-center justify-between gap-2 py-2 text-danger">
      {t('تعذر تحديث قائمة التلاوة', 'Unable to update queue')}
      <Button variant="text" onClick={() => void liveSession.queue?.refresh()}>{t('إعادة المحاولة', 'Retry')}</Button>
    </div>
  )
}
