import { render, screen } from '@testing-library/react'
import { createMemoryRouter, RouterProvider } from 'react-router'
import { expect, it, vi } from 'vitest'
import { LocaleProvider } from '@/i18n/locale'
import { CrashPage } from './FallbackPages'

function open(lazy: () => Promise<never>) {
  vi.spyOn(console, 'error').mockImplementation(() => {})
  const router = createMemoryRouter([{ errorElement: <CrashPage />, children: [{ path: '/', lazy }] }])
  render(<LocaleProvider><RouterProvider router={router} /></LocaleProvider>)
}

it.each([
  'Failed to fetch dynamically imported module: https://halaqaty.app/app/assets/HomePage-old.js',
  'error loading dynamically imported module: https://halaqaty.app/app/assets/HomePage-old.js',
  'Importing a module script failed.',
  'Unable to preload CSS for /app/assets/RoomPage-old.css',
])('says that a newer site may be online when the file of a page is gone: %s', async (message) => {
  open(() => Promise.reject(new TypeError(message)))
  expect(await screen.findByText('A newer version of the site may be available')).toBeInTheDocument()
  expect(screen.getByRole('button', { name: 'Reload' })).toBeInTheDocument()
})

it('says nothing about a newer site for any other failure', async () => {
  open(() => Promise.reject(new TypeError('x is undefined')))
  expect(await screen.findByText('This page could not be shown')).toBeInTheDocument()
  expect(screen.getByRole('button', { name: 'Reload' })).toBeInTheDocument()
})
