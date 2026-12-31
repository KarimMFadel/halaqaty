import { useState } from 'react'
import { deleteClosedAccount, signOut, useAuth, type HeldProblem, type StaffClosure } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { clockTime, fullDate } from '@/lib/dates'
import { Button, Card, ConfirmDialog } from '@/ui'
import { Notice } from './Notice'
import { NoticePage } from './NoticePage'

const otherReason: Text = ['سبب آخر', 'Something else']
const reasonTexts: Record<string, Text> = {
  spam: ['رسائل مزعجة', 'Spam'],
  harassment: ['إساءة أو تحرش', 'Abuse or harassment'],
  inappropriate: ['محتوى غير لائق', 'Inappropriate content'],
  impersonation: ['انتحال شخصية', 'Impersonation'],
  sexual_content: ['محتوى جنسي', 'Sexual content'],
  threats: ['تهديد', 'Threats'],
  child_safety: ['إيذاء الأطفال', 'Harm to children'],
  other: otherReason,
}

const problemTexts: Record<HeldProblem, Text> = {
  refused: ['لحماية بياناتك، سجّل الدخول مرة أخرى، ثم اطلب حذفها.', 'To protect your data, sign in again, then ask for its deletion.'],
  'try-again': ['تعذر إكمال الطلب. حاول مرة أخرى.', 'We could not complete this. Try again.'],
  offline: ['لا يوجد اتصال بالإنترنت.', 'There is no internet connection.'],
}

const deletionFacts: Text[] = [
  ['تُمحى بياناتك الشخصية بعد 30 يومًا، ولا يمكن استرجاعها بعد ذلك.', 'Your personal data is erased after 30 days and cannot be restored after that.'],
  ['يبقى الحساب مغلقًا، وما زال بإمكانك الاعتراض قبل المحو.', 'The account stays closed. You can still object before the data is erased.'],
  ['لا يمكنك إلغاء هذا الطلب ما دام الحساب مغلقًا.', 'You cannot cancel this request while the account is closed.'],
  [
    'نحتفظ ببصمة مشفرة من بريدك الإلكتروني لمدة سنة بعد المحو، حتى لا يُستخدم في حساب جديد.',
    'We keep an encoded fingerprint of your email for one year after the erasure, so that it cannot be used for a new account.',
  ],
]

/** Shown after a sign-in that app staff closed: why, how to object, and how to have the data deleted (F-022). */
export function StaffClosurePage() {
  const { t, pick, language } = useLocale()
  const closure = useAuth((auth) => auth.staffClosure)
  // Leaving clears the state just before the next page replaces this one.
  if (!closure) return null
  const leave = <Button variant="outlined" onClick={() => void signOut()} disabled={closure.busy}>{t('تسجيل الخروج', 'Sign out')}</Button>
  // Only the email is remembered, from an account that was erased.
  if (!closure.closed_at) {
    return (
      <NoticePage title={t('هذا البريد الإلكتروني غير متاح', 'This email is not available')}>
        <p className="text-lg">{t('لا يمكن استخدام هذا البريد الإلكتروني لإنشاء حساب جديد.', 'This email cannot be used for a new account.')}</p>
        {leave}
      </NoticePage>
    )
  }
  const closedOn = <p className="text-muted">{t('تاريخ الإغلاق', 'Closed on')}: {fullDate(closure.closed_at, language)}</p>
  return (
    <NoticePage title={t('أغلق مسؤولو التطبيق هذا الحساب', 'App staff closed this account')}>
      {closure.reason ? (
        <Card className="flex flex-col gap-2">
          <h2 className="text-lg font-semibold">{pick(reasonTexts[closure.reason] ?? otherReason)}</h2>
          {closure.explanation && <p dir="auto" className="whitespace-pre-wrap">{closure.explanation}</p>}
          {closedOn}
        </Card>
      ) : closedOn}
      <p>
        {t(
          'إذا كان القرار غير صحيح في رأيك، فيمكنك الاعتراض عليه بمراسلة فريق حلقتي خلال 30 يومًا من تاريخه.',
          'If you think this decision is wrong, you can object by writing to the Halaqaty team within 30 days of its date.',
        )}
      </p>
      <DataDeletion closure={closure} />
      {leave}
    </NoticePage>
  )
}

/** Asks for the deletion, or shows its date once it was asked for. */
function DataDeletion({ closure }: { closure: StaffClosure }) {
  const { t, pick, language } = useLocale()
  const [isAsking, setAsking] = useState(false)
  if (closure.erase_after) {
    const date = fullDate(closure.erase_after, language)
    const time = clockTime(closure.erase_after, language)
    return (
      <Notice tone="done">
        {t(`ستُمحى بياناتك الشخصية بعد ${date}، الساعة ${time}. يبقى الحساب مغلقًا.`, `Your personal data will be erased after ${date} at ${time}. The account stays closed.`)}
      </Notice>
    )
  }
  const label = t('حذف بياناتي', 'Delete my data')
  return (
    <>
      {closure.problem && <Notice tone="problem">{pick(problemTexts[closure.problem])}</Notice>}
      {/* Deletion needs a sign-in from the last few minutes. */}
      {closure.problem === 'refused'
        ? <Button onClick={() => void signOut()}>{t('تسجيل الدخول مرة أخرى', 'Sign in again')}</Button>
        : <Button variant="outlined" className="border-danger! text-danger!" onClick={() => setAsking(true)} busy={closure.busy}>{label}</Button>}
      {isAsking && (
        <ConfirmDialog title={t('حذف بياناتك؟', 'Delete your data?')} confirm={label} danger onClose={() => setAsking(false)} onConfirm={() => { setAsking(false); void deleteClosedAccount() }}>
          <ul className="list-disc space-y-2 ps-5">{deletionFacts.map((fact) => <li key={fact[1]}>{pick(fact)}</li>)}</ul>
        </ConfirmDialog>
      )}
    </>
  )
}
