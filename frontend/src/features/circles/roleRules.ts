import { isStaffRole, type CircleMember, type CircleRole } from './useCircle'

interface Viewer {
  userId: string
  role: CircleRole
  isArchived: boolean
}

/** Direct chat links a student with a teacher or supervisor, never two students or two staff. */
export const canOpenDirectChat = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && member.user_id !== viewer.userId && (isStaffRole(member.role) ? !isStaffRole(viewer.role) : member.role === 'student' && isStaffRole(viewer.role))

/** Teachers and supervisors change the role of others, never their own, nor one this version does not know. */
export const canChangeRole = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && isStaffRole(viewer.role) && member.user_id !== viewer.userId && (isStaffRole(member.role) || member.role === 'student')

/** Only a teacher removes others. */
export const canRemoveMember = (viewer: Viewer, member: CircleMember) =>
  !viewer.isArchived && viewer.role === 'teacher' && member.user_id !== viewer.userId

export type CircleTab = 'overview' | 'sessions' | 'schedule' | 'chat' | 'members' | 'invitations' | 'requests' | 'progress' | 'excuses' | 'manage'

/** The pages of a circle its member may open. An archived circle keeps only what can be read. */
export function circleTabs(role: CircleRole, isArchived: boolean): CircleTab[] {
  const isStaff = isStaffRole(role)
  return [
    'overview', 'sessions', 'schedule', 'chat', 'members',
    ...(isStaff ? (['progress', 'excuses'] as const) : []),
    ...(isArchived ? [] : (['invitations'] as const)),
    ...(isStaff && !isArchived ? (['requests'] as const) : []),
    ...(role === 'teacher' && !isArchived ? (['manage'] as const) : []),
  ]
}
