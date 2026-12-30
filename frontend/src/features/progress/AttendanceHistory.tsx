import { useInfiniteQuery, useQueries, useQuery } from '@tanstack/react-query'
import { CalendarDays } from 'lucide-react'
import type { ReactNode } from 'react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { useUser } from '@/auth/store'
import { EmptyState } from '@/ui'
import { attendanceLabel, excuseLabel, useProgressLabels } from './labels'
import { NextPage, RetryNote, Section, StatusChip, RowList } from './parts'
import { circleHistoryQuery, myExcusesQuery, sessionsQuery, type Scope } from './queries'

type SessionHistoryItem = Schema<'SessionHistoryItem'>

/** Every session with its attendance status and completed recitations, newest first. */
export function AttendanceHistory({ scope }: { scope: Scope }) {
  const { t } = useProgressLabels()
  const query = useInfiniteQuery(sessionsQuery(scope, false))
  return (
    <Section query={query}>
      {({ pages }) => {
        const sessions = pages.flatMap((page) => page.data)
        if (sessions.length === 0 && !query.hasNextPage) {
          return <EmptyState icon={CalendarDays} title={t('لا توجد جلسات بعد', 'No sessions yet')} hint={t('ستظهر الجلسات هنا بعد انتهائها.', 'Sessions will appear here once they end.')} />
        }
        return (
          <>
            {scope.kind === 'mine' ? <MySessions sessions={sessions} /> : <SessionRows sessions={sessions} />}
            <NextPage query={query} />
          </>
        )
      }}
    </Section>
  )
}

function SessionRows({ sessions, excuseEntry }: { sessions: SessionHistoryItem[]; excuseEntry?: (session: SessionHistoryItem) => ReactNode }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <RowList>
        {sessions.map((session) => (
          <li key={session.session_id} className="grid gap-x-6 gap-y-1 px-4 py-3 sm:grid-cols-[minmax(12rem,1fr)_minmax(0,2fr)_auto] sm:items-center">
            <div>
              <p className="font-semibold">{labels.weekdayDate(session.started_at)}</p>
              <p className="text-sm text-muted">{labels.name(session.circle_name)}</p>
            </div>
            <div className="text-sm">
              {session.recitations.length === 0 && <p className="text-muted">{t('دون تلاوة مكتملة', 'No completed recitation')}</p>}
              {session.recitations.map((recitation) => (
                <p key={recitation.id}>{labels.facts(labels.recitationTitle(recitation), t('تلاوة مكتملة', 'completed recitation'))}</p>
              ))}
              {session.attendance_status === null && <p className="text-muted">{t('لا تدخل في نسب الحضور.', 'Not counted in the rates.')}</p>}
            </div>
            <div className="flex flex-wrap items-center gap-2 sm:justify-end">
              <StatusChip label={attendanceLabel(session.attendance_status)} />
              {excuseEntry?.(session)}
            </div>
          </li>
        ))}
      </RowList>
  )
}

/** The student's own sessions, with their excuse for each. */
function MySessions({ sessions }: { sessions: SessionHistoryItem[] }) {
  const { t, facts, name, date } = useProgressLabels()
  const { id: myId } = useUser()
  const circles = useQuery(circleHistoryQuery).data ?? []
  const circleIds = [...new Set(sessions.map((session) => session.circle_id))]
  const excuses = useQueries({ queries: circleIds.map((circleId) => myExcusesQuery(circleId, myId)) })
  const failed = excuses.filter((query) => query.isError)

  const entry = (session: SessionHistoryItem) => {
    const known = excuses[circleIds.indexOf(session.circle_id)]?.data
    // While it is unknown, the action could hide an existing request.
    if (!known) return null
    const excuse = known.get(session.session_id)
    const sessionName = facts(name(session.circle_name), date(session.started_at))
    if (excuse) {
      return (
        <Link to={`/excuses/${excuse.id}`} className="flex min-h-12 items-center rounded-xl hover:opacity-80">
          <StatusChip label={excuseLabel(excuse)} tone={excuse.is_applicable && excuse.status === 'pending' ? 'gold' : 'soft'} />
        </Link>
      )
    }
    if (!canExcuse(session, circles)) return null
    return (
      <Link to={`/circles/${session.circle_id}/excuses?session_id=${session.session_id}`} aria-label={`${t('اعتذار', 'Excuse')}: ${sessionName}`} className="inline-flex min-h-12 min-w-12 items-center justify-center rounded-xl px-3 font-semibold text-primary hover:bg-soft">
        {t('اعتذار', 'Excuse')}
      </Link>
    )
  }
  return (
    <>
      {failed.length > 0 && <RetryNote message={t('تعذر تحميل بعض الأعذار.', 'Some excuses could not be loaded.')} onRetry={() => failed.forEach((query) => void query.refetch())} />}
      <SessionRows sessions={sessions} excuseEntry={entry} />
    </>
  )
}

/** Only an absence can be excused, and only in a circle the student is known to be still in. */
export function canExcuse(session: Pick<SessionHistoryItem, 'attendance_status' | 'circle_id'>, circles: Pick<Schema<'CircleHistoryPage'>['data'][number], 'circle_id' | 'is_active_member'>[]) {
  const isMissed = session.attendance_status === 'absent' || session.attendance_status === 'excused'
  return isMissed && circles.some((circle) => circle.circle_id === session.circle_id && circle.is_active_member)
}
