import { expect, it } from 'vitest'
import { ApiError } from '@/api/errors'
import { newRetryKey } from './useRetryKey'

it('keeps the key of equal content until the server refuses it', () => {
  const keyFor = newRetryKey()
  const first = keyFor({ name: 'Fajr' })
  for (const status of [0, 429, 503]) keyFor.failed(new ApiError(status, null))
  expect(keyFor({ name: 'Fajr' })).toBe(first)

  keyFor.failed(new ApiError(409, null))
  expect(keyFor({ name: 'Fajr' })).not.toBe(first)
})

it('gives other content its own key', () => {
  const keyFor = newRetryKey()
  expect(keyFor({ name: 'Fajr' })).not.toBe(keyFor({ name: 'Asr' }))
})
