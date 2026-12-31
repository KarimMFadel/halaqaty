import { useQuery } from '@tanstack/react-query'
import { Lock } from 'lucide-react'
import { useLocation } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { Badge, Card, EmptyState, LinkButton, Loading, PageHeader } from '@/ui'
import { CircleFacts, type CircleSummary } from './CircleCard'
import { JoinPublicCircle } from './JoinPublicCircle'
import { myJoinRequestsQuery } from './queries'
import { WaitingJoinRequest } from './WaitingJoinRequest'

/**
 * A circle the person is not in. The API gives outsiders no single circle, so a
 * public one is known only when the search handed its summary over.
 */
export function NotMemberView({ circleId }: { circleId: string }) {
  const { t } = useLocale()
  const found = (useLocation().state as { circle?: CircleSummary } | null)?.circle
  const requests = useQuery(myJoinRequestsQuery)
  const waiting = requests.data?.find((request) => request.circle_id === circleId)

  if (found?.id === circleId) {
    return (
      <div className="mx-auto max-w-2xl">
        <PageHeader back="/circles?tab=discover" title={<span className="break-words">{found.name}</span>} />
        <Card className="flex flex-col gap-4 sm:p-6">
          <div><Badge tone="green">{t('حلقة عامة', 'Public circle')}</Badge></div>
          {found.description && <p className="whitespace-pre-line">{found.description}</p>}
          <CircleFacts circle={found} />
          {waiting ? <WaitingJoinRequest request={waiting} /> : <JoinPublicCircle circle={found} />}
        </Card>
      </div>
    )
  }
  if (requests.isPending) return <Loading />
  if (waiting) return <div className="mx-auto max-w-2xl"><PageHeader back="/circles" title={waiting.circle_name} /><WaitingJoinRequest request={waiting} /></div>
  return (
    <EmptyState
      icon={Lock}
      title={t('هذه الحلقة لم تعد متاحة', 'This circle is no longer available')}
      hint={t('إعادة المحاولة غير متاحة. عُد إلى الحلقات.', 'Retry is unavailable. Return to circles.')}
      action={<LinkButton to="/circles">{t('العودة إلى الحلقات', 'Back to circles')}</LinkButton>}
    />
  )
}
