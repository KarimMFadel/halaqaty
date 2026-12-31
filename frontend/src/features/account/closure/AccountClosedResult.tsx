import { useNavigate } from 'react-router'
import { useLocale, type Text } from '@/i18n/locale'
import { clockTime, fullDate } from '@/lib/dates'
import { Button } from '@/ui'
import { NoticePage } from '../NoticePage'
import { leaveClosedAccount, type ClosedAccount } from './closeAccount'

/** The result of closing an account. It never says that the account was deleted (FR-020). */
export function AccountClosedResult({ closed }: { closed: ClosedAccount }) {
  const { t, pick } = useLocale()
  const navigate = useNavigate()
  const { title, text } = describe(closed)
  const leave = () => {
    leaveClosedAccount()
    // Forgets the closing page, which the guard would open again after a sign-in.
    void navigate('/welcome', { replace: true, state: null })
  }
  return (
    <NoticePage title={pick(title)}>
      <p className="text-lg">{pick(text)}</p>
      <Button onClick={leave}>{t('تم', 'Done')}</Button>
    </NoticePage>
  )
}

function describe({ kind, eraseAfter, isCertain }: ClosedAccount): { title: Text; text: Text } {
  if (!isCertain) {
    return {
      title: ['تحقق من حسابك', 'Check your account'],
      text: kind === 'deletion'
        ? ['ربما أُغلق حسابك. سجّل الدخول لمعرفة ذلك.', 'Your account may be closed. Sign in to find out.']
        : ['ربما توقف حسابك بالفعل. إذا سجّلت الدخول فسيعود للعمل.', 'Your account may already be deactivated. Signing in makes it active again.'],
    }
  }
  if (!eraseAfter) {
    return {
      title: ['حسابك متوقف مؤقتًا', 'Your account is deactivated'],
      text: ['لم يُمحَ شيء. سجّل الدخول متى أردت العودة.', 'Nothing was erased. Sign in whenever you want to come back.'],
    }
  }
  return {
    title: ['أُغلق حسابك', 'Your account is closed'],
    text: [
      `ستُمحى بياناتك الشخصية بعد ${fullDate(eraseAfter, 'ar')}، الساعة ${clockTime(eraseAfter, 'ar')}. للتراجع، سجّل الدخول قبل هذا الموعد.`,
      `Your personal data will be erased after ${fullDate(eraseAfter, 'en')} at ${clockTime(eraseAfter, 'en')}. To change your mind, sign in before then.`,
    ],
  }
}
