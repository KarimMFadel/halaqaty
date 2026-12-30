import { Navigate, Outlet, useLocation } from 'react-router'
import { currentTermsVersion, retryAccount, signOut, useAuth } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { Button, Loading, LoadError } from '@/ui'
import { ApiError } from '@/api/errors'

const offline = new ApiError(0, null)

/** Waits for the stored session, and holds an account that does not open on its own page. */
export function AuthRoot() {
  const { t } = useLocale()
  const status = useAuth((state) => state.status)
  const isReturn = useAuth((state) => state.accountReturn !== null)
  const { pathname } = useLocation()
  if (pathname.startsWith('/legal/')) return <Outlet />
  if (status === 'starting') return <div className="grid min-h-dvh place-items-center"><Loading label={t('جارٍ فتح حسابك...', 'Opening your account...')} /></div>
  if (status === 'unreachable') {
    return (
      <main className="mx-auto grid min-h-dvh max-w-lg content-center gap-3 p-4">
        <LoadError error={offline} onRetry={() => void retryAccount()} />
        <Button variant="text" onClick={() => void signOut()}>{t('تسجيل الخروج', 'Sign out')}</Button>
      </main>
    )
  }
  if (status === 'held') {
    const path = isReturn ? '/account-return' : '/account-closed'
    if (pathname !== path) return <Navigate to={path} replace />
  } else if (pathname === '/account-return' || pathname === '/account-closed') {
    return <Navigate to="/" replace />
  }
  return <Outlet />
}

/** Pages for visitors. A signed-in person goes on to where they were heading. */
export function VisitorsOnly() {
  const isOpen = useAuth((state) => state.status === 'open')
  const from = (useLocation().state as { from?: string } | null)?.from
  return isOpen ? <Navigate to={from ?? '/home'} replace /> : <Outlet />
}

/** Pages for signed-in people: terms first, then the profile with the date of birth, then the site. */
export function SignedInOnly() {
  const status = useAuth((state) => state.status)
  const user = useAuth((state) => state.user)
  const { pathname, search } = useLocation()
  if (status !== 'open' || !user) return <Navigate to="/welcome" replace state={{ from: pathname + search }} />
  // Closing the account stays possible without accepting anything.
  if (pathname.startsWith('/account-closure')) return <Outlet />
  const gate = user.terms_version !== currentTermsVersion ? '/terms' : user.birth_year == null ? '/complete-profile' : null
  if (gate) return pathname === gate ? <Outlet /> : <Navigate to={gate} replace />
  if (pathname === '/terms' || pathname === '/complete-profile') return <Navigate to="/home" replace />
  return <Outlet />
}
