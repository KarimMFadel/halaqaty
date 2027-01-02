import type { ReactNode } from 'react'
import { cx } from '@/ui'
import { CardGrid, Tiles } from './CardGrid'
import { JourneyCard } from './cards/JourneyCard'
import { Encouragement, ImprovementCard, MilestoneCard, RevisionCard, WeakGradeCard } from './cards/progress'
import { AssignmentPreparation, SessionBlock } from './cards/SessionBlock'
import { learningCards, type LearningCard } from './learningCards'
import type { Home } from './queries'

export interface SideProps<Part extends 'learning' | 'circles'> {
  side: NonNullable<Home[Part]>
  /** The server's time when the page was drawn, and as it goes on. */
  now: number
  readNow: () => number
  isNarrow: boolean
  news: ReactNode
}

/** The Home of a student: what to prepare, the nearest milestone, grades, revision and the journey. */
export function Learning({ side: learning, now, readNow, isNarrow, news }: SideProps<'learning'>) {
  const { session, assignment, weak_grade, milestone, improvement, revision, journey } = learning
  const cardOf = (card: LearningCard, isTile: boolean): ReactNode => {
    if (card === 'weak') return weak_grade && <WeakGradeCard passage={weak_grade} session={session} now={now} />
    if (card === 'milestone') return milestone && <MilestoneCard milestone={milestone} isTile={isTile} />
    if (card === 'improvement') return improvement && <ImprovementCard passage={improvement} isTile={isTile} />
    return revision && <RevisionCard revision={revision} isTile={isTile} />
  }
  const cards = learningCards(learning)
  // One card beside none has room for its full form.
  const hasTiles = isNarrow && cards.length > 2
  const cells = cards.map((card, index) => ({ id: card, content: cardOf(card, hasTiles && index > 0) }))
  const [message, ...tiles] = cells
  // A fourth card shares the row of the journey, and then the news has its own.
  const beside = cells.slice(3)
  const journeyCard = <JourneyCard juz={journey.juz}><Encouragement learning={learning} /></JourneyCard>
  return (
    <>
      <SessionBlock
        session={session}
        sessionDays={learning.session_days}
        readNow={readNow}
        isStaff={false}
        isNarrow={isNarrow}
        preparation={(state) => <AssignmentPreparation assignment={assignment} {...state} />}
      />
      {isNarrow
        ? <>{message?.content}{tiles.length > 0 && <Tiles cells={tiles} />}{journeyCard}{news}</>
        : (
          <>
            {cells.length > 0 && <CardGrid cells={cells.slice(0, 3)} />}
            <div className="grid gap-4 xl:grid-cols-12">
              {beside.map(({ id, content }) => <div key={id} className="min-w-0 xl:col-span-4">{content}</div>)}
              <div className={cx('min-w-0', beside.length > 0 || news ? 'xl:col-span-8' : 'xl:col-span-12')}>{journeyCard}</div>
              {news && <div className={cx('min-w-0', beside.length > 0 ? 'xl:col-span-12' : 'xl:col-span-4')}>{news}</div>}
            </div>
          </>
        )}
    </>
  )
}
