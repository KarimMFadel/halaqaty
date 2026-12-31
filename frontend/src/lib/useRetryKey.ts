import { useState } from 'react'
import { ApiError } from '@/api/errors'

/** Gives the idempotency key of a write: the same key while the same content is sent again, a new one otherwise. The page that asks for it closes on success, which ends the key. */
export function useRetryKey() {
  return useState(newRetryKey)[0]
}

export function newRetryKey() {
  let pending: { content: string; key: string } | null = null
  const keyFor = (write: unknown): string => {
    const content = JSON.stringify(write)
    if (pending?.content !== content) pending = { content, key: crypto.randomUUID() }
    return pending.key
  }
  return Object.assign(keyFor, {
    /** Ends the action when the server refused its key (409). After any other failure the item may exist. */
    failed(error: unknown) {
      if (error instanceof ApiError && error.status === 409) pending = null
    },
  })
}
