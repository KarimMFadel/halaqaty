import { useMutation, useQueryClient } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'
import { preferencesQuery } from './queries'

type Preferences = Schema<'NotificationPreferences'>
type Change = Schema<'UpdateNotificationPreferencesRequest'>

/** The settings as they will be after `change`. */
export const withChange = (current: Preferences, { types = [], quiet_hours: quietHours }: Change): Preferences => ({
  types: current.types.map((setting) => ({ ...setting, ...types.find(({ type }) => type === setting.type) })),
  quiet_hours: { ...current.quiet_hours, ...quietHours },
})

/** Saves each change at once. Changes made quickly are sent in order, and a refused one goes back. */
export function useSavePreferences() {
  const client = useQueryClient()
  const { queryKey } = preferencesQuery
  const isLast = () => client.isMutating({ mutationKey: queryKey }) === 1
  return useMutation({
    mutationKey: queryKey,
    scope: { id: 'notification-preferences' },
    mutationFn: (change: Change) => unwrap(api.PUT('/notifications/preferences', { body: change })),
    onMutate: async (change) => {
      await client.cancelQueries({ queryKey })
      client.setQueryData(queryKey, (current) => current && withChange(current, change))
    },
    // An earlier answer must not undo a later change that is still on its way.
    onSuccess: (saved) => { if (isLast()) client.setQueryData(queryKey, saved) },
    onError: () => { if (isLast()) void client.invalidateQueries({ queryKey }) },
  })
}
