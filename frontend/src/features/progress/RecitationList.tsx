import { useInfiniteQuery } from '@tanstack/react-query'
import { BookOpen, ChevronLeft } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { Dialog, EmptyState, LinkButton } from '@/ui'
import { useProgressLabels, type Recitation } from './labels'
import { NextPage, Section, RowList } from './parts'
import type { ProgressLinks } from './ProgressTabs'
import { sessionsQuery, type Scope } from './queries'

/** Every completed recitation, newest session first. */
export function RecitationList({ scope, links }: { scope: Scope; links: ProgressLinks }) {
  const { t } = useProgressLabels()
  const query = useInfiniteQuery(sessionsQuery(scope, true))
  return (
    <Section query={query}>
      {({ pages }) => {
        const recitations = pages.flatMap((page) => page.data).flatMap((session) => session.recitations)
        if (recitations.length === 0 && !query.hasNextPage) {
          return <EmptyState icon={BookOpen} title={t('لا توجد تلاوات في هذا الاختيار', 'No recitations in this selection')} hint={t('ستظهر التلاوات المكتملة هنا.', 'Completed recitations will appear here.')} />
        }
        return <><RecitationRows recitations={recitations} links={links} /><NextPage query={query} /></>
      }}
    </Section>
  )
}

/** Recitations with their grades. A whole row opens its detail: a page for the student, a dialog for staff. */
export function RecitationRows({ recitations, links }: { recitations: Recitation[]; links: ProgressLinks }) {
  const { t } = useProgressLabels()
  const [opened, setOpened] = useState<Recitation | null>(null)
  if (recitations.length === 0) return null
  const row = 'flex w-full items-center gap-3 px-4 py-3 text-start hover:bg-soft/50'
  return (
    <>
      <RowList>
          {recitations.map((recitation) => (
            <li key={recitation.id}>
              {links.recitation
                ? <Link to={links.recitation(recitation)} className={row}><RecitationSummary recitation={recitation} /></Link>
                : <button type="button" onClick={() => setOpened(recitation)} className={row}><RecitationSummary recitation={recitation} /></button>}
            </li>
          ))}
        </RowList>
      {opened && (
        <Dialog
          title={t('تفاصيل التلاوة', 'Recitation detail')}
          onClose={() => setOpened(null)}
          actions={<ViewSurahLink recitation={opened} to={links.surah(opened.surah_id)} />}
        >
          <RecitationFacts recitation={opened} />
        </Dialog>
      )}
    </>
  )
}

function RecitationSummary({ recitation }: { recitation: Recitation }) {
  const labels = useProgressLabels()
  const { t } = labels
  return (
    <>
      <span className="hidden size-10 shrink-0 place-items-center rounded-xl bg-soft text-on-soft sm:grid"><BookOpen className="size-5" aria-hidden /></span>
      <span className="grid min-w-0 flex-1 gap-x-4 sm:grid-cols-[1fr_auto] sm:items-center">
        <span>
          <span className="block font-semibold">{labels.recitationTitle(recitation)}</span>
          <span className="block text-sm text-muted">{labels.facts(labels.recitationType(recitation.type), labels.name(recitation.circle_name), labels.date(recitation.completed_at))}</span>
        </span>
        <span className="text-sm">
          {recitation.updated_after_access
            ? <span className="text-muted">{t('التقييم والملاحظة مخفيان', 'Grade and note hidden')}</span>
            : <><span className="text-muted">{t('التقييم', 'Grade')}: </span><span className={recitation.grade ? 'font-semibold' : 'text-muted'}>{labels.grade(recitation.grade)}</span></>}
        </span>
      </span>
      <ChevronLeft className="flip size-5 shrink-0 text-muted" aria-hidden />
    </>
  )
}

/** Everything recorded about one recitation. A missing grade or note is stated, never left blank. */
export function RecitationFacts({ recitation }: { recitation: Recitation }) {
  const labels = useProgressLabels()
  const { t } = labels
  const note = recitation.notes?.trim()
  return (
    <div className="flex flex-col gap-4">
      <div>
        <p className="text-xl font-semibold">{labels.recitationTitle(recitation)}</p>
        <p className="text-muted">{labels.facts(labels.recitationType(recitation.type), labels.name(recitation.circle_name), labels.date(recitation.completed_at, true))}</p>
      </div>
      {recitation.updated_after_access ? (
        <p>{t('حُدّث التقييم أو الملاحظة بعد انتهاء صلاحية وصولك، لذا أُخفي كلاهما.', 'The grade or note was updated after your access ended. Both are hidden.')}</p>
      ) : (
        <dl className="flex flex-col gap-4">
          <div><dt className="text-sm text-muted">{t('التقييم', 'Grade')}</dt><dd className="text-lg font-semibold">{labels.grade(recitation.grade)}</dd></div>
          <div><dt className="text-sm text-muted">{t('ملاحظة المعلم', 'Teacher note')}</dt><dd dir={note ? 'auto' : undefined} className="break-words whitespace-pre-wrap">{note || t('لا توجد ملاحظة', 'No note')}</dd></div>
        </dl>
      )}
    </div>
  )
}

/** Names the first Surah of a recitation that ran into another one. */
export function ViewSurahLink({ recitation, to }: { recitation: Recitation; to: string }) {
  const { t } = useProgressLabels()
  return (
    <LinkButton variant="outlined" to={to}>
      {recitation.to_surah_id
        ? t(`عرض سورة ${recitation.surah_name_arabic}`, `View ${recitation.surah_name_transliterated}`)
        : t('عرض السورة', 'View Surah')}
    </LinkButton>
  )
}
