import { useMutation } from '@tanstack/react-query'
import { ExternalLink, FileText, Flag, Heart, Lock, Mic, RefreshCw, Shield, User, type LucideIcon } from 'lucide-react'
import { useState } from 'react'
import { Link } from 'react-router'
import { api, unwrap } from '@/api/client'
import { ApiError } from '@/api/errors'
import { currentTermsVersion, updateUser } from '@/auth/store'
import { useLocale, type Text } from '@/i18n/locale'
import { Button, Card, Checkbox, cx } from '@/ui'
import { GateFrame } from './GateFrame'
import { legalTexts } from './legalText'
import { Notice } from './Notice'

// With the legal texts these words are what `currentTermsVersion` names:
// change them and the version together, on the server and in the app as well (ADR-043).
const points: { icon: LucideIcon; title: Text; body: Text }[] = [
  { icon: User, title: ['السن', 'Age'], body: ['التطبيق لمن عمره 13 سنة فأكثر. ومن هو دون 18 يحتاج موافقة ولي أمره.', "The app is for people aged 13 and over. Anyone under 18 needs their guardian's consent."] },
  { icon: Heart, title: ['احترم من معك', 'Respect the people with you'], body: ['لا إساءة ولا تحرش ولا محتوى فاحشًا ولا رسائل مزعجة ولا انتحال شخصية. ولا تسامح مع ذلك.', 'No abuse, harassment, obscene content, spam or pretending to be someone else. There is no tolerance for it.'] },
  { icon: Mic, title: ['أصوات الناس أمانة', 'Voices are a trust'], body: ['لا تسجل صوت أحد ولا تنشره إلا بإذنه.', "Do not record anyone's voice or share it without their permission."] },
  { icon: Shield, title: ['سلامتك', 'Your safety'], body: ['أبلغ عن أي رسالة أو شخص أو احظره. نراجع كل بلاغ خلال 48 ساعة.', 'Report or block any person, or report a message. We review every report within 48 hours.'] },
  { icon: Flag, title: ['عند المخالفة', 'When a rule is broken'], body: ['نحذف المحتوى، وقد نحذّر المخالف أو نغلق حسابه.', 'We remove the content, and may warn the person or close their account.'] },
  { icon: Lock, title: ['بياناتك', 'Your data'], body: ['لا إعلانات ولا بيع لبياناتك. ويمكنك حذف حسابك متى شئت.', 'No advertising, and we do not sell your data. You can delete your account at any time.'] },
]

/** Shown at sign-up and, once, to accounts that agreed to an earlier version or to none (OQ-078). */
export function TermsPage() {
  const { t, pick } = useLocale()
  const [hasConsent, setConsent] = useState(false)
  const [isConsentMissing, setConsentMissing] = useState(false)
  const accept = useMutation({
    mutationFn: () => unwrap(api.PUT('/auth/me/terms', { body: { version: currentTermsVersion } })),
    // The guard then opens the next step.
    onSuccess: () => updateUser({ terms_version: currentTermsVersion }),
  })
  if (accept.error instanceof ApiError && accept.error.code === 'ERR_TERMS_VERSION_UNKNOWN') return <OutdatedPage />

  return (
    <GateFrame
      title={t('قبل أن تبدأ', 'Before you start')}
      intro={t('حلقتي تطبيق خيري مجاني لتعليم القرآن الكريم في حلقات. هذا أهم ما توافق عليه:', 'Halaqaty is a free, charitable app for learning the Quran in circles. This is the most important part of what you agree to:')}
    >
      <Card className="p-5 sm:p-8">
        <ul className="grid gap-x-10 gap-y-6 sm:grid-cols-2">
          {points.map(({ icon: Icon, title, body }) => (
            <li key={title[1]} className="flex items-start gap-4">
              <span className="grid size-11 shrink-0 place-items-center rounded-xl bg-soft text-on-soft"><Icon className="size-5" aria-hidden /></span>
              <div>
                <h2 className="font-semibold">{pick(title)}</h2>
                <p className="text-muted">{pick(body)}</p>
              </div>
            </li>
          ))}
        </ul>
        <div className="mt-6 flex flex-wrap gap-x-6 border-t border-line pt-3">
          {legalTexts.map(({ name, title }) => (
            <Link key={name} to={`/legal/${name}`} target="_blank" className="inline-flex min-h-12 items-center gap-2 font-semibold text-primary hover:underline">
              <FileText className="size-5" aria-hidden />{pick(title)}<ExternalLink className="size-4" aria-hidden />
            </Link>
          ))}
        </div>
        <Checkbox
          checked={hasConsent}
          disabled={accept.isPending}
          aria-invalid={isConsentMissing || undefined}
          aria-describedby={isConsentMissing ? 'consent-missing' : undefined}
          onChange={(event) => { setConsent(event.target.checked); setConsentMissing(false) }}
          className={cx('mt-3 rounded-xl border p-4', isConsentMissing ? 'border-danger' : 'border-outline')}
          label={t(
            'أوافق على استخدام بياناتي كما في سياسة الخصوصية، ومنها مشاركتي في حلقات القرآن وسجل تلاوتي، وقد يدلان على ديني.',
            'I agree to the use of my data as the privacy policy describes, including my part in Quran circles and my recitation record, which may reveal my religion.',
          )}
        />
        {isConsentMissing && <p id="consent-missing" role="alert" className="mt-2 text-danger">{t('ضع علامة على الموافقة أولًا لتتمكن من المتابعة.', 'Tick your agreement first so you can continue.')}</p>}
        {accept.isError && <div className="mt-4"><Notice tone="problem">{t('تعذر حفظ موافقتك، حاول مرة أخرى', 'Could not save your agreement. Try again.')}</Notice></div>}
        <Button className="mt-6 w-full" busy={accept.isPending} onClick={() => (hasConsent ? accept.mutate() : setConsentMissing(true))}>
          {t('أوافق على الشروط', 'I agree to the terms')}
        </Button>
      </Card>
    </GateFrame>
  )
}

/** The server has newer terms than this copy of the site, which a reload replaces. */
function OutdatedPage() {
  const { t } = useLocale()
  return (
    <GateFrame title={t('أعد تحميل الصفحة للمتابعة', 'Reload the page to continue')}>
      <Card className="flex flex-col gap-4 p-5 sm:p-8">
        <p className="text-lg">
          {t(
            'تغيرت الشروط، وهذه النسخة من الموقع لا تعرض النص الجديد. أعد تحميل الصفحة لتقرأه وتوافق عليه.',
            'The terms have changed, and this version of the site cannot show the new text. Reload the page to read it and agree.',
          )}
        </p>
        <Button icon={RefreshCw} onClick={() => window.location.reload()}>{t('إعادة التحميل', 'Reload')}</Button>
      </Card>
    </GateFrame>
  )
}
