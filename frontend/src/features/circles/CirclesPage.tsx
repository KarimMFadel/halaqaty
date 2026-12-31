import { useInfiniteQuery, useQuery } from '@tanstack/react-query'
import { Link2, Mail, Plus, Search, SearchX, Users } from 'lucide-react'
import { useSearchParams } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { Button, EmptyState, LinkButton, LoadError, Loading, PageHeader, SectionTitle, SelectField, TabBar, tabClass, TextField } from '@/ui'
import { MyCircleCard, PublicCircleCard } from './CircleCard'
import { JoinPublicCircle } from './JoinPublicCircle'
import { audienceText, languageText, roleText } from './labels'
import { discoverQuery, myCirclesIn, myInvitationsQuery, myJoinRequestsQuery, myOwnershipRequestsQuery, useReloadCircles } from './queries'
import { myCirclesQuery, type CircleRole } from './useCircle'
import { useReloadOnNotice } from './useReloadOnNotice'
import { WaitingJoinRequest } from './WaitingJoinRequest'

const cardGrid = 'grid gap-4 sm:grid-cols-2 xl:grid-cols-3'

/** Changes one search parameter and keeps the rest, so a filtered list can be shared and survives Back. */
function useFilter(name: string) {
  const [params, setParams] = useSearchParams()
  const change = (value: string) =>
    setParams((current) => {
      const next = new URLSearchParams(current)
      if (value) next.set(name, value)
      else next.delete(name)
      return next
    }, { replace: true })
  return [params.get(name) ?? '', change] as const
}

export function CirclesPage() {
  const { t } = useLocale()
  const reload = useReloadCircles()
  useReloadOnNotice(() => void reload())
  const [tab, setTab] = useFilter('tab')
  const invitations = useQuery(myInvitationsQuery)
  const ownership = useQuery(myOwnershipRequestsQuery)
  const waiting = (invitations.data?.length ?? 0) + (ownership.data?.length ?? 0)
  const isDiscovering = tab === 'discover'
  return (
    <>
      <PageHeader
        title={t('الحلقات', 'Circles')}
        actions={
          <>
            <LinkButton to="/my-invitations" variant="text" icon={Mail}>{t('دعواتي', 'My invitations')}{waiting > 0 && ` (${waiting})`}</LinkButton>
            <LinkButton to="/circles/join" variant="outlined" icon={Link2}>{t('لديّ رابط دعوة', 'I have an invite link')}</LinkButton>
            <LinkButton to="/circles/new" icon={Plus}>{t('إنشاء حلقة', 'Create circle')}</LinkButton>
          </>
        }
      />
      <TabBar label={t('الحلقات', 'Circles')}>
        <button type="button" aria-pressed={!isDiscovering} className={tabClass(!isDiscovering)} onClick={() => setTab('')}>{t('حلقاتي', 'My circles')}</button>
        <button type="button" aria-pressed={isDiscovering} className={tabClass(isDiscovering)} onClick={() => setTab('discover')}>{t('اكتشاف', 'Discover')}</button>
      </TabBar>
      <div className="mt-6">{isDiscovering ? <DiscoverCircles /> : <MyCircles />}</div>
    </>
  )
}

const roles = Object.keys(roleText) as CircleRole[]

function MyCircles() {
  const { t, pick } = useLocale()
  const [roleParam, setRole] = useFilter('role')
  const role = roles.find((known) => known === roleParam) ?? null
  const circles = useQuery(myCirclesIn(role))
  const requests = useQuery(myJoinRequestsQuery)
  return (
    <div className="flex flex-col gap-8">
      <section>
        <div className="mb-4 max-w-xs">
          <SelectField label={t('دوري في الحلقة', 'My role')} value={role ?? ''} onChange={(event) => setRole(event.target.value)}>
            <option value="">{t('الكل', 'All')}</option>
            {roles.map((known) => <option key={known} value={known}>{pick(roleText[known])}</option>)}
          </SelectField>
        </div>
        {circles.isPending && <Loading label={t('جارٍ تحميل الحلقات...', 'Loading circles...')} />}
        {circles.error && <LoadError error={circles.error} title={t('تعذّر تحميل الحلقات', 'Could not load circles')} onRetry={() => void circles.refetch()} />}
        {circles.data?.length === 0 && (role ? <EmptyState icon={Users} title={t('لا توجد حلقات بهذا الدور', 'No circles with this role')} /> : <NoCircles />)}
        <ul className={cardGrid}>{circles.data?.map((circle) => <li key={circle.id}><MyCircleCard circle={circle} /></li>)}</ul>
      </section>
      {(requests.data?.length ?? 0) > 0 && (
        <section>
          <SectionTitle>{t('طلبات الانضمام', 'Join requests')}</SectionTitle>
          <ul className="grid gap-4 lg:grid-cols-2">{requests.data!.map((request) => <li key={request.id}><WaitingJoinRequest request={request} /></li>)}</ul>
        </section>
      )}
    </div>
  )
}

export function NoCircles() {
  const { t } = useLocale()
  return (
    <EmptyState
      icon={Users}
      title={t('لا توجد حلقات بعد', 'No circles yet')}
      hint={t('اكتشف الحلقات العامة أو انضم برمز دعوة', 'Discover public circles or join with an invite code')}
      action={<LinkButton to="/circles?tab=discover" icon={Search}>{t('اكتشاف حلقة', 'Discover a circle')}</LinkButton>}
    />
  )
}

function DiscoverCircles() {
  const { t, pick } = useLocale()
  const [search, setSearch] = useFilter('q')
  const [audience, setAudience] = useFilter('audience')
  const [language, setLanguage] = useFilter('language')
  const mine = useQuery(myCirclesQuery)
  const found = useInfiniteQuery(discoverQuery(search))
  const joined = new Set(mine.data?.map((circle) => circle.id))
  // The server searches by name only, so these two narrow what is loaded.
  const circles = found.data?.pages.flatMap((page) => page.data).filter((circle) =>
    !joined.has(circle.id) && (!audience || circle.gender_restriction === audience) && (!language || circle.language === language))
  return (
    <>
      <div className="mb-6 grid items-end gap-4 md:grid-cols-[1fr_12rem_12rem]">
        <form role="search" className="flex items-end gap-2" onSubmit={(event) => { event.preventDefault(); setSearch(String(new FormData(event.currentTarget).get('q')).trim()) }}>
          <div className="flex-1"><TextField key={search} name="q" type="search" maxLength={100} defaultValue={search} label={t('ابحث عن حلقة عامة', 'Search public circles')} /></div>
          <Button type="submit" icon={Search}>{t('بحث', 'Search')}</Button>
        </form>
        <SelectField label={t('الفئة', 'Audience')} value={audience} onChange={(event) => setAudience(event.target.value)}>
          <option value="">{t('الكل', 'All')}</option>
          {Object.entries(audienceText).map(([value, text]) => <option key={value} value={value}>{pick(text)}</option>)}
        </SelectField>
        <SelectField label={t('اللغة', 'Language')} value={language} onChange={(event) => setLanguage(event.target.value)}>
          <option value="">{t('الكل', 'All')}</option>
          {['ar', 'en'].map((code) => <option key={code} value={code}>{pick(languageText(code))}</option>)}
        </SelectField>
      </div>
      {found.isPending && <Loading label={t('جارٍ تحميل الحلقات...', 'Loading circles...')} />}
      {found.error && <LoadError error={found.error} title={t('تعذّر تحميل الحلقات', 'Could not load circles')} onRetry={() => void found.refetch()} />}
      {circles?.length === 0 && !found.hasNextPage && <EmptyState icon={SearchX} title={t('لا توجد حلقات عامة متاحة', 'No public circles')} />}
      <ul className={cardGrid}>{circles?.map((circle) => <li key={circle.id}><PublicCircleCard circle={circle} action={<JoinPublicCircle circle={circle} />} /></li>)}</ul>
      {found.hasNextPage && (
        <div className="mt-6 text-center">
          <Button variant="outlined" busy={found.isFetchingNextPage} onClick={() => void found.fetchNextPage()}>{t('عرض المزيد', 'Show more')}</Button>
        </div>
      )}
    </>
  )
}
