import type { RouteObject } from 'react-router'

const overview = async () => ({ Component: (await import('./CircleOverviewPage')).CircleOverviewPage })
const joinPage = async () => ({ Component: (await import('./JoinCirclePage')).JoinCirclePage })
const ownershipPage = async () => ({ Component: (await import('./OwnershipRequestsPage')).OwnershipRequestsPage })

export const circleHomeRoutes: RouteObject[] = [
  { index: true, lazy: overview },
  { path: 'members', lazy: async () => ({ Component: (await import('./MembersPage')).MembersPage }) },
  { path: 'requests', lazy: async () => ({ Component: (await import('./JoinRequestsPage')).JoinRequestsPage }) },
  { path: 'invitations', lazy: async () => ({ Component: (await import('./InvitationsPage')).InvitationsPage }) },
  { path: 'manage', lazy: async () => ({ Component: (await import('./ManageCirclePage')).ManageCirclePage }) },
]

export const circlesRoutes: RouteObject[] = [
  { path: 'home', lazy: async () => ({ Component: (await import('./HomePage')).HomePage }) },
  { path: 'circles', lazy: async () => ({ Component: (await import('./CirclesPage')).CirclesPage }) },
  { path: 'circles/new', lazy: async () => ({ Component: (await import('./CreateCirclePage')).CreateCirclePage }) },
  { path: 'circles/join', lazy: joinPage },
  { path: 'join/:code', lazy: joinPage },
  { path: 'my-invitations', lazy: async () => ({ Component: (await import('./MyInvitationsPage')).MyInvitationsPage }) },
  { path: 'ownership-requests', lazy: ownershipPage },
  { path: 'ownership-requests/:transferId', lazy: ownershipPage },
]
