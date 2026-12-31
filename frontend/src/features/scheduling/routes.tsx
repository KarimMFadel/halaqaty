import type { RouteObject } from 'react-router'

export const schedulingRoutes: RouteObject[] = [
  { path: 'calendar', lazy: async () => ({ Component: (await import('./CalendarPage')).CalendarPage }) },
]
export const circleScheduleRoutes: RouteObject[] = [
  { path: 'schedule', lazy: async () => ({ Component: (await import('./SchedulePage')).SchedulePage }) },
]
