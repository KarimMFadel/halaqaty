import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Archive, Share2 } from 'lucide-react'
import { useEffect, useRef } from 'react'
import { NavLink, Outlet, useLocation, useParams } from 'react-router'
import { useUser } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { Badge, IconButton, LoadError, Loading, PageHeader, TabBar, tabClass } from '@/ui'
import { isAccessLost } from './circleErrors'
import { archivedNotice, roleText } from './labels'
import { LeaveCircle } from './LeaveCircle'
import { NotMemberView } from './NotMemberView'
import { joinRequestsQuery, ownedCirclesQuery } from './queries'
import { circleTabs, type CircleTab } from './roleRules'
import { TakeOverCircle } from './TakeOverCircle'
import { circleMembersQuery, circleQuery, isStaffRole, useCircle, useCircleRole } from './useCircle'
import { useCopyLink } from './useCopyLink'
import { useReloadOnNotice } from './useReloadOnNotice'

const tabs: Record<CircleTab, { path: string; text: Text }> = {
  overview: { path: '.', text: ['التفاصيل', 'Details'] },
  sessions: { path: 'sessions', text: ['الجلسات', 'Sessions'] },
  schedule: { path: 'schedule', text: ['المواعيد', 'Schedule'] },
  chat: { path: 'chat', text: ['المحادثة', 'Chat'] },
  members: { path: 'members', text: ['الأعضاء', 'Members'] },
  progress: { path: 'progress', text: ['تقدم الحلقة', 'Circle progress'] },
  excuses: { path: 'excuses', text: ['أعذار الحلقة', 'Circle excuses'] },
  invitations: { path: 'invitations', text: ['دعوة عضو', 'Invite a member'] },
  requests: { path: 'requests', text: ['طلبات الانضمام', 'Join requests'] },
  manage: { path: 'manage', text: ['إدارة الحلقة', 'Manage circle'] },
}

/** Loads the circle and the person's role in it, then shows the pages of the circle under one header. */
export function CircleLayout() {
  const { t } = useLocale()
  const { circleId = '' } = useParams()
  const me = useUser()
  const circle = useQuery(circleQuery(circleId))
  const members = useQuery(circleMembersQuery(circleId))
  const queryClient = useQueryClient()
  useReloadOnNotice(() => {
    for (const part of ['detail', 'members', 'join-requests', 'invitations']) void queryClient.invalidateQueries({ queryKey: ['circle', circleId, part] })
    void queryClient.invalidateQueries(ownedCirclesQuery)
  })

  // A refusal hides what was loaded before: the person may no longer see it.
  if (isAccessLost(circle.error) || isAccessLost(members.error)) return <NotMemberView circleId={circleId} />
  if (!circle.data || !members.data) {
    const error = circle.error ?? members.error
    if (!error) return <Loading label={t('جارٍ تحميل الحلقة...', 'Loading the circle...')} />
    return <LoadError error={error} title={t('تعذر تحميل تفاصيل الحلقة', 'Could not load circle details')} onRetry={() => { void circle.refetch(); void members.refetch() }} />
  }
  if (!members.data.some((member) => member.user_id === me.id)) return <NotMemberView circleId={circleId} />
  return (
    <>
      <CircleHeader />
      <Outlet />
    </>
  )
}

function CircleHeader() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { role } = useCircleRole()
  const copyLink = useCopyLink()
  const requests = useQuery({ ...joinRequestsQuery(circle.id), enabled: isStaffRole(role) && !circle.is_archived })
  const waiting = requests.data?.length ?? 0
  const tabBar = useRef<HTMLDivElement>(null)
  const { pathname } = useLocation()
  // On a phone the open tab may lie outside the scrolled bar.
  useEffect(() => {
    tabBar.current?.querySelector('[aria-current=page]')?.scrollIntoView({ block: 'nearest', inline: 'center' })
  }, [pathname])
  return (
    <>
      <PageHeader
        back="/circles"
        title={<span className="break-words">{circle.name}</span>}
        actions={!circle.is_archived && (
          <>
            <IconButton icon={Share2} label={t('مشاركة رابط الحلقة', 'Share circle link')} onClick={() => void copyLink(circle.invite_link, ['تم نسخ رابط الحلقة', 'Circle link copied'])} />
            <LeaveCircle />
          </>
        )}
      />
      <div className="-mt-4 mb-4 flex flex-wrap gap-2">
        <Badge tone="green">{pick(roleText[role])}</Badge>
        <Badge>{circle.is_private ? t('خاصة', 'Private') : t('عامة', 'Public')}</Badge>
        {circle.is_archived && <Badge tone="gold">{t('مؤرشفة', 'Archived')}</Badge>}
      </div>
      {circle.is_archived && (
        <div className="mb-4 flex flex-wrap items-center gap-3 rounded-xl bg-gold p-4 text-on-gold">
          <Archive className="size-5 shrink-0" aria-hidden />
          <p className="min-w-0 flex-1">{pick(archivedNotice)}</p>
          {circle.can_take_over && <TakeOverCircle />}
        </div>
      )}
      <div ref={tabBar} className="mb-6">
        <TabBar label={t('أقسام الحلقة', 'Circle sections')}>
          {circleTabs(role, circle.is_archived).map((tab) => (
            <NavLink key={tab} to={tabs[tab].path} end={tab === 'overview'} className={({ isActive }) => tabClass(isActive)}>
              {pick(tabs[tab].text)}
              {tab === 'requests' && waiting > 0 && <span className="grid size-6 place-items-center rounded-full bg-primary text-sm text-on-primary">{waiting}</span>}
            </NavLink>
          ))}
        </TabBar>
      </div>
    </>
  )
}
