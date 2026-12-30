import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Archive, CalendarDays, Check, X, type LucideIcon } from 'lucide-react'
import { useEffect, useRef, useState, type FormEvent, type ReactNode } from 'react'
import { useUser } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { fullDate } from '@/lib/dates'
import { Button, Card, LinkButton, Loading, PageHeader } from '@/ui'
import { Notice } from '../Notice'
import { PasswordField } from '../PasswordField'
import { closeAccount, closureProblemTexts, isAboutPassword, type ClosureKind, type ClosureProblem } from './closeAccount'
import { circlesToArchive, closureStatusQuery, useClosureContext } from './closureStatus'

/** Problems after which the server's list of what to settle is worth reading again. */
const changesStatus = new Set<ClosureProblem | null>(['circles-changed', 'circle-in-session', 'unavailable', 'name-answer-missing'])

const dayMs = 24 * 60 * 60 * 1000

/** Last step before closing: what happens, the password, and one button. */
export function ClosureConfirmPage({ kind }: { kind: ClosureKind }) {
  const { t, pick } = useLocale()
  const queryClient = useQueryClient()
  const { choices } = useClosureContext()
  const { data: status, isPending, isError, refetch } = useQuery(closureStatusQuery)
  const [password, setPassword] = useState('')
  const [keepName, setKeepName] = useState<boolean>()
  const [failure, setFailure] = useState<ClosureProblem | null>(null)
  const form = useRef<HTMLFormElement>(null)

  const close = useMutation({
    mutationFn: closeAccount,
    // After a success the welcome page replaces this one and shows the result.
    onSuccess: (problem) => {
      setFailure(problem)
      if (changesStatus.has(problem)) void queryClient.invalidateQueries({ queryKey: closureStatusQuery.queryKey })
    },
    onError: () => setFailure('unknown-outcome'),
  })

  // Brings the person to what needs their attention.
  useEffect(() => {
    if (!failure || close.isPending) return
    const target = isAboutPassword(failure) ? 'input[name=password]' : failure === 'name-answer-missing' ? 'input[name=keep-name]' : '[data-problem]'
    const element = form.current?.querySelector<HTMLElement>(target)
    element?.focus({ preventScroll: true })
    element?.scrollIntoView({ block: 'center' })
  }, [failure, close.isPending])

  const isDeletion = kind === 'deletion'
  const title = isDeletion ? t('حذف الحساب', 'Delete account') : t('إيقاف الحساب مؤقتًا', 'Deactivate account')
  if (!status) {
    return (
      <>
        <PageHeader title={title} back="/account-closure" />
        {isPending && <Loading />}
        {isError && (
          <Notice tone="problem" action={<Button variant="outlined" onClick={() => void refetch()}>{t('إعادة المحاولة', 'Retry')}</Button>}>
            {t('تعذر تحميل حالة حسابك. تحقق من الاتصال ثم أعد المحاولة.', 'We could not load your account status. Check your connection, then retry.')}
          </Notice>
        )}
      </>
    )
  }

  const ownedCircles = status.owned_circles
  const archived = circlesToArchive(ownedCircles, choices)
  const unsettled = ownedCircles.length - archived.length
  const askKeepName = isDeletion && status.ask_keep_name
  const problem = failure ?? (status.in_live_session ? 'in-live-session' : null)
  const circlesPath = `/account-closure/${kind}/circles`

  const submit = (event: FormEvent) => {
    event.preventDefault()
    if (close.isPending) return
    // A repeated refusal must bring the person back to it as well.
    setFailure(null)
    if (askKeepName && keepName === undefined) return void queueMicrotask(() => setFailure('name-answer-missing'))
    if (!password) return void queueMicrotask(() => setFailure('password-missing'))
    close.mutate({ kind, password, archiveCircleIds: archived.map((circle) => circle.circle_id), keepName: askKeepName ? keepName : undefined })
  }
  return (
    <>
      <PageHeader title={title} back={ownedCircles.length > 0 ? circlesPath : '/account-closure'} />
      <form ref={form} noValidate onSubmit={submit} className="flex flex-col gap-4">
        {isDeletion
          ? <DeletionFacts wroteAboutOthers={askKeepName} keepsName={askKeepName && keepName === true} />
          : <Facts icon={Check} facts={deactivationFacts.map(pick)} />}
        {archived.length > 0 && <Facts title={t('حلقات ستُؤرشف', 'Circles that will be archived')} icon={Archive} facts={archived.map((circle) => <bdi key={circle.circle_id}>{circle.name}</bdi>)} />}
        {askKeepName && (
          <NameQuestion
            answer={keepName}
            isMissing={problem === 'name-answer-missing'}
            isDisabled={close.isPending}
            onAnswer={(answer) => {
              setKeepName(answer)
              if (failure === 'name-answer-missing') setFailure(null)
            }}
          />
        )}
        {problem && !isAboutPassword(problem) && problem !== 'name-answer-missing' && <div data-problem tabIndex={-1}><Notice tone="problem">{pick(closureProblemTexts[problem])}</Notice></div>}
        {/* Circles without a decision: after a reload, or because the server's list changed. */}
        {(unsettled > 0 || problem === 'circles-changed' || problem === 'circle-in-session') && ownedCircles.length > 0 && (
          <div className="flex flex-wrap items-center gap-3">
            {unsettled > 0 && <p>{t(`بقيت حلقات لم يُحسم أمرها: ${unsettled}`, `Circles still to settle: ${unsettled}`)}</p>}
            <LinkButton variant="outlined" to={circlesPath}>{t('مراجعة الحلقات', 'Review circles')}</LinkButton>
          </div>
        )}
        <Card className="flex flex-col gap-5 p-5">
          <PasswordField
            autoComplete="current-password"
            value={password}
            onChange={(event) => setPassword(event.target.value)}
            disabled={close.isPending}
            hint={t('نطلبها للتأكد من أنك صاحب الحساب.', 'We ask for it to make sure this is your account.')}
            error={problem && isAboutPassword(problem) ? pick(closureProblemTexts[problem]) : null}
          />
          <Button type="submit" variant={isDeletion ? 'danger' : 'filled'} busy={close.isPending} disabled={unsettled > 0} className="sm:self-start sm:px-8">
            {isDeletion ? t('حذف الحساب', 'Delete account') : t('إيقاف الحساب', 'Deactivate account')}
          </Button>
        </Card>
      </form>
    </>
  )
}

const deactivationFacts: Text[] = [
  ['ستخرج من حسابك على كل الأجهزة.', 'You are signed out on every device.'],
  ['لن تظهر في قوائم الأعضاء ولا في البحث.', 'You do not appear in member lists or search.'],
  ['لن تصلك إشعارات.', 'You get no notifications.'],
  ['لن يُمحى شيء من بياناتك.', 'None of your data is erased.'],
  ['تعود في أي وقت بتسجيل الدخول.', 'Come back at any time by signing in.'],
]

function DeletionFacts({ wroteAboutOthers, keepsName }: { wroteAboutOthers: boolean; keepsName: boolean }) {
  const { t, language } = useLocale()
  // An estimate: the server sends the exact date after closing.
  const [eraseAfter] = useState(() => new Date(Date.now() + 30 * dayMs))
  const date = fullDate(eraseAfter, language)
  const teacherNotes = t('ملاحظات المعلمين عنك', "Teachers' notes about you")
  const erased = [
    keepsName
      ? t('بريدك وهاتفك وبقية ملفك الشخصي', 'Your email, phone, and the rest of your profile')
      : t('اسمك وبريدك وهاتفك وبقية ملفك الشخصي', 'Your name, email, phone, and the rest of your profile'),
    t('نصوص رسائلك وملفاتك ورسائلك الصوتية', 'The text of your messages, your files, and your voice notes'),
    t('أسباب أعذارك وإشعاراتك', 'Your excuse reasons and notifications'),
    ...(keepsName ? [] : [teacherNotes]),
  ]
  const kept = [
    keepsName
      ? t('سجلات التلاوة والتقييم والحضور، ومعها اسمك', 'Recitation, grade, and attendance records, with your name')
      : t('سجلات التلاوة والتقييم والحضور، دون اسمك، حتى تبقى سجلات الحلقة صحيحة', "Recitation, grade, and attendance records, without your name, so that the circle's records stay correct"),
    ...(wroteAboutOthers ? [t('ما كتبته لطلابك من تقييمات وملاحظات، لأنه جزء من سجلهم', 'Grades and notes you wrote for your students, because they are part of their record')] : []),
    ...(keepsName ? [teacherNotes] : []),
    // A report stays for staff after its reporter is erased (OQ-077).
    t('بلاغاتك عن غيرك، دون اسمك أو ملاحظتك، حتى يكمل الفريق مراجعتها', 'Reports you made, without your name or note, so that staff can finish reviewing them'),
  ]
  return (
    <>
      <div className="flex items-start gap-3 rounded-xl bg-soft p-4 text-on-soft">
        <CalendarDays className="mt-1 size-5 shrink-0" aria-hidden />
        <p>
          {t(
            `إذا أكدت اليوم، يُغلق حسابك الآن وتُمحى بياناتك الشخصية بعد ${date}. يمكنك التراجع قبل ذلك بتسجيل الدخول.`,
            `If you confirm today, your account closes now and your personal data is erased after ${date}. You can change your mind before then by signing in.`,
          )}
        </p>
      </div>
      <div className="grid gap-4 md:grid-cols-2">
        <Facts title={t('ما سيُمحى', 'What is erased')} icon={X} facts={erased} />
        <Facts title={t('ما سيبقى', 'What is kept')} icon={Check} facts={kept} />
      </div>
    </>
  )
}

/** A list of facts, read again when an answer changes it. */
function Facts({ title, icon: Icon, facts }: { title?: string; icon: LucideIcon; facts: ReactNode[] }) {
  return (
    <Card className="flex flex-col gap-3 p-5" aria-live="polite">
      {title && <h2 className="text-lg font-semibold">{title}</h2>}
      <ul className="flex flex-col gap-3">
        {facts.map((fact, index) => <li key={index} className="flex items-start gap-3"><Icon className="mt-1 size-5 shrink-0 text-muted" aria-hidden /><span>{fact}</span></li>)}
      </ul>
    </Card>
  )
}

interface NameQuestionProps {
  answer: boolean | undefined
  isMissing: boolean
  isDisabled: boolean
  onAnswer: (keepName: boolean) => void
}

/** Whether the person's name may stay on their students' records. No answer is selected or recommended (FR-054). */
function NameQuestion({ answer, isMissing, isDisabled, onAnswer }: NameQuestionProps) {
  const { t, pick } = useLocale()
  const name = useUser().display_name ?? ''
  const option = (value: boolean, label: string) => (
    <label className="flex min-h-12 items-center gap-3">
      <input type="radio" name="keep-name" className="size-5 shrink-0 accent-primary" checked={answer === value} disabled={isDisabled} onChange={() => onAnswer(value)} aria-describedby={isMissing ? 'keep-name-missing' : undefined} />
      <span>{label}</span>
    </label>
  )
  return (
    <Card className={isMissing ? 'border-danger! p-5' : 'p-5'}>
      <fieldset className="flex flex-col gap-2">
        <legend className="mb-2 text-lg font-semibold">{t('هل يبقى اسمك على سجلات طلابك؟', "May your name stay on your students' records?")}</legend>
        <p>
          {t(
            'اسم من علّم وقيّم جزء من إسناد الطالب. القرار لك، ويمكنك حذف حسابك في الحالتين.',
            "The name of the person who taught and graded is part of a student's isnad. It is your decision, and you can delete your account either way.",
          )}
        </p>
        {option(true, t(`نعم، يبقى اسمي: «\u2068${name}\u2069». وتبقى معه ملاحظات المعلمين عني.`, `Yes, keep my name: "\u2068${name}\u2069". Teachers' notes about me stay with it.`))}
        {option(false, t('لا، يُحذف اسمي. ويظهر بدلًا منه «مستخدم محذوف».', 'No, remove my name. "Deleted user" is shown instead.'))}
        <p className="text-muted">
          {t(
            'إذا أبقيته، يمكنك أن تطلب منا إزالته لاحقًا، حتى بعد محو حسابك، بالبريد الإلكتروني أو من صفحة حذف الحساب على الويب.',
            'If you keep it, you can ask us to remove it later, even after your account is erased, by email or through the web deletion page.',
          )}
        </p>
        {isMissing && <p id="keep-name-missing" role="alert" className="text-danger">{pick(closureProblemTexts['name-answer-missing'])}</p>}
      </fieldset>
    </Card>
  )
}
