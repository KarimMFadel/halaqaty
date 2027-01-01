import { useQuery } from '@tanstack/react-query'
import { Ban, Bell, BookOpen, ChartNoAxesColumn, ChevronLeft, FileText, Flag, History, Lock, LogOut, TriangleAlert, UserCog, type LucideIcon } from 'lucide-react'
import { Link } from 'react-router'
import { api, unwrap } from '@/api/client'
import { signOut, useAuth, useUser } from '@/auth/store'
import { unknownText, useLocale } from '@/i18n/locale'
import { Button, Card, Loading, LoadError, PageHeader, PersonInitial } from '@/ui'
import { ProfileForm } from './ProfileForm'
import { profileQuery } from './profileQuery'

const warningsQuery = {
  queryKey: ['account', 'has-warning'],
  queryFn: async () => (await unwrap(api.GET('/users/me/warnings'))).data.length > 0,
}

export function ProfilePage() {
  const { t } = useLocale()
  const { data: profile, error, refetch } = useQuery(profileQuery)
  return (
    <>
      <PageHeader title={t('الملف الشخصي', 'Profile')} />
      <div className="grid items-start gap-6 lg:grid-cols-[20rem_minmax(0,1fr)]">
        <AccountLinks />
        <div className="min-w-0 max-lg:order-first">
          {profile ? <ProfileForm profile={profile} /> : error ? <LoadError error={error} onRetry={() => void refetch()} /> : <Loading label={t('جارٍ تحميل ملفك الشخصي...', 'Loading your profile...')} />}
        </div>
      </div>
    </>
  )
}

/** Who is signed in, and everything about the account that has its own page. */
function AccountLinks() {
  const { t } = useLocale()
  const user = useUser()
  const busy = useAuth((auth) => auth.busy)
  // The entry is only a shortcut: without an answer it stays away.
  const { data: hasWarning } = useQuery(warningsQuery)
  const language = { ar: 'العربية', en: 'English' }[user.preferred_language ?? 'ar'] ?? t(...unknownText)
  return (
    <div className="flex flex-col gap-4">
      <Card className="flex items-center gap-4 p-5">
        <PersonInitial name={user.display_name} className="size-16 text-2xl" />
        <div className="min-w-0">
          <p className="truncate text-lg font-semibold"><bdi>{user.full_name?.trim() || user.display_name}</bdi></p>
          <p className="truncate text-muted"><bdi>{user.display_name}</bdi> · <bdi>{language}</bdi></p>
        </div>
      </Card>
      <LinkGroup title={t('متابعتي', 'My record')}>
        <EntryLink to="/progress" icon={ChartNoAxesColumn} text={t('تقدمي', 'My progress')} />
        <EntryLink to="/progress/former-circles" icon={History} text={t('الحلقات السابقة', 'Former circles')} />
      </LinkGroup>
      <LinkGroup title={t('الحساب والدعم', 'Account & support')}>
        {hasWarning && <EntryLink to="/warnings" icon={TriangleAlert} text={t('تحذير على حسابك', 'Warning on your account')} />}
        {user.is_staff && <EntryLink to="/staff/reports" icon={Flag} text={t('البلاغات', 'Reports')} />}
        <EntryLink to="/notification-settings" icon={Bell} text={t('الإشعارات', 'Notifications')} />
        <EntryLink to="/blocked" icon={Ban} text={t('المحظورون', 'Blocked people')} />
        <EntryLink to="/legal/terms" icon={FileText} text={t('الشروط الكاملة', 'Full terms of use')} hint={user.terms_version && t(`وافقت على نسخة \u2066${user.terms_version}\u2069`, `You agreed to the version of ${user.terms_version}`)} />
        <EntryLink to="/legal/privacy" icon={Lock} text={t('سياسة الخصوصية', 'Privacy policy')} />
        <EntryLink to="/profile/data-sources" icon={BookOpen} text={t('مصادر البيانات', 'Data sources')} />
        <EntryLink to="/account-closure" icon={UserCog} text={t('إيقاف الحساب أو حذفه', 'Deactivate or delete account')} />
      </LinkGroup>
      <Button variant="outlined" icon={LogOut} className="border-danger! text-danger!" busy={busy} onClick={() => void signOut()}>{t('تسجيل الخروج', 'Logout')}</Button>
    </div>
  )
}

function LinkGroup({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <Card className="p-2">
      <h2 className="px-3 pt-2 pb-1 font-semibold">{title}</h2>
      <nav aria-label={title} className="flex flex-col">{children}</nav>
    </Card>
  )
}

function EntryLink({ to, icon: Icon, text, hint }: { to: string; icon: LucideIcon; text: string; hint?: string | null }) {
  return (
    <Link to={to} className="flex min-h-12 items-center gap-3 rounded-lg px-3 py-1.5 hover:bg-soft">
      <Icon className="size-5 shrink-0 text-primary" aria-hidden />
      <span className="min-w-0 flex-1">{text}{hint && <span className="block text-sm text-muted">{hint}</span>}</span>
      <ChevronLeft className="flip size-4 shrink-0 text-muted" aria-hidden />
    </Link>
  )
}
