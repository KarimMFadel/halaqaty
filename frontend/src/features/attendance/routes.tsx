import type { RouteObject } from 'react-router'

export const attendanceRoutes: RouteObject[] = [
  { path: 'excuses/:requestId', lazy: async () => ({ Component: (await import('./ExcusePage')).ExcusePage }) },
]
export const circleAttendanceRoutes: RouteObject[] = [
  { path: 'sessions/:sessionId/attendance', lazy: async () => ({ Component: (await import('./AttendancePage')).AttendancePage }) },
  { path: 'excuses', lazy: async () => ({ Component: (await import('./CircleExcusesPage')).CircleExcusesPage }) },
]
