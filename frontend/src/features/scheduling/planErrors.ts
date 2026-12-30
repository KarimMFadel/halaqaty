import type { Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import type { Text } from '@/i18n/locale'

export type OverlapWarning = Schema<'WarningResult'>['warnings'][number]

/** The overlaps a refused save lists, or none when it was refused for another reason. */
export function overlapsOf(error: unknown): OverlapWarning[] {
  if (!(error instanceof ApiError) || error.status !== 409) return []
  const body = error.body as { error?: { warnings?: Partial<Schema<'WarningResult'>> } } | null
  return body?.error?.warnings?.warnings ?? []
}

const statusOf = (error: unknown) => (error instanceof ApiError ? error.status : -1)

/** Why a schedule was not saved. */
export function scheduleErrorText(error: unknown): Text {
  switch (statusOf(error)) {
    case 0: return ['لا يوجد اتصال. لم يتم حفظ التغيير.', 'No connection. Your change was not saved.']
    case 401:
    case 403: return ['لا تملك صلاحية تعديل هذه المواعيد', 'You do not have permission to change this schedule']
    case 409: return ['تغير هذا الموعد في مكان آخر. راجع وحاول مجددًا.', 'This schedule changed elsewhere. Review and retry.']
    case 400:
    case 422: return ['تم رفض الموعد. تحقق من القيم.', 'The schedule was rejected. Check the values.']
    default: return ['تعذر الحفظ. حاول مرة أخرى.', 'Could not save. Try again.']
  }
}

const cannotConnect: Text = ['تعذر الاتصال. تحقق من اتصالك ثم أعد المحاولة.', 'Could not connect. Check your connection and try again.']

/** Why a one-off session was not created. */
export function oneOffCreateErrorText(error: unknown): Text {
  switch (statusOf(error)) {
    case 0: return cannotConnect
    case 403: return ['لم يعد لديك إذن إنشاء جلسة لهذه الحلقة.', 'You no longer have permission to plan a session for this circle.']
    default: return ['تعذر إنشاء الجلسة. تحقق من البيانات ثم أعد المحاولة.', 'Could not create the session. Check the details and retry.']
  }
}

/** Why an edit or a cancellation of a one-off session was not saved. */
export function oneOffChangeErrorText(error: unknown): Text {
  switch (statusOf(error)) {
    case 0: return cannotConnect
    case 403: return ['لم يعد لديك إذن تعديل هذه الجلسة.', 'You no longer have permission to change this session.']
    case 409: return ['تغيرت الجلسة أو بدأت. ارجع إلى التقويم وحاول مرة أخرى.', 'The session changed or has started. Go back to the calendar and try again.']
    default: return ['تعذر حفظ التغيير. تحقق من البيانات ثم أعد المحاولة.', 'Could not save the change. Check the details and retry.']
  }
}

/** Why a planned session did not start. */
export function startErrorText(error: unknown): Text {
  if (error instanceof ApiError && error.code === 'ERR_SESSION_TOO_EARLY') {
    return ['لم يحن موعد هذه الجلسة بعد. ابدأها عند وقتها.', 'This session has not reached its start time yet. Start it when it is due.']
  }
  switch (statusOf(error)) {
    case 0: return ['تعذر بدء الجلسة. تحقق من اتصالك وحاول مرة أخرى.', 'Could not start the session. Check your connection and try again.']
    case 401:
    case 403: return ['لا يمكنك بدء جلسات هذه الحلقة.', 'You cannot start sessions in this circle.']
    case 404:
    case 409: return ['لا يمكن بدء هذه الجلسة الآن. ربما أُلغيت أو انتهت.', 'This session can no longer be started. It may have been cancelled or ended.']
    default: return ['تعذر بدء الجلسة. حاول مرة أخرى.', 'Could not start the session. Try again.']
  }
}
