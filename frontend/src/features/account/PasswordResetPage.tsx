import { useMutation } from '@tanstack/react-query'
import { sendPasswordResetEmail } from 'firebase/auth'
import { MailCheck } from 'lucide-react'
import { useRef, useState, type FormEvent } from 'react'
import { useLocation } from 'react-router'
import { errorKey } from '@/api/errors'
import { useLocale } from '@/i18n/locale'
import { firebaseAuth } from '@/lib/firebase'
import { Button, LinkButton, TextField } from '@/ui'
import { focusFirstProblem } from './formFocus'
import { Notice } from './Notice'
import { resetEmailProblem, resetFailure } from './signInChecks'
import { SignInFrame } from './SignInFrame'

/** Asks for a password reset email. The answer is the same whether or not the email has an account (OQ-079). */
export function PasswordResetPage() {
  const { t, pick, language } = useLocale()
  const visit = useLocation().state as { email?: string } | null
  const form = useRef<HTMLFormElement>(null)
  const [email, setEmail] = useState(visit?.email ?? '')
  const [wasTried, setTried] = useState(false)
  const send = useMutation({
    mutationFn: async () => {
      firebaseAuth.languageCode = language
      await sendPasswordResetEmail(firebaseAuth, email.trim())
    },
  })
  const problem = resetEmailProblem(email)
  const failure = send.error && resetFailure(errorKey(send.error))

  const submit = (event: FormEvent) => {
    event.preventDefault()
    setTried(true)
    if (problem) return focusFirstProblem(form.current)
    send.mutate()
  }
  const title = t('استعادة كلمة المرور', 'Reset password')
  if (send.isSuccess || (send.isError && !failure)) {
    return (
      <SignInFrame title={title}>
        <div className="flex flex-col gap-5">
          <MailCheck className="size-14 text-primary" aria-hidden />
          <p dir="ltr" className="text-lg font-semibold wrap-anywhere rtl:text-right">{email.trim()}</p>
          <p role="status" className="text-lg">
            {t('إذا كان لهذا البريد حساب، فستصلك رسالة فيها رابط لاختيار كلمة مرور جديدة.', 'If this email has an account, you will get a message with a link to choose a new password.')}
          </p>
          <p className="text-muted">
            {t(
              'لم تجدها؟ ابحث في الرسائل غير المرغوب فيها. وبعد اختيار كلمة المرور، ارجع إلى هنا وسجّل الدخول بها.',
              'Cannot find it? Check your spam folder. After you choose a password, come back here and sign in with it.',
            )}
          </p>
          <LinkButton to="/login" state={visit}>{t('العودة لتسجيل الدخول', 'Back to sign in')}</LinkButton>
          <Button variant="text" onClick={() => send.reset()}>{t('تصحيح البريد أو إعادة الإرسال', 'Correct the email or send again')}</Button>
        </div>
      </SignInFrame>
    )
  }
  return (
    <SignInFrame title={title} subtitle={t('اكتب بريدك، وسنرسل إليك رابطًا لاختيار كلمة مرور جديدة.', 'Enter your email, and we will send you a link to choose a new password.')}>
      <form ref={form} noValidate onSubmit={submit} className="flex flex-col gap-5">
        <TextField label={t('البريد الإلكتروني', 'Email')} type="email" name="email" dir="ltr" className="rtl:text-right" autoComplete="email" disabled={send.isPending} value={email} onChange={(event) => setEmail(event.target.value)} error={wasTried && problem ? pick(problem) : null} />
        {failure && <Notice tone="problem">{pick(failure)}</Notice>}
        <Button type="submit" busy={send.isPending}>{t('إرسال الرابط', 'Send link')}</Button>
        <LinkButton variant="text" to="/login" state={visit}>{t('العودة لتسجيل الدخول', 'Back to sign in')}</LinkButton>
      </form>
    </SignInFrame>
  )
}
