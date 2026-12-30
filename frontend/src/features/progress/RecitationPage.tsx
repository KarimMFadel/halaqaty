import { useQuery } from '@tanstack/react-query'
import { useParams, useSearchParams } from 'react-router'
import { Card, PageHeader } from '@/ui'
import { useProgressLabels } from './labels'
import { MyNextAssignment } from './NextAssignmentCard'
import { Section } from './parts'
import { myProgressPath, mySurahPath } from './paths'
import { recitationQuery } from './queries'
import { RecitationFacts, ViewSurahLink } from './RecitationList'

/** One of the signed-in student's recitations, with its grade and note. */
export function RecitationPage() {
  const { t } = useProgressLabels()
  const { recitationId = '' } = useParams()
  const circleId = useSearchParams()[0].get('circle_id') ?? undefined
  return (
    <>
      <PageHeader title={t('تفاصيل التلاوة', 'Recitation detail')} back={myProgressPath(circleId)} />
      <Section query={useQuery(recitationQuery(recitationId))} unavailableTitle={t('التلاوة غير متاحة', 'Recitation not available')}>
        {(recitation) => (
          <div className="grid items-start gap-5 lg:grid-cols-[minmax(0,1fr)_22rem]">
            <Card className="flex flex-col items-start gap-5 p-6">
              <RecitationFacts recitation={recitation} />
              <ViewSurahLink recitation={recitation} to={mySurahPath(recitation.surah_id, circleId)} />
            </Card>
            <MyNextAssignment circleId={recitation.circle_id} />
          </div>
        )}
      </Section>
    </>
  )
}
