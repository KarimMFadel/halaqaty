import { ApiError, errorText } from '@/api/errors'
import { unknownText, type Text } from '@/i18n/locale'
import type { AccountAction, Reason, StaffReport } from './rules'

export const reasonTexts: Record<Reason, Text> = {
  spam: ['رسائل مزعجة', 'Spam'],
  harassment: ['إساءة أو تحرش', 'Abuse or harassment'],
  inappropriate: ['محتوى غير لائق', 'Inappropriate content'],
  impersonation: ['انتحال شخصية', 'Impersonation'],
  sexual_content: ['محتوى جنسي', 'Sexual content'],
  threats: ['تهديد', 'Threats'],
  child_safety: ['إيذاء الأطفال', 'Harm to children'],
  other: ['سبب آخر', 'Something else'],
}

export const targetTexts: Record<StaffReport['target'], Text> = {
  message: ['بلاغ عن رسالة', 'About a message'],
  person: ['بلاغ عن شخص', 'About a person'],
}

export const outcomeTexts: Record<NonNullable<StaffReport['outcome']>, Text> = {
  dismissed: ['لا مخالفة', 'No breach'],
  warned: ['تحذير', 'Warned'],
  closed: ['أُغلق الحساب', 'Account closed'],
  removed: ['حُذفت الرسالة', 'Message removed'],
}

type Role = NonNullable<StaffReport['reporter_role']>
export const sentByTexts: Record<Role, Text> = {
  teacher: ['من معلم', 'From a teacher'],
  supervisor: ['من مشرف', 'From a supervisor'],
  student: ['من طالب', 'From a student'],
}

const reporterRoleTexts: Record<Role, Text> = {
  teacher: ['معلم في حلقة جمعتهما وقت البلاغ', 'Teacher in a circle they shared when it was sent'],
  supervisor: ['مشرف في حلقة جمعتهما وقت البلاغ', 'Supervisor in a circle they shared when it was sent'],
  student: ['طالب في حلقة جمعتهما وقت البلاغ', 'Student in a circle they shared when it was sent'],
}
export const reporterRoleText = (role: StaffReport['reporter_role']): Text =>
  role ? (reporterRoleTexts[role] ?? unknownText) : ['لا توجد حلقة مسجلة جمعتهما وقت البلاغ', 'No circle on record that they shared when it was sent']

export const actionTexts: Record<AccountAction['kind'], Text> = {
  warning: ['تحذير', 'Warning'],
  closure: ['إغلاق الحساب', 'Account closure'],
}

export const decisionRecorded: Text = ['تم تسجيل القرار', 'Decision recorded']

const failures: Record<string, Text> = {
  ERR_REPORT_REVIEWED: ['سُجّل قرار على هذا البلاغ من قبل، وهو المعروض هنا.', 'A decision was already recorded for this report. It is shown here.'],
  ERR_CLOSURE_NEEDS_WARNING: ['لا يمكن إغلاق الحساب لهذا السبب دون تحذير سارٍ يسبق ما حدث. يمكنك إرسال تحذير.', 'The account cannot be closed for this reason without a warning in force from before this happened. You can send a warning.'],
  ERR_STAFF_ACCOUNT: ['هذا الشخص من مسؤولي التطبيق، فلا يمكن تحذيره أو إغلاق حسابه من هنا.', 'This person is app staff, so they cannot be warned or closed here.'],
  ERR_ACCOUNT_CLOSED_BY_STAFF: ['هذا الحساب مغلق بالفعل.', 'This account is already closed.'],
  ERR_ACTION_NOT_REVERSIBLE: ['لا يمكن التراجع عن هذا القرار. ربما أُلغي من قبل أو مُحيت بيانات الشخص.', 'This decision cannot be reversed. It may already be reversed, or the data was erased.'],
}

/** Why a decision, a reversal or an acknowledgement was not saved. */
export function moderationErrorText(error: unknown): Text {
  if (!(error instanceof ApiError)) return errorText(error)
  const known = failures[error.code]
  if (known) return known
  switch (error.status) {
    case 0: return ['انقطع الاتصال ولا نعرف هل اكتمل الطلب. تحقق من الاتصال ثم حاول مرة أخرى.', 'The connection was lost, and we do not know if this finished. Check your connection, then try again.']
    case 403: return ['مراجعة البلاغات لم تعد متاحة لك.', 'You can no longer review reports.']
    case 404: return ['لم يعد هذا البلاغ أو القرار موجودًا. ربما مُحيت بيانات الشخص.', 'This report or decision no longer exists. The data may have been erased.']
    case 422: return ['لم تُقبل البيانات. راجع السبب والنص ثم حاول مرة أخرى.', 'This was not accepted. Check the reason and the text, then try again.']
    default: return errorText(error)
  }
}
