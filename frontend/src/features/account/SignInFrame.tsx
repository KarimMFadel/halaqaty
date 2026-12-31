import type { ReactNode } from 'react'
import './account.css'
import { CircleArch } from './CircleArch'
import { VisitorHeader } from './VisitorHeader'

/** The frame of sign-in, sign-up and password reset: the form beside the green court. */
export function SignInFrame({ title, subtitle, children }: { title: string; subtitle?: string; children: ReactNode }) {
  return (
    <div className="grid min-h-dvh grid-rows-[auto_1fr] lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)] lg:grid-rows-1">
      <div className="court relative overflow-hidden px-4 sm:px-8 lg:sticky lg:top-0 lg:flex lg:h-dvh lg:flex-col lg:px-12">
        <VisitorHeader />
        <CircleArch className="mx-auto mt-4 hidden min-h-0 w-full max-w-lg flex-1 lg:block" />
      </div>
      <main className="mx-auto w-full max-w-lg self-center px-4 py-8 sm:px-8 lg:py-12">
        <h1 className="text-3xl font-bold text-title">{title}</h1>
        {subtitle && <p className="mt-1 text-lg text-muted">{subtitle}</p>}
        <div className="mt-8">{children}</div>
      </main>
    </div>
  )
}
