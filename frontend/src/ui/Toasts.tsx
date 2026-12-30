import { useSyncExternalStore } from 'react'

interface Toast { id: number; text: string }
let toasts: readonly Toast[] = []
let nextId = 1
const listeners = new Set<() => void>()
const set = (next: readonly Toast[]) => {
  toasts = next
  listeners.forEach((listener) => listener())
}

/** Says that something was done. Failures belong beside the action, not here. */
export function toast(text: string) {
  const id = nextId++
  set([...toasts, { id, text }])
  setTimeout(() => set(toasts.filter((entry) => entry.id !== id)), 5_000)
}

export function Toasts() {
  const shown = useSyncExternalStore((listener) => { listeners.add(listener); return () => void listeners.delete(listener) }, () => toasts)
  return (
    <div role="status" className="pointer-events-none fixed inset-x-0 bottom-20 z-50 flex flex-col items-center gap-2 px-4 lg:bottom-6">
      {shown.map(({ id, text }) => <p key={id} className="rounded-xl bg-ink px-5 py-3 text-canvas shadow-lg">{text}</p>)}
    </div>
  )
}
