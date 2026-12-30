import { useRealtimeEvents, useRealtimeReconnected } from '@/realtime/realtime'

/** Reloads when a notice arrives: join requests, invitations and started sessions each send one. */
export function useReloadOnNotice(reload: () => void) {
  useRealtimeEvents((event) => {
    if (event.type === 'notification.updated') reload()
  })
  useRealtimeReconnected(reload)
}
