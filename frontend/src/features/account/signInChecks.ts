import type { Text } from '@/i18n/locale'

// Rules and words of the forms in mobile/lib/features/auth/presentation.

export const emailProblem = (email: string): Text | null => (email.trim() ? null : ['البريد مطلوب', 'Email is required'])

const invalidEmail: Text = ['اكتب بريدًا إلكترونيًا صحيحًا', 'Enter a valid email address']

/** Catches slips such as a missing `@`; Firebase decides what is valid. */
export const resetEmailProblem = (email: string): Text | null =>
  emailProblem(email) ?? (/^\S+@\S+\.\S+$/.test(email.trim()) ? null : invalidEmail)

export const passwordProblem = (password: string): Text | null => (password ? null : ['كلمة المرور مطلوبة', 'Password is required'])

export const newPasswordProblem = (password: string): Text | null =>
  passwordProblem(password) ??
  (password.length < 6 ? ['كلمة المرور يجب أن تكون 6 أحرف على الأقل', 'Password must be at least 6 characters'] : null)

export function displayNameProblem(name: string): Text | null {
  const { length } = name.trim()
  if (length === 0) return ['الاسم المعروض مطلوب', 'Display name is required']
  if (length < 2) return ['الاسم يجب أن يكون حرفين على الأقل', 'Display name must be at least 2 characters']
  if (length > 100) return ['الاسم يجب أن لا يتجاوز 100 حرف', 'Display name must be at most 100 characters']
  return null
}

/** Firebase hides these only while its email enumeration protection is on, so the page must not depend on it. */
const hiddenAnswers = new Set(['auth/user-not-found', 'auth/user-disabled'])

/** What to say after a failed request for a reset link, or null when it must look like a success (OQ-079). */
export function resetFailure(code: string): Text | null {
  if (hiddenAnswers.has(code)) return null
  switch (code) {
    case 'auth/invalid-email':
      return invalidEmail
    case 'auth/network-request-failed':
      return ['لا يوجد اتصال بالإنترنت. حاول مرة أخرى.', 'There is no internet connection. Try again.']
    case 'auth/too-many-requests':
      return ['طلبات كثيرة. انتظر قليلًا ثم حاول مرة أخرى.', 'Too many requests. Wait a while, then try again.']
    default:
      return ['تعذر إرسال الرسالة. حاول مرة أخرى.', 'We could not send the message. Try again.']
  }
}
