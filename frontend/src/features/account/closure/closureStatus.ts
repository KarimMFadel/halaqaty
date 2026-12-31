import { queryOptions } from '@tanstack/react-query'
import { useOutletContext } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'
import type { ClosureProblem } from './closeAccount'

export type OwnedCircle = Schema<'OwnedCircle'>

/** What stands between the person and closing their account. The closing request checks it all again. */
export const closureStatusQuery = queryOptions({
  queryKey: ['account', 'closure'],
  queryFn: () => unwrap(api.GET('/auth/me/closure')),
  staleTime: 0,
})

/** What the owner chose for one circle, not sent yet, and the last failed request. */
export interface CircleChoice {
  outcome?: 'hand-over' | 'archive'
  newOwnerId?: string
  problem?: ClosureProblem
}
export type CircleChoices = Record<string, CircleChoice>

/** Choices by circle ID. They last while the closure pages are open and archive nothing: the closing request does that. */
export interface ClosureContext {
  choices: CircleChoices
  choose: (circleId: string, choice: CircleChoice) => void
}
export const useClosureContext = () => useOutletContext<ClosureContext>()

export const isWaitingForAnswer = (circle: OwnedCircle) => circle.transfer?.state === 'pending'

/** The circles that closing will archive: marked, and not waiting for an answer. */
export const circlesToArchive = (circles: OwnedCircle[], choices: CircleChoices) =>
  circles.filter((circle) => !isWaitingForAnswer(circle) && choices[circle.circle_id]?.outcome === 'archive')
