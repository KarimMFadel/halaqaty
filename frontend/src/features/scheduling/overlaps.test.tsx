import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen, waitFor } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { ApiError } from '@/api/errors'
import { LocaleProvider } from '@/i18n/locale'
import { usePlanSave, type Confirmation } from './overlaps'

vi.mock('./planErrors', () => ({ overlapsOf: (error: unknown) => (error instanceof ApiError && error.status === 409 ? [{ warning_id: 'w1', overlap_starts_at: '2027-01-01T10:00:00Z', overlap_ends_at: '2027-01-01T11:00:00Z' }] : []) }))

it('repeats a confirmed save exactly when its answer was lost', async () => {
  HTMLDialogElement.prototype.showModal = vi.fn()
  HTMLDialogElement.prototype.close = vi.fn()
  const send = vi.fn<(confirmation: Confirmation) => Promise<unknown>>()
    .mockRejectedValueOnce(new ApiError(409, null)).mockRejectedValueOnce(new ApiError(0, null)).mockResolvedValueOnce({})
  const onSaved = vi.fn()
  function Form() {
    const { save, dialog } = usePlanSave({ timeZone: 'UTC', send, onSaved })
    return <><button onClick={save}>save</button>{dialog}</>
  }
  render(<QueryClientProvider client={new QueryClient()}><LocaleProvider><Form /></LocaleProvider></QueryClientProvider>)
  await userEvent.click(screen.getByText('save'))
  await userEvent.click(await screen.findByText(/حفظ رغم ذلك|Save anyway/))
  await waitFor(() => expect(send).toHaveBeenCalledTimes(2))
  await userEvent.click(screen.getByText('save'))
  await waitFor(() => expect(onSaved).toHaveBeenCalled())
  expect(send.mock.calls[2]?.[0]).toEqual({ confirm_overlaps: true, confirmed_warning_ids: ['w1'] })
  expect(send.mock.calls[2]?.[0]).toEqual(send.mock.calls[1]?.[0])
})
