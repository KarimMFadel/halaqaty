import { useState } from 'react'
import { Outlet } from 'react-router'
import '../account.css'
import { VisitorHeader } from '../VisitorHeader'
import type { CircleChoices, ClosureContext } from './closureStatus'

/** The quiet frame of the closing steps. It keeps the owner's choices between them. */
export function ClosureLayout() {
  const [choices, setChoices] = useState<CircleChoices>({})
  const context: ClosureContext = {
    choices,
    choose: (circleId, choice) => setChoices((current) => ({ ...current, [circleId]: choice })),
  }
  return (
    <div className="min-h-dvh">
      <div className="court px-4 sm:px-8"><div className="mx-auto max-w-3xl"><VisitorHeader canChooseLanguage={false} /></div></div>
      <main className="mx-auto max-w-208 px-4 py-8 sm:px-8"><Outlet context={context} /></main>
    </div>
  )
}
