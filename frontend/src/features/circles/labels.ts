import type { Text } from '@/i18n/locale'
import type { Circle, CircleRole } from './useCircle'

export type Audience = NonNullable<Circle['gender_restriction']>

export const roleText: Record<CircleRole, Text> = {
  teacher: ['معلم', 'Teacher'],
  supervisor: ['مشرف', 'Supervisor'],
  student: ['طالب', 'Student'],
}

export const audienceText: Record<Audience, Text> = {
  unspecified: ['غير محدد', 'Unspecified'],
  male: ['ذكور', 'Male'],
  female: ['إناث', 'Female'],
  mixed: ['مختلطة', 'Mixed'],
}

const languages: Record<string, Text> = { ar: ['العربية', 'Arabic'], en: ['الإنجليزية', 'English'] }
export const languageText = (code: string): Text => languages[code] ?? [code, code]

/** An invitation to a role this version does not know. */
export const unknownInvitation: Text = ['دعوة: غير معروف', 'Invitation: Unknown']
export const requestWaiting: Text = ['طلبك في انتظار الموافقة', 'Your request is waiting for approval']
export const approvalTitle: Text = ['الانضمام بموافقة', 'Members need approval']
export const approvalHint: Text = ['المعلّم أو المشرف يقبل كل من يطلب الانضمام', 'A teacher or supervisor accepts each person who asks to join']
export const archivedNotice: Text = ['هذه الحلقة مؤرشفة ومتاحة للقراءة فقط', 'This circle is archived and read-only.']
export const needsApproval = (circle: Pick<Circle, 'join_policy'>) => circle.join_policy === 'approval'
