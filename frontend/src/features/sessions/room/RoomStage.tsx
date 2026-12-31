import { Check, UserRound } from 'lucide-react'
import type { CSSProperties } from 'react'
import { rangeText } from '@/features/progress/quran'
import { useLocale } from '@/i18n/locale'
import { personName } from '@/lib/personName'
import { cx } from '@/ui'
import type { Participant, QueueState } from '../events'
import { roundNumberText, roundTypeText, stageWords } from '../labels'
import { roomSeats, type Seat } from '../turns'

interface RoomStageProps {
  queue: QueueState | null
  participants: Participant[]
  /** False while loading, or after a failure, with no round to show: nothing is said about one. */
  isKnown: boolean
  /** Staff work more than they watch, so on a phone their circle is smaller. */
  isSmall: boolean
  /** Only the words on a phone, to leave the room to grading. */
  isLine: boolean
}

/** The circle, whose turn it is, and the round. */
export function RoomStage({ queue, participants, isKnown, isSmall, isLine }: RoomStageProps) {
  const { pick, language } = useLocale()
  const words = isKnown ? stageWords(queue) : null
  const { shown, hidden } = roomSeats(queue, participants)
  const spoken = words && (
    // A student's own card announces their turn; staff follow everyone's.
    <p className="sr-only" aria-live={isSmall ? 'polite' : undefined}>{pick(words.caption)}: {pick(words.headline)}</p>
  )
  return (
    <div className="on-stage rounded-b-[28px] bg-(--stage) px-4 pt-1 pb-5 text-center text-(--stage-ink) lg:flex lg:flex-1 lg:flex-col lg:justify-center lg:rounded-none">
      {spoken}
      {isLine && words && (
        <div aria-hidden className="lg:hidden">
          <span className="block text-sm text-(--stage-muted)">{pick(words.caption)}</span>
          <strong className="text-xl leading-snug">{pick(words.headline)}</strong>
        </div>
      )}
      <div aria-hidden className={cx(isLine && 'max-lg:hidden')}>
        <div className="room-ring" data-small={isSmall || undefined}>
          {shown.map((seat, index) => <SeatMark key={index} seat={seat} index={index} count={shown.length} />)}
          {words && (
            <div className="room-centre">
              <span className="text-xs text-(--stage-muted) lg:text-base">{pick(words.caption)}</span>
              <strong className="line-clamp-3 text-lg leading-snug break-words lg:text-3xl">{pick(words.headline)}</strong>
            </div>
          )}
        </div>
        {hidden > 0 && <p className="mt-1 text-sm text-(--stage-muted)">{pick([`+${hidden} آخرون`, `+${hidden} more`])}</p>}
      </div>
      {queue && (
        <p className="mt-2 text-sm lg:mt-6 lg:text-lg">
          <span className="block text-(--stage-muted)">{pick(roundNumberText(queue.round_number))} · {pick(roundTypeText[queue.round_type])}</span>
          {rangeText(queue, language)}
        </p>
      )}
    </div>
  )
}

function SeatMark({ seat, index, count }: { seat: Seat; index: number; count: number }) {
  const { pick, isRtl } = useLocale()
  // Reading order around the ring from the top: clockwise in English, the other way in Arabic.
  const angle = -Math.PI / 2 + ((isRtl ? -1 : 1) * 2 * Math.PI * index) / count
  const place = {
    '--x': Math.cos(angle).toFixed(4),
    '--y': Math.sin(angle).toFixed(4),
    // Many seats shrink to stay apart.
    '--room-for-seat': count < 3 ? 'var(--seat)' : `calc((var(--ring) - var(--seat)) * ${Math.sin(Math.PI / count).toFixed(4)} - 6px)`,
  } as CSSProperties
  return (
    <span className="room-seat" data-look={seat.look} style={place}>
      <span>{seat.name === null ? <UserRound className="size-[1.2em]" /> : ([...pick(personName(seat.name)).trim()][0] ?? '?')}</span>
      {seat.look === 'done' && <Check strokeWidth={3} className="absolute -end-1 -bottom-1 size-4 rounded-full bg-(--stage-now) p-0.5 text-(--stage-now-ink) opacity-100!" />}
    </span>
  )
}
