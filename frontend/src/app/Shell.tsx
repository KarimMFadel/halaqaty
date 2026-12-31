import { CalendarDays, ChartNoAxesColumn, CircleUserRound, House, MessagesSquare, Users } from 'lucide-react'
import { Suspense } from 'react'
import { NavLink, Outlet, ScrollRestoration } from 'react-router'
import { useUser } from '@/auth/store'
import { TimeZoneSaver } from '@/features/account/TimeZoneSaver'
import { LiveSessionDock } from '@/features/sessions/LiveSessionDock'
import { NotificationBell } from '@/features/notifications/NotificationBell'
import { WarningOpener } from '@/features/moderation/WarningOpener'
import { useLocale, type Text } from '@/i18n/locale'
import { cx, Loading, PersonInitial } from '@/ui'

const links: { to: string; text: Text; icon: typeof House; wideOnly?: boolean }[] = [
  { to: '/home', text: ['الرئيسية', 'Home'], icon: House },
  { to: '/circles', text: ['الحلقات', 'Circles'], icon: Users },
  { to: '/chats', text: ['المحادثات', 'Chats'], icon: MessagesSquare },
  { to: '/calendar', text: ['التقويم', 'Calendar'], icon: CalendarDays, wideOnly: true },
  { to: '/progress', text: ['تقدمي', 'My progress'], icon: ChartNoAxesColumn, wideOnly: true },
  { to: '/profile', text: ['حسابي', 'Profile'], icon: CircleUserRound },
]

export function Logo({ className }: { className?: string }) {
  const base = import.meta.env.BASE_URL
  return (
    <picture>
      <source srcSet={`${base}logo-dark.svg`} media="(prefers-color-scheme: dark)" />
      <img src={`${base}logo.svg`} alt="" className={className} />
    </picture>
  )
}

/** The frame of every signed-in page: a side bar on wide screens, a bottom bar on narrow ones. */
export function Shell() {
  const { t, pick } = useLocale()
  const user = useUser()
  return (
    <div className="lg:grid lg:min-h-dvh lg:grid-cols-[16rem_1fr]">
      <a href="#main" className="absolute start-4 -top-24 z-50 rounded-b-xl bg-primary px-4 py-3 text-on-primary focus:top-0">{t('انتقل إلى المحتوى', 'Skip to content')}</a>
      <aside className="sticky top-0 hidden h-dvh flex-col gap-1 border-e border-line bg-surface p-4 lg:flex">
        <NavLink to="/home" className="mb-6 flex items-center gap-3 px-2 text-2xl font-bold">
          <Logo className="size-10" />{t('حلقاتي', 'Halaqaty')}
        </NavLink>
        <nav aria-label={t('القائمة الرئيسية', 'Main menu')} className="flex flex-col gap-1">
          {links.map(({ to, text, icon: Icon }) => (
            <NavLink key={to} to={to} className={({ isActive }) => cx('flex min-h-12 items-center gap-3 rounded-xl px-4 font-semibold', isActive ? 'bg-soft text-on-soft' : 'text-muted hover:bg-surface-variant hover:text-ink')}>
              <Icon className="size-5" aria-hidden />{pick(text)}
            </NavLink>
          ))}
        </nav>
      </aside>
      <div className="flex min-w-0 flex-col pb-20 lg:pb-0">
        <header className="sticky top-0 z-20 flex h-16 items-center gap-2 border-b border-line bg-canvas px-4 lg:px-8">
          <NavLink to="/home" className="flex items-center gap-2 text-xl font-bold lg:hidden"><Logo className="size-8" />{t('حلقاتي', 'Halaqaty')}</NavLink>
          <div className="ms-auto flex items-center gap-1">
            <NavLink to="/calendar" aria-label={t('التقويم', 'Calendar')} className="grid size-12 place-items-center rounded-xl hover:bg-soft lg:hidden"><CalendarDays className="size-5" aria-hidden /></NavLink>
            <NotificationBell />
            <NavLink to="/profile" className="hidden items-center gap-2 rounded-xl px-2 py-1 hover:bg-soft lg:flex">
              <PersonInitial name={user.display_name} className="size-9" /><span className="max-w-48 truncate font-semibold">{user.display_name}</span>
            </NavLink>
          </div>
        </header>
        <main id="main" tabIndex={-1} className="mx-auto w-full max-w-6xl flex-1 px-4 py-6 focus:outline-none lg:px-8">
          <Suspense fallback={<Loading />}><Outlet /></Suspense>
        </main>
        <LiveSessionDock />
      </div>
      <nav aria-label={t('القائمة الرئيسية', 'Main menu')} className="fixed inset-x-0 bottom-0 z-20 grid grid-cols-4 border-t border-line bg-surface lg:hidden">
        {links.filter((link) => !link.wideOnly).map(({ to, text, icon: Icon }) => (
          <NavLink key={to} to={to} className={({ isActive }) => cx('flex min-h-16 flex-col items-center justify-center text-sm font-semibold', isActive ? 'text-primary' : 'text-muted')}>
            <Icon className="size-6" aria-hidden />{pick(text)}
          </NavLink>
        ))}
      </nav>
      <WarningOpener />
      <TimeZoneSaver />
      <ScrollRestoration />
    </div>
  )
}
