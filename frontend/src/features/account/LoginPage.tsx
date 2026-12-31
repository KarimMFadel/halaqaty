import { useRef, useState, type FormEvent } from 'react'
import { Link, useLocation } from 'react-router'
import { errorText } from '@/api/errors'
import { signIn, useAuth } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { Button, TextField } from '@/ui'
import { focusFirstProblem } from './formFocus'
import { Notice } from './Notice'
import { PasswordField } from './PasswordField'
import { emailProblem, passwordProblem } from './signInChecks'
import { SignInFrame } from './SignInFrame'

export function LoginPage() {
  const { t, pick } = useLocale()
  const { state } = useLocation()
  const busy = useAuth((auth) => auth.busy)
  const error = useAuth((auth) => auth.error)
  const form = useRef<HTMLFormElement>(null)
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [wasTried, setTried] = useState(false)
  const problems = { email: emailProblem(email), password: passwordProblem(password) }
  // An error of another form does not belong here; a session that ended does.
  const shownError = error && (wasTried || error === 'session-missing') ? error : null

  const submit = (event: FormEvent) => {
    event.preventDefault()
    setTried(true)
    if (problems.email || problems.password) return focusFirstProblem(form.current)
    void signIn(email.trim(), password)
  }
  return (
    <SignInFrame title={t('تسجيل الدخول', 'Sign In')} subtitle={t('مرحباً بعودتك إلى حلقاتك', 'Welcome back to your circles')}>
      <form ref={form} noValidate onSubmit={submit} className="flex flex-col gap-5">
        <TextField label={t('البريد الإلكتروني', 'Email')} type="email" name="email" dir="ltr" className="rtl:text-right" autoComplete="email" value={email} onChange={(event) => setEmail(event.target.value)} error={wasTried && problems.email ? pick(problems.email) : null} />
        <PasswordField autoComplete="current-password" value={password} onChange={(event) => setPassword(event.target.value)} error={wasTried && problems.password ? pick(problems.password) : null} />
        <Link to="/password-reset" state={{ ...state, email: email.trim() }} className="-my-2 flex min-h-12 items-center self-end font-semibold text-primary hover:underline">
          {t('نسيت كلمة المرور؟', 'Forgot password?')}
        </Link>
        {shownError && !busy && <Notice tone="problem">{pick(errorText(shownError))}</Notice>}
        <Button type="submit" busy={busy}>{t('دخول', 'Sign In')}</Button>
        <Link to="/register" state={state} className="flex min-h-12 items-center justify-center font-semibold text-primary hover:underline">
          {t('ليس لديك حساب؟ إنشاء حساب', 'No account yet? Create one')}
        </Link>
      </form>
    </SignInFrame>
  )
}
