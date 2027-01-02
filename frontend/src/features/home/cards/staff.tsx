import { BookOpen, ChartNoAxesColumn, Check, Flag, Heart } from 'lucide-react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { staffPath } from '@/features/progress/paths'
import { summaryPath } from '@/features/sessions/paths'
import { cx } from '@/ui'
import { nounAfter } from '../counts'
import { useHomeTexts } from '../useHomeTexts'
import { HomeCard, type Tone } from './HomeCard'
import { OpenOne, type Destination } from './OpenOne'
import { Preparation, roomButton } from './SessionBlock'

const studentPath = (circleId: string, studentId: string) => `${staffPath(circleId, false)}/students/${studentId}`

/** More marks than this say less than the sentence above them. */
const marksAtMost = 26

/** Which students of the session's circle still have no assignment. */
export function ReadinessPreparation({ readiness, circleId, hasButton }: { readiness: Schema<'HomeReadiness'>; circleId: string; hasButton: boolean }) {
  const { t, count, names, person } = useHomeTexts()
  const { student_count: students, without_assignment: left } = readiness
  const ready = students - left.length
  const label = t('حدّد الواجب', 'Set assignments')
  const title = left.length === 0
    ? t('كل الطلاب لهم واجب', 'Every student has an assignment')
    : t(`${ready} من ${count('student', students, true)} لهم واجب`, `${ready} of ${count('student', students)} ${students === 1 ? 'has' : 'have'} an assignment`)
  const destinations = left.map(({ student_id, display_name }) => ({ id: student_id, label: person(display_name), to: studentPath(circleId, student_id) }))
  return (
    <Preparation title={title} action={hasButton && <OpenOne destinations={destinations} label={label} className={roomButton(true)}>{label}</OpenOne>}>
      {students <= marksAtMost && (
        <div aria-hidden className="my-1 flex flex-wrap gap-1">
          {Array.from({ length: students }, (_, index) => <i key={index} className={cx('size-4.5 rounded-full', index < ready ? 'bg-accent' : 'border-2 border-dashed border-accent-soft')} />)}
        </div>
      )}
      {left.length > 0 && <p className="break-words">{t('الباقي: ', 'Left: ')}{names(left.map((student) => student.display_name))}</p>}
    </Preparation>
  )
}

const total = (rows: Schema<'HomeCircleCount'>[]) => rows.reduce((sum, row) => sum + row.count, 0)

export const isNothingWaiting = ({ join_requests, excuses, assessments }: Schema<'HomeWaiting'>) => join_requests.length + excuses.length + assessments.length === 0

/** Everything that needs an answer in all circles, by kind. */
export function WaitingCard({ waiting, canAssess }: { waiting: Schema<'HomeWaiting'>; canAssess: boolean }) {
  const { t, count, language, facts, name, person, surahOf } = useHomeTexts()
  const title = t('بانتظارك في كل حلقاتك', 'Waiting for you in all circles')
  if (isNothingWaiting(waiting)) {
    return (
      <HomeCard icon={Check} title={title} says={t('لا شيء بانتظارك', 'Nothing is waiting for you')} tone="lead">
        <p className="text-sm">
          {canAssess
            ? t('رددت على كل الطلبات والأعذار، وقيّمت كل السور.', 'Requests and excuses are answered, and Surahs are assessed.')
            : t('رددت على كل الطلبات والأعذار.', 'Requests and excuses are answered.')}
        </p>
      </HomeCard>
    )
  }
  const { join_requests: requests, excuses, assessments } = waiting
  const ofCircle = (row: Schema<'HomeCircleCount'>, to: string): Destination => ({ id: row.circle_id, label: `${name(row.circle_name)} (${row.count})`, to })
  const [requestCount, excuseCount] = [total(requests), total(excuses)]
  const kinds = [
    { count: requestCount, text: nounAfter('joinRequest', requestCount, language), destinations: requests.map((row) => ofCircle(row, `/circles/${row.circle_id}/requests`)) },
    { count: excuseCount, text: nounAfter('excuse', excuseCount, language), destinations: excuses.map((row) => ofCircle(row, row.request_id ? `/excuses/${row.request_id}` : `/circles/${row.circle_id}/excuses`)) },
    {
      count: assessments.length,
      text: t(`${nounAfter('surah', assessments.length, language)} بانتظار تقييمك`, `${nounAfter('surah', assessments.length, language)} to assess`),
      destinations: assessments.map(({ circle_id, student, surah_id }) => ({
        id: `${circle_id}:${student.student_id}:${surah_id}`,
        label: facts(person(student.display_name), surahOf(surah_id)),
        to: `${studentPath(circle_id, student.student_id)}/surahs/${surah_id}`,
      })),
    },
  ].filter((kind) => kind.count > 0)
  const things = requestCount + excuseCount + assessments.length
  return (
    <HomeCard icon={Flag} title={title} says={t(`${count('thing', things)} ${things === 1 ? 'يحتاج' : things === 2 ? 'يحتاجان' : 'تحتاج'} إلى ردك`, `${count('thing', things)} need${things === 1 ? 's' : ''} your answer`)}>
      <div className="mt-2 grid grid-cols-[repeat(auto-fit,minmax(min(100%,8.5rem),1fr))] gap-2">
        {kinds.map(({ count: waitingCount, text, destinations }) => (
          <OpenOne
            key={text}
            destinations={destinations}
            label={text}
            className="flex min-h-14 w-full items-center gap-2.5 rounded-xl bg-soft px-[min(0.75rem,3vw)] py-2 text-start text-sm leading-snug hover:ring-2 hover:ring-primary hover:ring-inset sm:min-h-16"
          >
            <b className="min-w-4.5 shrink-0 text-[1.75rem] leading-none text-on-soft">{waitingCount}</b>{' '}<span className="min-w-0">{text}</span>
          </OpenOne>
        ))}
      </div>
    </HomeCard>
  )
}

/** Students who have not recited for long, longest first. It opens them, and gives no grade and no rank. */
export function NeedsYouCard({ students, isTile }: { students: Schema<'HomeNeedsYou'>[]; isTile?: boolean }) {
  const { t, count, names, facts, name, person } = useHomeTexts()
  const [first, ...others] = students
  if (!first) return null
  const [who, days] = [person(first.student.display_name), count('day', first.days_since)]
  const says = first.has_recited
    ? t(`آخر تلاوة: ${who}، قبل ${days}`, `${who}: last recitation ${days} ago`)
    : t(`${who}: لا تلاوة منذ الانضمام قبل ${days}`, `${who}: no recitation since joining ${days} ago`)
  const destinations = students.map(({ circle_id, circle_name, student }) => ({
    id: `${circle_id}:${student.student_id}`,
    label: facts(person(student.display_name), name(circle_name)),
    to: studentPath(circle_id, student.student_id),
  }))
  return (
    <HomeCard icon={Heart} title={t('من يحتاج إليك', 'Who needs you')} says={says} to={isTile ? destinations : undefined} tone="care" isTile={isTile}>
      {isTile
        ? others.length > 0 && <p className="mt-auto text-sm text-muted">{t('أيضًا: ', 'Also ')}{names(others.map(({ student }) => student.display_name))}</p>
        : (
          <ul className="mt-auto pt-1">
            {students.map((row, index) => (
              <li key={destinations[index]!.id}>
                <Link to={destinations[index]!.to} className="grid min-h-12 grid-cols-[minmax(0,3fr)_minmax(1rem,2fr)_auto] items-center gap-2.5 rounded-lg text-[0.9375rem] hover:bg-soft">
                  <span className="min-w-0 py-1 leading-snug break-words">{person(row.student.display_name)}</span>
                  <span aria-hidden className="h-3 overflow-hidden rounded-md border border-outline"><i className="block h-full bg-care" style={{ width: `${(row.days_since / first.days_since) * 100}%` }} /></span>
                  <span className="text-sm text-muted">{count('day', row.days_since)}</span>
                </Link>
              </li>
            ))}
          </ul>
        )}
    </HomeCard>
  )
}

/** How many attended and recited in the last ended sessions of one circle. */
export function LastSessionsCard({ last, isTile }: { last: Schema<'HomeLastSessions'>; isTile?: boolean }) {
  const { t, count, name } = useHomeTexts()
  const { sessions } = last
  const latest = sessions.at(-1)!
  const isHighest = sessions.length > 1 && sessions.slice(0, -1).every(({ recited }) => recited < latest.recited)
  const circle = name(last.circle_name)
  const recitedInWords = sessions.map(({ attended, recited }) => t(`${recited} من ${attended}`, `${recited} of ${attended}`)).join(t('، ', ', '))
  return (
    <HomeCard
      icon={ChartNoAxesColumn}
      title={isTile || sessions.length === 1 ? circle : t(`${circle}، آخر ${count('session', sessions.length, true)}`, `${circle}, last ${sessions.length}`)}
      says={t(`تلا ${latest.recited} من ${latest.students}`, `${latest.recited} of ${latest.students} recited`) + (isHighest ? t('، أعلى عدد', ', a new high') : '')}
      to={summaryPath(last.circle_id, latest.session_id, true)}
      isTile={isTile}
    >
      <div role="img" aria-label={`${t('من تلا ممن حضر، من الأقدم:', 'Recited of those who attended, oldest first:')} ${recitedInWords}`} className={cx('mt-auto flex items-end text-center text-xs leading-snug text-muted', isTile ? 'h-16 gap-1 pt-2' : 'h-28 gap-2 pt-2')}>
        {sessions.map(({ session_id, students, attended, recited }) => (
          <div key={session_id} className="flex h-full flex-1 flex-col justify-end">
            {recited}
            <i className="flex min-h-[3px] items-end overflow-hidden rounded-t-[5px] border border-outline" style={{ height: `${shareOf(attended, students) * 75}%` }}>
              <i className="w-full bg-primary" style={{ height: `${shareOf(recited, attended) * 100}%` }} />
            </i>
          </div>
        ))}
      </div>
      <p className="mt-1 flex flex-wrap gap-x-3 text-xs text-muted">
        <Legend isFilled>{t('تلا', 'Recited')}</Legend><Legend>{t('حضر فقط', 'Attended only')}</Legend>
      </p>
    </HomeCard>
  )
}

const shareOf = (part: number, whole: number) => (whole === 0 ? 0 : Math.min(part / whole, 1))

const Legend = ({ isFilled, children }: { isFilled?: boolean; children: string }) => (
  <span className="flex items-center gap-1.5 whitespace-nowrap"><i aria-hidden className={cx('size-2.5 rounded-[3px] border', isFilled ? 'border-primary bg-primary' : 'border-outline')} />{children}</span>
)

/** Students who finished a Surah in the last seven days, with no weak grade left in it. */
export function GoodNewsCard({ news, tone, isTile }: { news: Schema<'HomeGoodNews'>; tone: Tone; isTile?: boolean }) {
  const { t, count, names, facts, person, surahOf } = useHomeTexts()
  const { student_count: students } = news
  const first = news.students[0]!
  const isOneCircle = news.students.every(({ circle_id }) => circle_id === first.circle_id)
  // The answer names no circle, so each student leads to theirs.
  const destinations = news.students.map(({ circle_id, student, surah_id }) => ({
    id: `${circle_id}:${student.student_id}`,
    label: facts(person(student.display_name), surahOf(surah_id)),
    to: staffPath(circle_id, false),
  }))
  const [who, surah] = [person(first.student.display_name), surahOf(first.surah_id)]
  return (
    <HomeCard
      icon={Flag}
      title={t('خبر جيد', 'Good news')}
      says={students === 1
        ? t(`إتمام سورة ${surah} هذا الأسبوع: ${who}`, `${who} completed ${surah} this week`)
        : t(`${count('student', students)} ${students === 2 ? 'أتمّا' : 'أتموا'} سورة هذا الأسبوع`, `${count('student', students)} completed a Surah this week`)}
      to={isOneCircle ? staffPath(first.circle_id, false) : destinations}
      tone={tone}
      isTile={isTile}
    >
      {students > 1 && <p className={cx('text-sm break-words', tone === 'lead' ? 'text-ink' : 'text-muted')}>{names(news.students.map(({ student }) => student.display_name), students)}</p>}
    </HomeCard>
  )
}

/** One Surah that is hard for several students of a circle. */
export function SurahToWatchCard({ surah }: { surah: Schema<'HomeSurahToWatch'> }) {
  const { t, count, surahOf } = useHomeTexts()
  const [surahName, grades] = [surahOf(surah.surah_id), count('weakGrade', surah.weak_grade_count)]
  return (
    <HomeCard
      icon={BookOpen}
      title={t('سورة تحتاج إلى عناية', 'A Surah needing attention')}
      says={t(`${surahName} صعبة على ${count('student', surah.student_count, true)}`, `${surahName} is hard for ${count('student', surah.student_count)}`)}
      to={staffPath(surah.circle_id, false)}
    >
      <p className="text-sm text-muted">{t(`${grades} في 30 يومًا. اقترحها لجولة مراجعة.`, `${grades} in 30 days. Consider a revision round.`)}</p>
    </HomeCard>
  )
}
