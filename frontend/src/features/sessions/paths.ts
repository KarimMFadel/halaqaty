export const sessionsPath = (circleId: string) => `/circles/${circleId}/sessions`
export const roomPath = (circleId: string, sessionId: string) => `/circles/${circleId}/room/${sessionId}`
/** What an ended session opens: its summary for staff, and one's own attendance for a student. */
export const summaryPath = (circleId: string, sessionId: string, isStaff: boolean) =>
  isStaff ? `/circles/${circleId}/progress/sessions/${sessionId}` : `/circles/${circleId}/sessions/${sessionId}/attendance`
