import type { CircleMember, CircleRole } from './useCircle'

interface Viewer {
  userId: string
  role: CircleRole
  isArchived: boolean
}

/** Direct chat links a student with a teacher or supervisor, never two students or two staff. */
export const canOpenDirectChat = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && member.user_id !== viewer.userId && (viewer.role === 'student') !== (member.role === 'student')

/** Teachers and supervisors change the role of others, never their own. */
export const canChangeRole = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && viewer.role !== 'student' && member.user_id !== viewer.userId

/** Only a teacher removes others. */
export const canRemoveMember = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && viewer.role === 'teacher' && member.user_id !== viewer.userId

export type CircleTab = 'overview' | 'sessions' | 'schedule' | 'chat' | 'members' | 'invitations' | 'requests' | 'progress' | 'excuses' | 'manage'

/** The pages of a circle its member may open. An archived circle keeps only what can be read. */
export function circleTabs(role: CircleRole, isArchived: boolean): CircleTab[] {
  const isStaff = role !== 'student'
  return [
    'overview', 'sessions', 'schedule', 'chat', 'members',
    ...(isStaff ? (['progress', 'excuses'] as const) : []),
    ...(isArchived ? [] : (['invitations'] as const)),
    ...(isStaff && !isArchived ? (['requests'] as const) : []),
    ...(role === 'teacher' && !isArchived ? (['manage'] as const) : []),
  ]
}
