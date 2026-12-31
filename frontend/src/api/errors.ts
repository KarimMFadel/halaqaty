import type { Text } from '@/i18n/locale'

/** The server stopped waiting for its own work, which may still have finished. */
const requestTimeout = 'ERR_REQUEST_TIMEOUT'

/** A request that failed. `key` is what `errorText` understands; the server's English text is never shown. */
export class ApiError extends Error {
  /** 0 when there is no answer that says what happened: a lost connection, or a request that took too long. */
  readonly status: number
  readonly code: string
  readonly key: string
  /** Fields the server refused, by name. */
  readonly fields: Record<string, string>
  readonly body: unknown

  constructor(status: number, body: unknown) {
    const error = (body as { error?: { code?: string; message?: string; fields?: Record<string, string>; details?: Record<string, string> } } | null)?.error
    const code = error?.code ?? (status === 0 ? 'offline' : 'unknown')
    super(code)
    this.name = 'ApiError'
    this.status = code === requestTimeout ? 0 : status
    this.code = code
    this.key = code === 'ERR_CONFLICT' ? (error?.message ?? code) : code
    this.fields = error?.fields ?? error?.details ?? {}
    this.body = body
  }
}

const wrongPassword: Text = ['البريد الإلكتروني أو كلمة المرور غير صحيحة.', 'The email or password is incorrect.']
const emailInUse: Text = ['هذا البريد الإلكتروني مستخدم في حساب آخر.', 'This email is already used by another account.']
const tooMany: Text = ['محاولات كثيرة. انتظر قليلاً ثم حاول مرة أخرى.', 'Too many attempts. Wait a little, then try again.']
const offline: Text = ['تعذّر الاتصال. تحقق من الإنترنت ثم حاول مرة أخرى.', 'Could not connect. Check your internet, then try again.']
const signInAgain: Text = ['انتهى تسجيل دخولك. سجّل الدخول مرة أخرى.', 'You have been signed out. Please sign in again.']
const unknown: Text = ['حدث خطأ. حاول مرة أخرى.', 'Something went wrong. Please try again.']

// Same words as mobile/lib/core/error_text.dart.
const errors: Record<string, Text> = {
  offline,
  [requestTimeout]: ['استغرق الطلب وقتاً أطول من المعتاد. حاول مرة أخرى.', 'This took longer than usual. Please try again.'],
  'session-missing': signInAgain,
  // A wrong password and an unknown email read the same, so the form never
  // tells which accounts exist.
  'auth/invalid-credential': wrongPassword,
  'auth/wrong-password': wrongPassword,
  'auth/user-not-found': wrongPassword,
  'auth/invalid-login-credentials': wrongPassword,
  'auth/invalid-email': ['البريد الإلكتروني غير صحيح.', 'The email address is not valid.'],
  'auth/email-already-in-use': emailInUse,
  'auth/weak-password': ['كلمة المرور ضعيفة. اختر كلمة مرور أقوى.', 'The password is too weak. Choose a stronger one.'],
  'auth/user-disabled': ['هذا الحساب موقوف.', 'This account is disabled.'],
  'auth/too-many-requests': tooMany,
  'auth/network-request-failed': offline,
  ERR_RATE_LIMIT_EXCEEDED: tooMany,
  ERR_UNAUTHORIZED: signInAgain,
  ERR_SESSION_MISSING: signInAgain,
  ERR_SESSION_NOT_FOUND: signInAgain,
  ERR_SESSION_USER_MISMATCH: signInAgain,
  ERR_SESSION_EXPIRED: signInAgain,
  ERR_SESSION_REVOKED: signInAgain,
  ERR_PROFILE_INCOMPLETE: ['أكمل ملفك الشخصي وتاريخ ميلادك أولاً.', 'Complete your profile and date of birth first.'],
  'email is already registered to another account': emailInUse,
  'user has reached the maximum of 10 circles': ['وصلت إلى الحد الأقصى، وهو 10 حلقات.', 'You have reached the maximum of 10 circles.'],
}

/** The key `errorText` knows for anything that was thrown. */
export function errorKey(error: unknown): string {
  if (error instanceof ApiError) return error.key
  const code = (error as { code?: unknown } | null)?.code
  return typeof code === 'string' ? code : 'unknown'
}

/** The words for a failure. An unknown failure gets a general sentence instead of raw technical text. */
export const errorText = (error: unknown): Text =>
  errors[typeof error === 'string' ? error : errorKey(error)] ?? unknown

const fieldTexts: Record<string, Text> = {
  full_name: ['اكتب الاسم الكامل، من حرفين إلى 150 حرفاً.', 'Enter your full name, 2 to 150 characters.'],
  display_name: ['الاسم المعروض من حرفين إلى 100 حرف.', 'The display name must be 2 to 100 characters.'],
  bio: ['النبذة 500 حرف على الأكثر.', 'The bio can be at most 500 characters.'],
  country: ['اختر الدولة من القائمة.', 'Choose the country from the list.'],
  phone: ['رقم الهاتف 50 خانة على الأكثر.', 'The phone number can be at most 50 characters.'],
  birth_date: ['اختر تاريخ ميلاد صحيحاً.', 'Choose a valid date of birth.'],
  timezone: ['اختر منطقة زمنية من القائمة.', 'Choose a time zone from the list.'],
  name: ['اسم الحلقة من حرفين إلى 100 حرف.', 'The circle name must be 2 to 100 characters.'],
  description: ['الوصف 500 حرف على الأكثر.', 'The description can be at most 500 characters.'],
  rules: ['القواعد 1000 حرف على الأكثر.', 'The rules can be at most 1000 characters.'],
  max_capacity: ['السعة بين 2 و30', 'Capacity must be 2–30'],
}

/** The words under a form field the server refused, or undefined when it did not refuse it. */
export function fieldErrorText(error: unknown, field: string): Text | undefined {
  if (!(error instanceof ApiError) || !(field in error.fields)) return undefined
  return fieldTexts[field] ?? ['هذه القيمة غير مقبولة.', 'This value is not valid.']
}
