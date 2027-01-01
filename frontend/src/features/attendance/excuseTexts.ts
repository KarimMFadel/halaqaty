import { ApiError } from '@/api/errors'
import { attendanceLabel } from '@/features/progress/labels'
import { tooManyRequests } from '@/features/progress/parts'
import type { Text } from '@/i18n/locale'
import type { ExcuseRequest } from './excuses'
import { ExcuseRefused } from './excuseWrites'

const recorded = (status: NonNullable<ExcuseRequest['attendance_status']>): Text => {
  const [arabic, english] = attendanceLabel(status).text
  return [`الحضور المسجل: ${arabic}`, `Recorded attendance: ${english}`]
}

const unknownStatus: Text = ['حالة العذر: غير معروف', 'Excuse status: Unknown']

/** What the request means for the student's attendance, said to the student. */
export function studentEffect(request: ExcuseRequest): Text {
  if (!request.is_applicable) return ['أُلغيت الجلسة أو تغيّر موعدها، فلم يعد الطلب مطلوبًا.', 'The session was cancelled or moved, so this request no longer applies.']
  if (request.status === 'pending') return ['لا يتغير حضورك قبل القرار.', 'Your attendance does not change before a decision.']
  if (request.status === 'rejected') return ['يمكنك إرسال توضيح جديد، وسيعود الطلب إلى المراجعة.', 'You can send a new explanation, and the request returns to review.']
  if (request.status !== 'approved') return unknownStatus
  switch (request.attendance_status) {
    case null: return ['إذا غبت عن الجلسة، سيُسجَّل غيابك بعذر.', 'If you miss the session, it will be recorded as excused.']
    case 'excused': return ['سُجّل غيابك بعذر.', 'Your absence is recorded as excused.']
    case 'present':
    case 'late': return ['حضرت الجلسة، فبقي حضورك كما هو.', 'You attended, so your attendance stays as it is.']
    default: return recorded(request.attendance_status)
  }
}

/** What the decision in effect does to the attendance, said to staff. */
export function staffEffect({ status, attendance_status: attendance }: ExcuseRequest): Text {
  if (status !== 'approved' && status !== 'rejected') return unknownStatus
  if (status === 'rejected') return attendance === null ? ['لن يغيّر العذر تسجيل الحضور.', 'The excuse will not change the attendance.'] : recorded(attendance)
  switch (attendance) {
    case null: return ['إذا غاب الطالب، سيُسجَّل غيابه بعذر.', 'If the student is absent, it will be recorded as excused.']
    case 'excused': return ['سُجّل الغياب بعذر.', 'The absence is recorded as excused.']
    case 'present':
    case 'late': return ['حضر الطالب، فبقي حضوره كما هو.', 'The student attended, so the attendance stays as it is.']
    default: return recorded(attendance)
  }
}

const statusOf = (error: unknown) => (error instanceof ApiError ? error.status : -1)

/** Why the student's text was not saved. The text is still in the form. */
export function sendErrorText(error: unknown): Text {
  if (error instanceof ExcuseRefused) {
    return error.reason === 'conflict'
      ? ['تغيّر هذا الطلب منذ فتحته. راجع حالته قبل الإرسال.', 'This request changed since you opened it. Check its status before sending.']
      : ['لم يعد إرسال عذر أو تعديله ممكنًا. قد تكون الحلقة مؤرشفة.', 'The excuse can no longer be sent or edited. The circle may be archived.']
  }
  switch (statusOf(error)) {
    case 0: return ['لم يتأكد إرسال العذر. النص محفوظ هنا ما دامت الشاشة مفتوحة. تحقق من الاتصال ثم أرسله مرة أخرى.', 'Sending is not confirmed. Your text stays here while this screen is open. Check your connection, then send it again.']
    case 403: return ['لا يمكنك إرسال عذر في هذه الحلقة الآن. قد تكون مؤرشفة، أو لم تعد طالبًا فيها.', 'You cannot send an excuse in this circle now. It may be archived, or you may no longer be its student.']
    case 404: return ['لم تعد هذه الجلسة تقبل عذرًا.', 'This session no longer accepts an excuse.']
    case 422: return ['لم يُقبل النص. اكتب سببًا لا يزيد على 500 حرف.', 'The text was not accepted. Write a reason of up to 500 characters.']
    case 429: return tooManyRequests
    default: return ['تعذر الإرسال. النص محفوظ هنا. حاول مرة أخرى.', 'Could not send. Your text is still here. Try again.']
  }
}

/** Why the reviewer's decision was not saved. */
export function decisionErrorText(error: unknown): Text {
  if (error instanceof ExcuseRefused) {
    return error.reason === 'conflict'
      ? ['تغيّر هذا الطلب منذ فتحته. راجعه ثم اختر القرار.', 'This request changed since you opened it. Review it, then choose.']
      : ['لم يعد تسجيل قرار ممكنًا. قد تكون الحلقة مؤرشفة.', 'A decision can no longer be recorded. The circle may be archived.']
  }
  switch (statusOf(error)) {
    case 0: return ['لم يتأكد تسجيل القرار. تحقق من الاتصال ثم اختره مرة أخرى.', 'The decision is not confirmed. Check your connection, then choose it again.']
    case 403: return ['لا يمكنك تسجيل قرار في هذا الطلب.', 'You cannot record a decision on this request.']
    case 429: return tooManyRequests
    default: return ['تعذر تسجيل القرار. حاول مرة أخرى.', 'Could not record the decision. Try again.']
  }
}
