import { useQuery, useQueryClient } from '@tanstack/react-query'
import { useEffect } from 'react'
import { useNavigate, useParams } from 'react-router'
import { useUser } from '@/auth/store'
import { circleMembersQuery, isStaffRole } from '@/features/circles/useCircle'
import { asksBeforeLeaving, liveSession, useLiveSession } from '../liveSession'
import { sessionsPath } from '../paths'
import { sessionsQuery, useFollowSessions } from '../sessionsQuery'
import { LiveRoom } from './LiveRoom'
import { MicrophoneDisclosure } from './MicrophoneDialogs'
import { Ended, Entering, EntryProblem, OtherRoomOpen, Waiting } from './RoomStates'
import './room.css'

/** One session, full screen: before it, in it, and after it. */
export function RoomPage() {
  const { circleId = '', sessionId = '' } = useParams()
  const user = useUser()
  const view = useLiveSession()
  const client = useQueryClient()
  const navigate = useNavigate()
  const sessions = useQuery(sessionsQuery(circleId))
  const members = useQuery(circleMembersQuery(circleId))
  useFollowSessions(circleId)
  const isHere = view.sessionId === sessionId
  // An ended session has nothing left to come back to.
  useEffect(() => () => {
    if (liveSession.view.status === 'ended') void liveSession.leave()
  }, [])

  const session = sessions.data?.find((candidate) => candidate.id === sessionId)
  const isStaff = isStaffRole(members.data?.find((member) => member.user_id === user.id)?.role ?? 'student')
  const leave = () => {
    void liveSession.leave()
    leftRoom()
  }
  const leftRoom = () => {
    // The list counts who is present, so it is read once the server knows.
    void liveSession.departed().then(() => client.invalidateQueries({ queryKey: ['circle', circleId, 'sessions'] }))
    void navigate(sessionsPath(circleId))
  }
  const enter = () => void liveSession.enter({ sessionId, circleId, starts: isStaff && session?.status === 'scheduled' })

  if (isHere && view.status === 'ended') return <Ended circleId={circleId} sessionId={sessionId} isStaff={view.isModerator} />
  if (isHere && asksBeforeLeaving(view)) {
    return (
      <>
        <LiveRoom key={sessionId} view={view} circleId={circleId} onLeft={leftRoom} />
        <MicrophoneDisclosure />
      </>
    )
  }
  if (isHere && view.status === 'loading') return <Entering onBack={leave} />
  if (isHere && view.status === 'error') return <EntryProblem problem={view.problem} onRetry={() => void liveSession.retry()} onLeave={leave} />
  if (session?.status === 'ended') return <Ended circleId={circleId} sessionId={sessionId} isStaff={isStaff} />
  if (view.circleId && view.sessionId && !isHere && asksBeforeLeaving(view)) return <OtherRoomOpen view={view} circleId={view.circleId} sessionId={view.sessionId} />
  return (
    <Waiting
      circleId={circleId}
      session={session}
      isStaff={isStaff}
      isLoading={sessions.isLoading || members.isLoading}
      error={session && members.data ? null : (sessions.error ?? members.error)}
      onRetry={() => { void sessions.refetch(); void members.refetch() }}
      onEnter={enter}
    />
  )
}
