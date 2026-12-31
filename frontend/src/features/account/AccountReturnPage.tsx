import { finishAccountReturn, restoreAccount, signOut, useAuth, type HeldProblem } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { clockTime, fullDate } from '@/lib/dates'
import { Button } from '@/ui'
import { Notice } from './Notice'
import { NoticePage } from './NoticePage'

const problemTexts: Record<HeldProblem, Text> = {
  refused: ['تعذر استرجاع الحساب. إذا مر الموعد فلا يمكن استرجاعه. وإلا فسجّل الدخول مرة أخرى.', 'We could not restore your account. If the date has passed, it cannot be restored. Otherwise, sign in again.'],
  'try-again': ['تعذر إكمال الطلب. لم يتغير شيء. حاول مرة أخرى.', 'We could not complete this. Nothing changed. Try again.'],
  offline: ['لا يوجد اتصال بالإنترنت.', 'There is no internet connection.'],
}

/** Shown after signing in to an account waiting for erasure. The person restores it or signs out. */
export function AccountReturnPage() {
  const { t, pick, language } = useLocale()
  const back = useAuth((auth) => auth.accountReturn)
  // Leaving clears the state just before the next page replaces this one.
  if (!back) return null
  if (back.restored) {
    return (
      <NoticePage title={t('عاد حسابك، وأُلغي موعد المحو.', 'Your account is back, and the erasure date is cancelled.')}>
        <Button onClick={finishAccountReturn}>{t('متابعة', 'Continue')}</Button>
      </NoticePage>
    )
  }
  const date = fullDate(back.eraseAfter, language)
  const time = clockTime(back.eraseAfter, language)
  return (
    <NoticePage title={t('حسابك مغلق', 'Your account is closed')}>
      <p className="text-lg">
        {t(
          `طلبت حذف حسابك. ستُمحى بياناتك الشخصية بعد ${date}، الساعة ${time}. يمكنك استرجاع حسابك قبل هذا الموعد.`,
          `You asked to delete your account. Your personal data will be erased after ${date} at ${time}. You can restore your account before then.`,
        )}
      </p>
      <p>{t('يعود إليك ملفك ورسائلك وإعداداتك وعضوياتك الباقية.', 'Your profile, messages, settings, and remaining memberships come back.')}</p>
      <p>{t('لا تعود ملكية الحلقات التي نقلتها، ولا تنشط الحلقات التي أُرشفت.', 'Circles you handed over stay with their new owner, and archived circles stay archived.')}</p>
      {back.problem && <Notice tone="problem">{pick(problemTexts[back.problem])}</Notice>}
      <Button onClick={() => void restoreAccount()} busy={back.busy}>{t('استرجاع الحساب', 'Restore account')}</Button>
      <Button variant="outlined" onClick={() => void signOut()} disabled={back.busy}>{t('تسجيل الخروج', 'Sign out')}</Button>
    </NoticePage>
  )
}
