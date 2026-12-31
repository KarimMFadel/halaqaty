import type { ReactNode } from 'react'
import { Logo } from '@/app/Shell'
import './account.css'

/** One message on the green court, for an account that does not open. It has no way on but its own buttons. */
export function NoticePage({ title, children }: { title: string; children: ReactNode }) {
  return (
    <main className="court grid min-h-dvh place-items-center px-4 py-10">
      <div className="flex w-full max-w-xl flex-col gap-4 rounded-3xl bg-surface p-6 text-ink sm:p-10">
        <Logo className="size-20" />
        <h1 role="status" className="text-2xl font-bold text-balance text-title sm:text-3xl">{title}</h1>
        {children}
      </div>
    </main>
  )
}
