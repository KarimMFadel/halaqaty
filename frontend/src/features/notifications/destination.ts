import type { QueryKey } from '@tanstack/react-query'
import type { Schema } from '@/api/client'

export type Notification = Schema<'NotificationItem'>

/** Where a notice leads, and the loaded data that it says has changed. */
export interface Destination { path: string; changed: QueryKey[] }

/** The page a notice is about, or null when it only informs. That page checks access again. */
export function destinationOf({ type, source_ref: source }: Pick<Notification, 'type' | 'source_ref'>): Destination | null {
  // These two open a list, whatever record they name.
  if (type === 'circle_invitation') return { path: '/my-invitations', changed: [['circles']] }
  if (type === 'circle_join_resolved') return { path: '/circles', changed: [['circles']] }
  switch (`${type}:${source.type}`) {
    case 'grade_posted:recitation_log':
      return { path: `/progress/recitations/${source.id}`, changed: [['progress']] }
    case 'excuse_requested:excuse_request':
    case 'excuse_decided:excuse_request':
      return { path: `/excuses/${source.id}`, changed: [['excuses'], ['calendar']] }
    case 'ownership_transfer_requested:ownership_transfer':
      return { path: `/ownership-requests/${source.id}`, changed: [['circles']] }
    // The owner's own circles show what the answer was.
    case 'ownership_transfer_decided:ownership_transfer':
      return { path: '/account-closure', changed: [['account', 'closure'], ['circles']] }
    case 'circle_join_requested:circle':
      return { path: `/circles/${source.id}/requests`, changed: [['circle', source.id]] }
    case 'circle_archived:circle':
    case 'circle_takeover_available:circle':
    case 'circle_reopened:circle':
      return { path: `/circles/${source.id}`, changed: [['circle', source.id], ['circles']] }
    case 'report_received:report':
      return { path: `/staff/reports/${source.id}`, changed: [['staff-reports']] }
    case 'account_warning:account_action':
      return { path: '/warnings', changed: [['account', 'warnings']] }
    default:
      return null
  }
}
