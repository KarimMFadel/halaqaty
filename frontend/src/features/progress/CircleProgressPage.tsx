import { useQuery } from '@tanstack/react-query'
import { ChevronLeft, Heart, LogOut, Users } from 'lucide-react'
import { Link, useLocation, useNavigate } from 'react-router'
import type { Schema } from '@/api/client'
import { EmptyState, LinkButton, PageHeader, PersonInitial } from '@/ui'
import { useProgressLabels } from './labels'
import { CoverageBar, NoResults, Panel, RowList, SearchField, Section, StatusChip, Unavailable } from './parts'
import { formerCirclesPath, myProgressPath } from './paths'
import { circleProgressQuery, endedSessionsQuery, isUnavailable, surahInsightsQuery } from './queries'
import { matchesName } from './search'
import { useStaffCircle } from './useStaffStudent'

type Student = Schema<'CircleProgressSummary'>['data'][number]
const recentSessionCount = 8

/** A circle's students and weak Surahs over 30 days, for its current or former staff. */
export function CircleProgressPage() {
  const labels = useProgressLabels()
  const { t } = labels
  const { circleId, circleName, isFormer, base } = useStaffCircle()
  const summary = useQuery(circleProgressQuery(circleId))
  // The circle's own header already names it and this tab for current staff.
  const header = (facts?: string) => isFormer
    ? <PageHeader title={t('تقدم الحلقة', 'Circle progress')} subtitle={labels.facts(circleName, facts)} back={formerCirclesPath} />
    : facts && <p className="mb-4 text-muted">{facts}</p>
  if (isUnavailable(summary.error)) {
    return (
      <>
        {isFormer && <PageHeader title={t('تقدم الحلقة', 'Circle progress')} back={formerCirclesPath} />}
        <Unavailable action={!isFormer && <LinkButton to={myProgressPath(circleId)}>{t('تقدمي', 'My progress')}</LinkButton>} />
      </>
    )
  }
  const accessUntil = summary.data?.access_until
  return (
    <>
      {header(accessUntil ? labels.readOnlyUntil(accessUntil) : undefined)}
      <div className="grid items-start gap-5 xl:grid-cols-[minmax(0,1fr)_20rem]">
        <Section query={summary}>{({ data, access_until }) => <Students students={data} endsWithAccess={access_until !== null} base={base} />}</Section>
        <div className="grid items-start gap-5 md:grid-cols-2 xl:grid-cols-1">
          <Insights circleId={circleId} />
          {!isFormer && <SessionSummaries circleId={circleId} base={base} />}
        </div>
      </div>
    </>
  )
}

function Students({ students, endsWithAccess, base }: { students: Student[]; endsWithAccess: boolean; base: string }) {
  const { t } = useProgressLabels()
  // Kept with this page of the browser's history, so Back restores it without putting a name in the address.
  const { state, search } = useLocation() as { state: { studentQuery?: string } | null; search: string }
  const navigate = useNavigate()
  const query = state?.studentQuery ?? ''
  const find = (studentQuery: string) => void navigate({ search }, { replace: true, state: { ...state, studentQuery }, preventScrollReset: true })
  if (students.length === 0) {
    return <EmptyState icon={Users} title={t('لا يوجد طلاب بعد', 'No students yet')} hint={t('سيظهر طلاب الحلقة هنا بعد انضمامهم.', 'Students appear here after they join.')} />
  }
  const matches = students.filter((student) => matchesName(query, student.display_name === 'Member' ? t('عضو', 'Member') : student.display_name))
  return (
    <section className="flex min-w-0 flex-col gap-3">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <SearchField label={t('ابحث عن طالب', 'Search students')} value={query} onChange={find} />
        <p className="text-sm text-muted">{endsWithAccess ? t('آخر 30 يومًا من وصولك', 'Your last 30 days of access') : t('آخر 30 يومًا', 'Last 30 days')}</p>
      </div>
      {matches.length === 0
        ? <NoResults hint={t('ابحث باسم الطالب.', 'Search by student name.')} onClear={() => find('')} />
        : <RowList>{matches.map((student) => <StudentRow key={student.student_id} student={student} to={`${base}/students/${student.student_id}`} />)}</RowList>}
    </section>
  )
}

function StudentRow({ student, to }: { student: Student; to: string }) {
  const labels = useProgressLabels()
  const { t } = labels
  const without = student.sessions_without_recitation
  return (
    <li>
      <Link to={to} className="flex items-center gap-3 px-4 py-3 hover:bg-soft/50">
        <PersonInitial name={student.display_name === 'Member' ? t('عضو', 'Member') : student.display_name} />
        <span className="grid min-w-0 flex-1 gap-x-6 gap-y-2 sm:grid-cols-[minmax(0,1.4fr)_minmax(0,1fr)_minmax(0,1fr)] sm:items-center">
          <span className="flex flex-col gap-1">
            <span className="font-semibold">{labels.person(student.display_name)}</span>
            <span className="text-sm text-muted">{student.last_practiced_at ? `${t('آخر تلاوة', 'Last recitation')}: ${labels.date(student.last_practiced_at)}` : t('لا توجد تلاوات بعد', 'No recitations yet')}</span>
            {student.is_active_member === false && <StatusChip label={{ icon: LogOut, text: ['ليس عضوًا حاليًا', 'Not a current member'] }} />}
            {student.support_flag && (
              <>
                <StatusChip tone="gold" label={{ icon: Heart, text: ['قد يحتاج إلى دعم', 'May need support'] }} />
                {without !== null && <span className="text-sm text-muted">{t(`حضر ${labels.sessions(without)} دون تلاوة مكتملة.`, `Attended ${labels.sessions(without)} without a completed recitation.`)}</span>}
              </>
            )}
          </span>
          <RateLine name={t('الحضور', 'Attendance')} rate={student.attendance} />
          <RateLine name={t('التسميع', 'Practice')} rate={student.practice} />
        </span>
        <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
      </Link>
    </li>
  )
}

function RateLine({ name, rate }: { name: string; rate: Schema<'Rate'> }) {
  const labels = useProgressLabels()
  return (
    <span className="flex flex-col gap-1 text-sm">
      <span className="flex flex-wrap justify-between gap-x-2">
        <span className="text-muted">{name}</span>
        <span><strong className={rate.percent === null ? 'font-normal text-muted' : undefined}>{labels.rate(rate)}</strong>{rate.percent !== null && <span className="text-muted"> ({labels.rateCounts(rate)})</span>}</span>
      </span>
      {rate.percent !== null && <CoverageBar percent={rate.percent} />}
    </span>
  )
}

/** Surahs that received weak grades in the circle. */
function Insights({ circleId }: { circleId: string }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <Panel title={t('سور تحتاج إلى عناية', 'Surahs needing attention')}>
      <Section query={useQuery(surahInsightsQuery(circleId))}>
        {(insights) => insights.length === 0 ? <p className="text-sm text-muted">{t('لا توجد تقييمات ضعيفة في هذه الفترة.', 'No weak grades in this period.')}</p> : (
          <ul className="divide-y divide-line">
            {insights.map((insight) => (
              <li key={insight.surah_id} className="py-3 first:pt-0 last:pb-0">
                <p className="font-semibold">{labels.surah({ name_arabic: insight.surah_name_arabic, name_transliterated: insight.surah_name_transliterated })}</p>
                <p className="text-sm text-muted">
                  {labels.facts(
                    t(`تقييمات «يحتاج مراجعة» أو «إعادة»: ${insight.weak_grade_count}`, `“Needs review” or “Repeat” grades: ${insight.weak_grade_count}`),
                    t(`عدد الطلاب: ${insight.student_count}`, `students: ${insight.student_count}`),
                  )}
                </p>
              </li>
            ))}
          </ul>
        )}
      </Section>
    </Panel>
  )
}

/** The latest ended sessions, each with who recited and the reports for parents. */
function SessionSummaries({ circleId, base }: { circleId: string; base: string }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <Panel title={t('ملخصات الجلسات', 'Session summaries')}>
      <Section query={useQuery(endedSessionsQuery(circleId))}>
        {(sessions) => {
          const held = sessions.flatMap(({ id, actual_start }) => (actual_start ? [{ id, startedAt: actual_start }] : []))
          if (held.length === 0) return <p className="text-sm text-muted">{t('ستظهر الجلسات هنا بعد انتهائها.', 'Sessions will appear here once they end.')}</p>
          return (
            <ul className="divide-y divide-line">
              {held.slice(0, recentSessionCount).map(({ id, startedAt }) => (
                <li key={id}><Link to={`${base}/sessions/${id}`} className="flex min-h-12 items-center justify-between gap-2 py-2 font-semibold hover:text-primary">{labels.dateTime(startedAt)}<ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden /></Link></li>
              ))}
            </ul>
          )
        }}
      </Section>
    </Panel>
  )
}
