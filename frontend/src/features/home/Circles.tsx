import { CardGrid, Tiles, type Cell } from './CardGrid'
import { GoodNewsCard, isNothingWaiting, LastSessionsCard, NeedsYouCard, ReadinessPreparation, SurahToWatchCard, WaitingCard } from './cards/staff'
import { SessionBlock } from './cards/SessionBlock'
import type { SideProps } from './Learning'

/** The Home of staff: the next session, what waits for an answer, and who needs attention in all their circles. */
export function Circles({ side: circles, readNow, isNarrow, news }: Omit<SideProps<'circles'>, 'now'>) {
  const { session, readiness, waiting, needs_you: quiet, last_sessions: last, good_news: good, surah_to_watch: surah } = circles
  const waitingCell = { id: 'waiting', content: <WaitingCard waiting={waiting} canAssess={circles.can_assess} /> }
  // When nobody is listed, the good news takes the place.
  const isGoodNewsInPlace = quiet.length === 0
  const hasTiles = isNarrow && last !== undefined && (!isGoodNewsInPlace || good !== undefined)
  const needsCell = quiet.length > 0 && { id: 'needs', content: <NeedsYouCard students={quiet} isTile={hasTiles} /> }
  const goodCell = good && {
    id: 'good',
    content: <GoodNewsCard news={good} tone={isGoodNewsInPlace && (isNarrow || isNothingWaiting(waiting)) ? 'plain' : 'lead'} isTile={hasTiles && isGoodNewsInPlace} />,
  }
  const lastCell = last && { id: 'last', content: <LastSessionsCard last={last} isTile={hasTiles} /> }
  const second = needsCell || goodCell
  const others = present([needsCell && goodCell, surah && { id: 'surah', content: <SurahToWatchCard surah={surah} /> }, news ? { id: 'news', content: news } : null])
  const tiles = present([lastCell, second])
  return (
    <>
      <SessionBlock
        session={session}
        sessionDays={circles.session_days}
        readNow={readNow}
        isStaff
        isNarrow={isNarrow}
        preparation={({ isLive, hasGold }) => session && readiness && readiness.student_count > 0 && <ReadinessPreparation readiness={readiness} circleId={session.circle_id} isLive={isLive} hasGold={hasGold} />}
      />
      {isNarrow
        ? <>{waitingCell.content}{tiles.length > 0 && <Tiles cells={tiles} />}{others.map(({ id, content }) => <div key={id}>{content}</div>)}</>
        : <CardGrid cells={present([waitingCell, second, lastCell, ...others])} />}
    </>
  )
}

const present = (cells: (Cell | false | null | undefined)[]) => cells.filter((cell): cell is Cell => Boolean(cell))
