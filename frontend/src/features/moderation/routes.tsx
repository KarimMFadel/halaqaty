import type { RouteObject } from 'react-router'

export const moderationRoutes: RouteObject[] = [
  { path: 'warnings', lazy: async () => ({ Component: (await import('./WarningsPage')).WarningsPage }) },
  { path: 'blocked', lazy: async () => ({ Component: (await import('./BlockedPage')).BlockedPage }) },
  { path: 'staff/reports', lazy: async () => ({ Component: (await import('./ReportsPage')).ReportsPage }) },
  { path: 'staff/reports/:reportId', lazy: async () => ({ Component: (await import('./ReportPage')).ReportPage }) },
]
