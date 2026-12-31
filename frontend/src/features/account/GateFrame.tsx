import type { ReactNode } from 'react'
import { signOut, useAuth } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { Button, LinkButton } from '@/ui'
import './account.css'
import { VisitorHeader } from './VisitorHeader'

/** The frame of a step before the site opens. Signing out and closing the account stay possible. */
export function GateFrame({ title, intro, children }: { title: string; intro?: string; children: ReactNode }) {
  const { t } = useLocale()
  const busy = useAuth((auth) => auth.busy)
  return (
    <div className="min-h-dvh">
      <div className="court px-4 pb-24 sm:px-8">
        <div className="mx-auto max-w-3xl">
          <VisitorHeader canChooseLanguage={false} />
          <h1 className="mt-6 text-3xl font-bold sm:text-4xl">{title}</h1>
          {intro && <p className="court-muted mt-2 max-w-2xl text-lg">{intro}</p>}
        </div>
      </div>
      <main className="mx-auto -mt-14 max-w-208 px-4 pb-10 sm:px-8">
        {children}
        <div className="mt-6 flex flex-wrap justify-center gap-2 border-t border-line pt-4">
          <Button variant="text" busy={busy} onClick={() => void signOut()}>{t('تسجيل الخروج', 'Sign out')}</Button>
          <LinkButton variant="text" to="/account-closure">{t('إيقاف الحساب أو حذفه', 'Deactivate or delete account')}</LinkButton>
        </div>
      </main>
    </div>
  )
}
