import { createBrowserRouter, Navigate, type RouteObject } from 'react-router'
import { accountRoutes, gateRoutes, heldRoutes, legalRoutes, visitorRoutes } from '@/features/account/routes'
import { attendanceRoutes, circleAttendanceRoutes } from '@/features/attendance/routes'
import { chatRoutes, circleChatRoutes } from '@/features/chat/routes'
import { circleHomeRoutes, circlesRoutes } from '@/features/circles/routes'
import { homeRoutes } from '@/features/home/routes'
import { moderationRoutes } from '@/features/moderation/routes'
import { notificationRoutes } from '@/features/notifications/routes'
import { circleProgressRoutes, progressRoutes } from '@/features/progress/routes'
import { circleScheduleRoutes, schedulingRoutes } from '@/features/scheduling/routes'
import { circleSessionRoutes, roomRoutes } from '@/features/sessions/routes'
import { AuthRoot, SignedInOnly, VisitorsOnly } from './guards'
import { CrashPage, NotFoundPage } from './FallbackPages'
import { Shell } from './Shell'

/** Every page. A feature adds pages in its own `routes.tsx`, not here. */
export const routes: RouteObject[] = [
  {
    element: <AuthRoot />,
    errorElement: <CrashPage />,
    children: [
      { index: true, element: <Navigate to="/home" replace /> },
      ...legalRoutes,
      ...heldRoutes,
      { element: <VisitorsOnly />, children: visitorRoutes },
      {
        element: <SignedInOnly />,
        children: [
          ...gateRoutes,
          ...roomRoutes,
          {
            element: <Shell />,
            children: [
              {
                errorElement: <CrashPage />,
                children: [
                  ...homeRoutes, ...circlesRoutes,
                  {
                    path: 'circles/:circleId',
                    lazy: async () => ({ Component: (await import('@/features/circles/CircleLayout')).CircleLayout }),
                    children: [...circleHomeRoutes, ...circleSessionRoutes, ...circleScheduleRoutes, ...circleChatRoutes, ...circleProgressRoutes, ...circleAttendanceRoutes],
                  },
                  ...accountRoutes, ...attendanceRoutes, ...chatRoutes, ...moderationRoutes,
                  ...notificationRoutes, ...progressRoutes, ...schedulingRoutes,
                ],
              },
            ],
          },
        ],
      },
      { path: '*', element: <NotFoundPage /> },
    ],
  },
]

export const createRouter = () => createBrowserRouter(routes, { basename: import.meta.env.BASE_URL.replace(/\/$/, '') })
