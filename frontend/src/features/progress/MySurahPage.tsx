import { useQuery } from '@tanstack/react-query'
import { useParams, useSearchParams } from 'react-router'
import { PageHeader } from '@/ui'
import { useProgressLabels } from './labels'
import { Unavailable } from './parts'
import { myProgressPath, myRecitationPath, mySurahPath } from './paths'
import { circleHistoryQuery } from './queries'
import { ayahCountOf } from './quran'
import { SurahDetail } from './SurahDetail'

/** One Surah of the signed-in student, in the chosen circle or in all of them. */
export function MySurahPage() {
  const { t, name } = useProgressLabels()
  const surahId = Number(useParams().surahId)
  const circleId = useSearchParams()[0].get('circle_id') ?? undefined
  const circle = useQuery(circleHistoryQuery).data?.find((entry) => entry.circle_id === circleId)
  const scopeName = circleId ? circle && name(circle.circle_name) : t('كل الحلقات', 'All circles')
  const back = myProgressPath(circleId)
  return (
    <>
      <PageHeader title={t('تفاصيل السورة', 'Surah detail')} back={`${back}${circleId ? '&' : '?'}tab=map`} />
      {ayahCountOf(surahId) === 0 ? <Unavailable /> : (
        <SurahDetail
          scope={{ kind: 'mine', circleId }}
          surahId={surahId}
          scopeName={scopeName}
          links={{ surah: (id) => mySurahPath(id, circleId), recitation: ({ id }) => myRecitationPath(id, circleId) }}
        />
      )}
    </>
  )
}
