import { ApiError, errorKey, errorText } from '@/api/errors'
import type { Text } from '@/i18n/locale'

const circleFull: Text = ['الحلقة مكتملة السعة', 'This circle is full']
const circleArchived: Text = ['هذه الحلقة مؤرشفة ومتاحة للقراءة فقط', 'This circle is archived and available read-only']

// Keys are the ones of `ApiError.key`.
const joinErrors: Record<string, Text> = {
  'user is already a circle member': ['أنت عضو في هذه الحلقة بالفعل', 'You are already a member'],
  'circle has reached its maximum capacity': circleFull,
  'circle is archived': circleArchived,
  'user has reached the maximum of 10 circles': ['لا يمكنك الانضمام إلى أكثر من 10 حلقات', 'You cannot join more than 10 circles'],
  'circle invitation is no longer pending or eligible': ['هذه الدعوة لم تعد متاحة', 'This invitation is no longer available'],
  'circle is private': ['هذه الحلقة خاصة وتتطلب رابط دعوة', 'This circle requires an invite link'],
  ERR_JOIN_REQUEST_TOO_SOON: ['يمكنك الطلب مرة أخرى بعد 24 ساعة من الرد', 'You can ask again 24 hours after the answer'],
}

const staffErrors: Record<string, Text> = {
  ERR_PROFILE_INCOMPLETE: ['لم يُكمل صاحب الطلب ملفه الشخصي بعد', 'This person has not completed their profile yet'],
  'circle has reached its maximum capacity': circleFull,
  'circle is archived': circleArchived,
  'user has reached the maximum of 10 circles': ['صاحب الطلب في 10 حلقات بالفعل', 'This person is already in 10 circles'],
  'join request is no longer waiting for an answer': ['هذا الطلب لم يعد ينتظر ردًا', 'This request no longer waits for an answer'],
  ERR_CIRCLE_OWNER_PROTECTED: ['هذا الشخص مالك الحلقة، فلا يمكن تغيير دوره أو إزالته.', 'This person owns the circle, so they cannot be removed or given another role.'],
}

export const inviteInvalid: Text = ['رابط الدعوة غير صالح', 'The invite link is invalid']

/** Why joining failed. A missing circle means a wrong code for a link, and a closed circle for a public one. */
export function joinErrorText(error: unknown, way: 'link' | 'public'): Text {
  if (error instanceof ApiError && error.status === 404) {
    return way === 'link' ? inviteInvalid : ['هذه الحلقة لم تعد متاحة', 'This circle is no longer available']
  }
  return joinErrors[errorKey(error)] ?? errorText(error)
}

/** Why something a teacher or supervisor did to another person failed. */
export const staffErrorText = (error: unknown): Text => staffErrors[errorKey(error)] ?? errorText(error)

/** The person may no longer see the circle, or it is gone. Trying again cannot help. */
export const isAccessLost = (error: unknown) => error instanceof ApiError && (error.status === 403 || error.status === 404)
