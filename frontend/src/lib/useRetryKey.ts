import { useCallback, useRef } from 'react'

/** Gives the idempotency key of a write: the same key while the same content is sent again, a new one otherwise. */
export function useRetryKey() {
  const pending = useRef<{ content: string; key: string } | null>(null)
  return useCallback((write: unknown): string => {
    const content = JSON.stringify(write)
    if (pending.current?.content !== content) pending.current = { content, key: crypto.randomUUID() }
    return pending.current.key
  }, [])
}
