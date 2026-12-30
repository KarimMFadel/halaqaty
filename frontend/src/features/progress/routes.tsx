import type { RouteObject } from 'react-router'

const circleProgressPage = async () => ({ Component: (await import('./CircleProgressPage')).CircleProgressPage })
const studentProgressPage = async () => ({ Component: (await import('./StudentProgressPage')).StudentProgressPage })
const studentSurahPage = async () => ({ Component: (await import('./StudentProgressPage')).StudentSurahPage })

/** What staff see about a circle and its students. Former staff read the same pages. */
const staffPages = (base: string): RouteObject[] => [
  { path: base, lazy: circleProgressPage },
  { path: `${base}/students/:studentId`, lazy: studentProgressPage },
  { path: `${base}/students/:studentId/surahs/:surahId`, lazy: studentSurahPage },
]

export const progressRoutes: RouteObject[] = [
  { path: 'progress', lazy: async () => ({ Component: (await import('./MyProgressPage')).MyProgressPage }) },
  { path: 'progress/surahs/:surahId', lazy: async () => ({ Component: (await import('./MySurahPage')).MySurahPage }) },
  { path: 'progress/recitations/:recitationId', lazy: async () => ({ Component: (await import('./RecitationPage')).RecitationPage }) },
  { path: 'progress/former-circles', lazy: async () => ({ Component: (await import('./FormerCirclesPage')).FormerCirclesPage }) },
  ...staffPages('progress/former-circles/:circleId'),
]

export const circleProgressRoutes: RouteObject[] = [
  ...staffPages('progress'),
  { path: 'progress/sessions/:sessionId', lazy: async () => ({ Component: (await import('./SessionSummaryPage')).SessionSummaryPage }) },
]
