import { ChevronLeft, Hourglass, Link2, Mail, Plus, Search } from 'lucide-react'
import { Link } from 'react-router'
import type { Schema } from '@/api/client'
import { useHomeTexts } from '../useHomeTexts'

/** What a person without an active circle can do, after the answers that wait. */
export function StartOptions({ start }: { start: Schema<'HomeStart'> }) {
  const { t, count } = useHomeTexts()
  const lines = [
    { icon: Mail, waiting: start.invitations, to: '/my-invitations', text: t(`لديك ${count('invitation', start.invitations)}`, `You have ${count('invitation', start.invitations)}`) },
    { icon: Hourglass, waiting: start.join_requests, to: '/circles', text: t(`${count('joinRequest', start.join_requests)} بانتظار الرد`, `${count('joinRequest', start.join_requests)} waiting for an answer`) },
  ].filter(({ waiting }) => waiting > 0)
  const options = [
    { icon: Search, to: '/circles?tab=discover', title: t('اكتشاف حلقة', 'Discover a circle'), hint: t('ابحث في الحلقات العامة', 'Search public circles') },
    { icon: Link2, to: '/circles/join', title: t('لديّ رابط دعوة', 'I have an invite link'), hint: t('افتح الرابط أو اكتب الرمز', 'Open the link or type the code') },
    { icon: Plus, to: '/circles/new', title: t('إنشاء حلقة', 'Create a circle'), hint: t('إن كنت معلمًا', 'If you teach') },
  ]
  return (
    <div className="flex flex-col gap-2 sm:gap-4">
      {lines.map(({ icon: Icon, to, text }) => (
        <Link key={to} to={to} className="flex min-h-12 items-center gap-2 rounded-[0.875rem] bg-soft px-3.5 py-2 font-bold text-on-soft hover:ring-2 hover:ring-primary hover:ring-inset">
          <Icon className="size-5 shrink-0" aria-hidden />{text}<ChevronLeft className="flip ms-auto size-4 shrink-0" aria-hidden />
        </Link>
      ))}
      <div className="grid gap-2 sm:grid-cols-3 sm:gap-4">
        {options.map(({ icon: Icon, to, title, hint }) => (
          <Link key={to} to={to} className="flex flex-col rounded-[1.125rem] border border-line bg-surface px-3.5 py-3 leading-normal hover:border-primary sm:p-4">
            <span className="mb-2 grid size-11 place-items-center rounded-xl bg-soft text-on-soft"><Icon className="size-5" aria-hidden /></span>
            <strong className="text-[1.0625rem] leading-snug sm:text-xl">{title}</strong>
            <span className="text-sm text-muted">{hint}</span>
          </Link>
        ))}
      </div>
    </div>
  )
}
