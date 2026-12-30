import type { RouteObject } from 'react-router'

export const notificationRoutes: RouteObject[] = [
  { path: 'notifications', lazy: async () => ({ Component: (await import('./NotificationsPage')).NotificationsPage }) },
  { path: 'notification-settings', lazy: async () => ({ Component: (await import('./NotificationSettingsPage')).NotificationSettingsPage }) },
]
