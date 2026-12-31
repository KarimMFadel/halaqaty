import { Link, useLocation } from 'react-router'
import { errorText } from '@/api/errors'
import { useAuth } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import './account.css'
import { CircleArch } from './CircleArch'
import { AccountClosedResult } from './closure/AccountClosedResult'
import { useClosedAccount } from './closure/closeAccount'
import { legalTexts } from './legalText'
import { VisitorHeader } from './VisitorHeader'

/** The first page a visitor sees. It also says that an account was just closed here. */
export function WelcomePage() {
  const { t, pick } = useLocale()
  const { state } = useLocation()
  const closed = useClosedAccount()
  const isSessionEnded = useAuth((auth) => auth.error === 'session-missing')
  if (closed) return <AccountClosedResult closed={closed} />
  return (
    <div className="court flex min-h-dvh flex-col overflow-hidden">
      <div className="mx-auto flex w-full max-w-7xl flex-1 flex-col px-4 sm:px-8 lg:px-12">
        <VisitorHeader />
        {isSessionEnded && <p role="alert" className="rounded-xl bg-white px-5 py-3 font-semibold text-[#075039]">{pick(errorText('session-missing'))}</p>}
        <main className="grid flex-1 items-center gap-x-16 gap-y-10 pt-8 lg:grid-cols-2 lg:pt-0">
          <div className="lg:pb-16">
            <h1 className="text-4xl leading-tight font-bold text-balance sm:text-5xl lg:text-[clamp(2.25rem,3.6vw,3.5rem)]">
              <span className="rtl:sm:whitespace-nowrap">{t('حلقة تحفيظ القرآن،', 'Quran memorization circles,')}</span> {t('أينما كنتم', 'wherever you are')}
            </h1>
            <p className="court-muted mt-5 max-w-xl text-lg sm:text-xl">
              {t(
                'يجتمع المعلم وطلابه بالصوت، ويعرف كل طالب متى يأتي دوره، ويبقى تقييم كل تلاوة محفوظًا.',
                'Teachers and students meet by voice, every student knows when their turn comes, and the grade of each recitation is kept.',
              )}
            </p>
            <div className="mt-9 flex flex-col gap-3 sm:flex-row">
              <Link to="/login" state={state} className="court-action">{t('تسجيل الدخول', 'Sign in')}</Link>
              <Link to="/register" state={state} className="court-quiet">{t('إنشاء حساب', 'Register')}</Link>
            </div>
            <p className="court-muted mt-6">{t('مجاني وبلا إعلانات. لمن عمره 13 سنة فأكثر.', 'Free and without ads. For people aged 13 and over.')}</p>
            <p className="mt-2 flex flex-wrap gap-x-6">
              {legalTexts.map(({ name, title }) => (
                <Link key={name} to={`/legal/${name}`} className="flex min-h-12 items-center underline underline-offset-4">{pick(title)}</Link>
              ))}
            </p>
          </div>
          <CircleArch className="mx-auto h-96 w-full max-w-sm self-end sm:h-120 lg:h-[min(46rem,calc(100dvh-6rem))] lg:max-w-xl" />
        </main>
      </div>
    </div>
  )
}
