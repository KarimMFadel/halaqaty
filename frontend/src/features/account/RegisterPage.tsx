import { useRef, useState, type FormEvent } from 'react'
import { Link, useLocation } from 'react-router'
import { errorText } from '@/api/errors'
import { register, useAuth } from '@/auth/store'
import { useLocale, type Language } from '@/i18n/locale'
import { Button, SelectField, TextField } from '@/ui'
import { focusFirstProblem } from './formFocus'
import { legalTexts } from './legalText'
import { Notice } from './Notice'
import { PasswordField } from './PasswordField'
import { displayNameProblem, emailProblem, newPasswordProblem } from './signInChecks'
import { SignInFrame } from './SignInFrame'

export function RegisterPage() {
  const { t, pick, language, choose } = useLocale()
  const { state } = useLocation()
  const busy = useAuth((auth) => auth.busy)
  const error = useAuth((auth) => auth.error)
  const form = useRef<HTMLFormElement>(null)
  const [name, setName] = useState('')
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [wasTried, setTried] = useState(false)
  const problems = { name: displayNameProblem(name), email: emailProblem(email), password: newPasswordProblem(password) }
  const shown = (field: keyof typeof problems) => (wasTried && problems[field] ? pick(problems[field]) : null)

  const submit = (event: FormEvent) => {
    event.preventDefault()
    setTried(true)
    if (problems.name || problems.email || problems.password) return focusFirstProblem(form.current)
    void register({ email: email.trim(), password, displayName: name.trim(), language })
  }
  return (
    <SignInFrame title={t('إنشاء حساب', 'Create Account')} subtitle={t('أنشئ حسابك للانضمام إلى حلقتك', 'Create your account to join your circle')}>
      <form ref={form} noValidate onSubmit={submit} className="flex flex-col gap-5">
        <TextField label={t('الاسم المعروض', 'Display Name')} name="name" autoComplete="name" value={name} onChange={(event) => setName(event.target.value)} error={shown('name')} />
        <TextField label={t('البريد الإلكتروني', 'Email')} type="email" name="email" dir="ltr" className="rtl:text-right" autoComplete="email" value={email} onChange={(event) => setEmail(event.target.value)} error={shown('email')} />
        <PasswordField autoComplete="new-password" value={password} onChange={(event) => setPassword(event.target.value)} error={shown('password')} />
        {/* The choice turns the page at once, before the account exists (FR-029). */}
        <SelectField label={t('اللغة المفضلة', 'Preferred Language')} value={language} onChange={(event) => choose(event.target.value as Language)}>
          <option value="ar">{t('العربية', 'Arabic')}</option>
          <option value="en">{t('الإنجليزية', 'English')}</option>
        </SelectField>
        <p className="border-s-4 border-gold ps-4 text-muted">
          {t(
            'إذا علّمت غيرك في حلقتي، فاسمك جزء من إسناد طلابك. وإذا حذفت حسابك يومًا، فسنسألك هل يبقى اسمك على سجلاتهم.',
            "If you teach others here, your name is part of your students' isnad. If you ever delete your account, we will ask whether it may stay on their records.",
          )}
        </p>
        {wasTried && error && !busy && <Notice tone="problem">{pick(errorText(error))}</Notice>}
        <Button type="submit" busy={busy}>{t('إنشاء حساب', 'Register')}</Button>
        <div className="text-center text-muted">
          <p>{t('نستخدم بريدك الإلكتروني لإنشاء حسابك وتسجيل دخولك.', 'We use your email to create your account and sign you in.')}</p>
          <p className="flex flex-wrap justify-center gap-x-5">
            {/* In a new tab, so that nothing typed here is lost. */}
            {legalTexts.map(({ name: text, title }) => (
              <Link key={text} to={`/legal/${text}`} target="_blank" className="flex min-h-12 items-center font-semibold text-primary hover:underline">{pick(title)}</Link>
            ))}
          </p>
        </div>
        <Link to="/login" state={state} className="flex min-h-12 items-center justify-center font-semibold text-primary hover:underline">
          {t('لديك حساب بالفعل؟ تسجيل الدخول', 'Already registered? Sign in')}
        </Link>
      </form>
    </SignInFrame>
  )
}
