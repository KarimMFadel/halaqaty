import { queryOptions, useQuery } from '@tanstack/react-query'
import { useParams } from 'react-router'
import { api, unwrap, type Schema } from '@/api/client'

export type Circle = Schema<'Circle'>

export const circleQuery = (circleId: string) =>
  queryOptions({
    queryKey: ['circle', circleId, 'detail'],
    queryFn: () => unwrap(api.GET('/circles/{circleId}', { params: { path: { circleId } } })),
  })

export const myCirclesQuery = queryOptions({
  queryKey: ['circles', 'mine'],
  queryFn: async () => (await unwrap(api.GET('/circles'))).data ?? [],
})

/** The circle of the current page. `CircleLayout` shows its pages only once it is loaded. */
export function useCircle(): Circle & { id: string } {
  const { circleId = '' } = useParams()
  const { data } = useQuery(circleQuery(circleId))
  if (!data) throw new Error('useCircle needs a page inside CircleLayout')
  return { ...data, id: circleId }
}
