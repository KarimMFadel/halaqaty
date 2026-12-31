import { useQuery } from '@tanstack/react-query'
import { History } from 'lucide-react'
import { useSearchParams } from 'react-router'
import { LinkButton, PageHeader, SelectField } from '@/ui'
import { useProgressLabels } from './labels'
import { MyNextAssignment } from './NextAssignmentCard'
import { Panel, RetryNote } from './parts'
import { formerCirclesPath, myRecitationPath, mySurahPath } from './paths'
import { ProgressTabs } from './ProgressTabs'
import { circleHistoryQuery, formerCirclesQuery } from './queries'

/** The signed-in student's progress, with one circle filter over every part. */
export function MyProgressPage() {
  const { t } = useProgressLabels()
  const circleId = useSearchParams()[0].get('circle_id') ?? undefined
  const former = useQuery(formerCirclesQuery).data ?? []
  return (
    <>
      <PageHeader
        title={t('تقدمي', 'My progress')}
        actions={former.length > 0 && <LinkButton variant="outlined" icon={History} to={formerCirclesPath}>{t('الحلقات السابقة', 'Former circles')}</LinkButton>}
      />
      <ProgressTabs
        scope={{ kind: 'mine', circleId }}
        links={{ surah: (surahId) => mySurahPath(surahId, circleId), recitation: ({ id }) => myRecitationPath(id, circleId) }}
        filter={<CircleFilter circleId={circleId} />}
        aside={<><MyNextAssignment circleId={circleId} /><MyCircles /></>}
      />
    </>
  )
}

/** Chooses one circle from the student's history, or all of them. */
function CircleFilter({ circleId }: { circleId: string | undefined }) {
  const { t } = useProgressLabels()
  const [, setSearch] = useSearchParams()
  const { data: circles, error, refetch } = useQuery(circleHistoryQuery)
  return (
    <div className="w-full sm:max-w-sm">
      <SelectField
        label={t('الحلقة', 'Circle')}
        value={circleId ?? ''}
        onChange={(event) => setSearch((params) => { if (event.target.value) params.set('circle_id', event.target.value); else params.delete('circle_id'); return params }, { replace: true, preventScrollReset: true })}
      >
        <option value="">{t('كل الحلقات', 'All circles')}</option>
        {circles?.map((circle) => (
          <option key={circle.circle_id} value={circle.circle_id}>{circle.circle_name}{!circle.is_active_member && ` ${t('(غادرتها)', '(left)')}`}</option>
        ))}
      </SelectField>
      {error && <RetryNote message={t('تعذر تحميل الحلقات.', 'Could not load your circles.')} onRetry={() => void refetch()} />}
    </div>
  )
}

/** Every circle of the student's history, with what they attended and recited there. */
function MyCircles() {
  const { t, sessions, date, name } = useProgressLabels()
  const { data: circles } = useQuery(circleHistoryQuery)
  if (!circles?.length) return null
  return (
    <Panel title={t('حلقاتي', 'My circles')}>
      <ul className="divide-y divide-line">
        {circles.map((circle) => (
          <li key={circle.circle_id} className="py-3 first:pt-0 last:pb-0">
            <p className="font-semibold">{name(circle.circle_name)} {!circle.is_active_member && <span className="font-normal text-muted">{t('(غادرتها)', '(left)')}</span>}</p>
            <p className="text-sm text-muted">
              {circle.attended_sessions === 0
                ? t('لا توجد جلسات بعد', 'No sessions yet')
                : t(`سمّعت في ${circle.practiced_sessions} من ${sessions(circle.attended_sessions)} حضرتها`, `Recited in ${circle.practiced_sessions} of ${sessions(circle.attended_sessions)} attended`)}
            </p>
            {circle.last_session_at && <p className="text-sm text-muted">{t('آخر جلسة', 'Last session')}: {date(circle.last_session_at)}</p>}
          </li>
        ))}
      </ul>
    </Panel>
  )
}
