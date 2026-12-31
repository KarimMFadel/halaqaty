import type { ReactNode } from 'react'
import { useSearchParams } from 'react-router'
import { TabBar, tabClass } from '@/ui'
import { AttendanceHistory } from './AttendanceHistory'
import { useProgressLabels, type Recitation } from './labels'
import { Overview } from './Overview'
import { ownCircle, type Scope } from './queries'
import { QuranMap } from './QuranMap'
import { RecitationList } from './RecitationList'
import { Statistics } from './Statistics'

const tabs = ['overview', 'attendance', 'map', 'recitations', 'statistics'] as const
export type ProgressTab = (typeof tabs)[number]

const isTab = (value: string | null): value is ProgressTab => (tabs as readonly (string | null)[]).includes(value)

export interface ProgressLinks {
  surah: (surahId: number) => string
  /** The address of a recitation. Staff have no page for a single record: it opens over the list. */
  recitation?: (recitation: Recitation) => string
}

/** The open part of a progress page, kept in the address so that Back and a reload restore it. */
export function useProgressTab() {
  const [search, setSearch] = useSearchParams()
  const named = search.get('tab')
  return {
    tab: isTab(named) ? named : 'overview',
    openTab: (tab: ProgressTab) => setSearch((params) => { params.set('tab', tab); return params }, { replace: true, preventScrollReset: true }),
  }
}

interface ProgressTabsProps {
  scope: Scope
  links: ProgressLinks
  /** Shown over the opened part, such as the choice of circles. */
  filter?: ReactNode
  /** What stands beside the summary on the overview. */
  aside?: ReactNode
  mapHint?: string
  /** True for former staff, whose periods end in the past. */
  endsWithAccess?: boolean
}

/** Brings the open tab into view, where a phone shows only some of them. */
const showTab = (tab: HTMLElement | null) => tab?.scrollIntoView({ block: 'nearest', inline: 'center' })

/** Everything recorded about one student: their own page, or the page their circle's staff see. */
export function ProgressTabs({ scope, links, filter, aside, mapHint, endsWithAccess = false }: ProgressTabsProps) {
  const { t } = useProgressLabels()
  const { tab, openTab } = useProgressTab()
  const names: Record<ProgressTab, string> = {
    overview: t('نظرة عامة', 'Overview'),
    attendance: t('الحضور', 'Attendance'),
    map: t('الخريطة', 'Quran map'),
    recitations: t('التلاوات', 'Recitations'),
    statistics: t('الإحصائيات', 'Statistics'),
  }
  return (
    <>
      <TabBar label={t('أقسام التقدم', 'Progress sections')}>
        {tabs.map((name) => (
          <button key={name} ref={tab === name ? showTab : undefined} type="button" aria-current={tab === name ? 'page' : undefined} onClick={() => openTab(name)} className={tabClass(tab === name)}>{names[name]}</button>
        ))}
      </TabBar>
      <div className="flex flex-col gap-4 pt-5">
        {filter}
        {tab === 'overview' && <Overview scope={ownCircle(scope)} links={links} aside={aside} endsWithAccess={endsWithAccess} onOpenTab={openTab} />}
        {tab === 'attendance' && <AttendanceHistory scope={ownCircle(scope)} />}
        {tab === 'map' && <QuranMap scope={scope} hint={mapHint} surahLink={links.surah} />}
        {tab === 'recitations' && <RecitationList scope={scope} links={links} />}
        {tab === 'statistics' && <Statistics scope={ownCircle(scope)} endsWithAccess={endsWithAccess} />}
      </div>
    </>
  )
}
