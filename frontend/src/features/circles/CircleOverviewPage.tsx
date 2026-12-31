import { useQuery } from '@tanstack/react-query'
import { CalendarDays, Info, MessagesSquare, Users, type LucideIcon } from 'lucide-react'
import { Link } from 'react-router'
import { unknownText, useLocale } from '@/i18n/locale'
import { Card } from '@/ui'
import { audienceText, languageText, needsApproval, approvalTitle } from './labels'
import { LiveSessionBanner } from './LiveSessionBanner'
import { liveSessionQuery } from './queries'
import { useCircle, useCircleRole } from './useCircle'

export function CircleOverviewPage() {
  const { t, pick } = useLocale()
  const circle = useCircle()
  const { role } = useCircleRole()
  const live = useQuery({ ...liveSessionQuery(circle.id), enabled: !circle.is_archived })
  const facts = [
    [t('السعة القصوى', 'Maximum capacity'), circle.max_capacity],
    [t('نوع الحلقة', 'Circle visibility'), circle.is_private ? t('خاصة', 'Private') : t('عامة', 'Public')],
    [t('الفئة المستهدفة', 'Audience'), pick(audienceText[circle.gender_restriction ?? 'unspecified'])],
    [t('اللغة', 'Language'), pick(languageText(circle.language ?? 'ar'))],
    [t('الانضمام', 'Joining'), needsApproval(circle) ? pick(approvalTitle) : circle.join_policy === 'open' ? t('الانضمام مفتوح', 'Anyone may join') : pick(unknownText)],
  ] as const
  return (
    <div className="flex flex-col gap-6">
      {live.data && <LiveSessionBanner circleId={circle.id} sessionId={live.data.id} />}
      {circle.description && <p className="max-w-prose whitespace-pre-line">{circle.description}</p>}
      <div className="grid gap-3 sm:grid-cols-3">
        <Shortcut to="schedule" icon={CalendarDays} label={t('المواعيد', 'Schedule')} />
        <Shortcut to="chat" icon={MessagesSquare} label={t('المحادثة', 'Chat')} />
        <Shortcut to="members" icon={Users} label={t('الأعضاء', 'Members')} />
      </div>
      <div className="grid items-start gap-6 lg:grid-cols-2">
        <Card>
          <h2 className="mb-2 text-lg font-semibold">{t('تفاصيل الحلقة', 'Circle details')}</h2>
          <dl className="divide-y divide-line">
            {facts.map(([name, fact]) => (
              <div key={name} className="flex flex-wrap justify-between gap-2 py-3"><dt className="text-muted">{name}</dt><dd className="font-semibold">{fact}</dd></div>
            ))}
          </dl>
        </Card>
        {circle.rules && (
          <Card>
            <h2 className="mb-2 text-lg font-semibold">{t('قواعد الحلقة', 'Circle rules')}</h2>
            <p className="break-words whitespace-pre-line">{circle.rules}</p>
          </Card>
        )}
      </div>
      {role === 'student' && !circle.is_archived && (
        <p className="flex items-start gap-2 text-muted"><Info className="mt-1 size-5 shrink-0" aria-hidden />{t('قد يشارك المعلم أو المشرف ملخص جلساتك مع ولي أمرك.', 'Your teacher or supervisor may share a summary of your sessions with your parent.')}</p>
      )}
    </div>
  )
}

export function Shortcut({ to, icon: Icon, label }: { to: string; icon: LucideIcon; label: string }) {
  return (
    <Link to={to} className="flex min-h-16 items-center gap-3 rounded-xl border border-line bg-surface p-3 font-semibold transition-colors hover:border-primary">
      <span className="grid size-10 shrink-0 place-items-center rounded-xl bg-soft text-on-soft"><Icon className="size-5" aria-hidden /></span>
      {label}
    </Link>
  )
}
