import { expect, it } from 'vitest'
import { ApiError, errorText } from './errors'

const answer = (code: string) => new ApiError(503, { error: { code, message: 'raw server text' } })

it('treats a request that took too long as one without an answer, in its own words', () => {
  const late = answer('ERR_REQUEST_TIMEOUT')
  expect(late.status).toBe(0)
  expect(errorText(late)).toEqual(['استغرق الطلب وقتاً أطول من المعتاد. حاول مرة أخرى.', 'This took longer than usual. Please try again.'])
})

it('keeps the status of any other failure', () => {
  expect(answer('ERR_SERVICE_UNAVAILABLE').status).toBe(503)
})
