import { useQuery } from '@tanstack/react-query'
import { ChevronLeft, CirclePause, Trash2, type LucideIcon } from 'lucide-react'
import { Link } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { Button, cx, Loading, PageHeader } from '@/ui'
import { Notice } from '../Notice'
import { closureProblemTexts, type ClosureKind } from './closeAccount'
import { closureStatusQuery } from './closureStatus'

/** Deactivate or delete: two choices of equal weight (FR-024). */
export function ClosureChoicePage() {
  const { t, pick } = useLocale()
  const { data: status, isError, isFetching, refetch } = useQuery(closureStatusQuery)
  const isReady = Boolean(status?.available) && !isError
  const next = (kind: ClosureKind) => `/account-closure/${kind}${status?.owned_circles.length ? '/circles' : ''}`
  return (
    <>
      <PageHeader title={t('إيقاف الحساب أو حذفه', 'Deactivate or delete account')} back="/profile" />
      <div className="flex flex-col gap-4">
        {isError && !isFetching && (
          <Notice tone="problem" action={<Button variant="outlined" onClick={() => void refetch()}>{t('إعادة المحاولة', 'Retry')}</Button>}>
            {t('تعذر تحميل حالة حسابك. تحقق من الاتصال ثم أعد المحاولة.', 'We could not load your account status. Check your connection, then retry.')}
          </Notice>
        )}
        {status && !status.available && <Notice tone="problem">{pick(closureProblemTexts.unavailable)}</Notice>}
        {!status && isFetching ? <Loading /> : (
          <div className="grid gap-4 sm:grid-cols-2">
            <Choice
              to={isReady ? next('deactivation') : null}
              icon={CirclePause}
              title={t('إيقاف مؤقت', 'Deactivate')}
              text={t('خذ استراحة للمدة التي تريدها. لن يُمحى شيء، وتعود بتسجيل الدخول.', 'Take a break for as long as you like. Nothing is erased, and you come back by signing in.')}
            />
            <Choice
              to={isReady ? next('deletion') : null}
              icon={Trash2}
              title={t('حذف الحساب', 'Delete')}
              text={t(
                'يُغلق حسابك الآن، وأمامك 30 يومًا للتراجع. بعدها تُمحى بياناتك الشخصية.',
                'Your account closes now. You have 30 days to change your mind. After that, your personal data is erased.',
              )}
            />
          </div>
        )}
      </div>
    </>
  )
}

function Choice({ to, icon: Icon, title, text }: { to: string | null; icon: LucideIcon; title: string; text: string }) {
  const content = (
    <>
      <Icon className="size-8 text-primary" aria-hidden />
      <span className="flex items-center justify-between gap-2 text-xl font-semibold">{title}{to && <ChevronLeft className="flip size-5 text-muted" aria-hidden />}</span>
      <span className="text-muted">{text}</span>
    </>
  )
  const box = 'flex flex-col gap-2 rounded-2xl border border-line bg-surface p-6'
  return to ? <Link to={to} className={cx(box, 'hover:border-primary')}>{content}</Link> : <div aria-disabled className={cx(box, 'opacity-50')}>{content}</div>
}
