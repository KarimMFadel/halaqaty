import type { RouteObject } from 'react-router'

export const circleSessionRoutes: RouteObject[] = [
  { path: 'sessions', lazy: async () => ({ Component: (await import('./SessionsPage')).SessionsPage }) },
]

export const roomRoutes: RouteObject[] = [
  { path: 'circles/:circleId/room/:sessionId', lazy: async () => ({ Component: (await import('./room/RoomPage')).RoomPage }) },
]
