import { screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import { show } from '@/test/show'
import { TermsPage } from './TermsPage'

vi.mock('@/api/client', () => ({
  connectSession: () => {},
  api: { PUT: () => Promise.reject(new ApiError(422, { error: { code: 'ERR_TERMS_VERSION_UNKNOWN' } })) },
  unwrap: (call: Promise<unknown>) => call,
}))

it('offers a reload when the server has newer terms than this tab', async () => {
  show(<TermsPage />)
  await userEvent.click(screen.getByRole('checkbox'))
  await userEvent.click(screen.getByRole('button', { name: 'I agree to the terms' }))
  expect(await screen.findByRole('button', { name: 'Reload' })).toBeInTheDocument()
  expect(screen.queryByRole('checkbox')).not.toBeInTheDocument()
})
