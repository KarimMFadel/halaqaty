import { useMutation, useQueryClient, type QueryClient } from '@tanstack/react-query'
import { api, unwrap } from '@/api/client'
import { ApiError } from '@/api/errors'
import type { ExcuseRequest, ExcuseTarget } from './excuses'
import { excuseQuery } from './queries'

/** A write the server refused because of the state of the request. */
export class ExcuseRefused extends Error {
  /** `conflict`: someone changed the request first. `closed`: nothing changed, such as in an archived circle. */
  readonly reason: 'conflict' | 'closed'
  constructor(reason: 'conflict' | 'closed') {
    super(reason)
    this.reason = reason
  }
}

const isConflict = (error: unknown) => error instanceof ApiError && error.status === 409

/**
 * After a conflict, reads the request again. A request that already says what
 * was sent means that an earlier attempt without an answer had been saved.
 */
export async function settleConflict<Result>(send: () => Promise<Result>, sent: { version?: number; reload: () => Promise<ExcuseRequest | null>; isDone?: (latest: ExcuseRequest) => boolean }): Promise<Result | ExcuseRequest> {
  try {
    return await send()
  } catch (error) {
    if (!isConflict(error)) throw error
    const latest = await sent.reload().catch(() => undefined)
    if (latest && sent.isDone?.(latest)) return latest
    throw new ExcuseRefused(latest !== undefined && latest?.version === sent.version ? 'closed' : 'conflict')
  }
}

function saved(client: QueryClient, request: ExcuseRequest) {
  client.setQueryData(excuseQuery(request.id).queryKey, request)
  void client.invalidateQueries({ queryKey: ['excuses'] })
  void client.invalidateQueries({ queryKey: ['calendar'] })
  void client.invalidateQueries({ queryKey: ['progress', 'mine', 'excuses'] })
}

const holds = (reason: string) => (request: ExcuseRequest) => request.status === 'pending' && request.reason === reason

/** Sends a first excuse. `find` looks for one already sent from another device. */
export function useSubmitExcuse(circleId: string, target: ExcuseTarget, find: () => Promise<ExcuseRequest | null>, onSaved: (request: ExcuseRequest) => void) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (reason: string) => {
      const body = { target, reason }
      return settleConflict(
        () => unwrap(api.POST('/circles/{circleId}/excuse-requests', { params: { path: { circleId } }, body })),
        { reload: find, isDone: holds(reason) },
      )
    },
    onSuccess: (request) => {
      saved(client, request)
      onSaved(request)
    },
  })
}

/** Reads a request again after a refused write, and puts the answer on the page. */
const reload = (client: QueryClient, id: string) => client.fetchQuery({ ...excuseQuery(id), networkMode: 'always' })

export function useEditExcuse(request: ExcuseRequest, onSaved: () => void) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (reason: string) => {
      const body = { reason, expected_version: request.version }
      return settleConflict(
        () => unwrap(api.PATCH('/excuse-requests/{requestId}', { params: { path: { requestId: request.id } }, body })),
        { version: request.version, reload: () => reload(client, request.id), isDone: holds(reason) },
      )
    },
    onSuccess: (latest) => {
      saved(client, latest)
      onSaved()
    },
  })
}

export function useDecideExcuse(request: ExcuseRequest, onSaved: () => void) {
  const client = useQueryClient()
  return useMutation({
    mutationFn: (decision: 'approved' | 'rejected') => {
      const body = { decision, expected_version: request.version }
      return settleConflict(
        () => unwrap(api.POST('/excuse-requests/{requestId}/decisions', { params: { path: { requestId: request.id } }, body })),
        { version: request.version, reload: () => reload(client, request.id) },
      )
    },
    onSuccess: (latest) => {
      saved(client, latest)
      void client.invalidateQueries({ queryKey: ['session'] }) // A decision can correct attendance.
      onSaved()
    },
    // Lost access hides the reason too.
    onError: (error) => { if (error instanceof ApiError && error.status === 404) void client.invalidateQueries({ queryKey: excuseQuery(request.id).queryKey }) },
  })
}
