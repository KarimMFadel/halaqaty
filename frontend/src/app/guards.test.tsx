import { render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes, useLocation } from 'react-router'
import { beforeEach, expect, it, vi } from 'vitest'
import type { AuthState } from '@/auth/store'
import { SignedInOnly, VisitorsOnly } from './guards'

const auth = vi.hoisted(() => ({ state: {} as Partial<AuthState> }))
vi.mock('@/auth/store', () => ({
  currentTermsVersion: 'v2',
  useAuth: (select: (state: Partial<AuthState>) => unknown) => select(auth.state),
}))

function Where() {
  return <p>{useLocation().pathname}</p>
}

const site = () => (
  <MemoryRouter initialEntries={['/join/HLQ-ABCD']}>
    <Routes>
      <Route element={<VisitorsOnly />}><Route path="/welcome" element={<Where />} /></Route>
      <Route element={<SignedInOnly />}><Route path="*" element={<Where />} /></Route>
    </Routes>
  </MemoryRouter>
)

const person = { id: 'u1', terms_version: 'v2', birth_year: 1990 } as AuthState['user']

beforeEach(() => {
  auth.state = { status: 'anonymous', user: null, hasSignedOut: false }
})

it('brings a new person back to the invitation after the terms and the profile', () => {
  const { rerender } = render(site())
  expect(screen.getByText('/welcome')).toBeInTheDocument()

  auth.state = { status: 'open', user: { ...person, terms_version: null, birth_year: null } as AuthState['user'] }
  rerender(site())
  expect(screen.getByText('/terms')).toBeInTheDocument()

  auth.state = { status: 'open', user: { ...person, birth_year: null } as AuthState['user'] }
  rerender(site())
  expect(screen.getByText('/complete-profile')).toBeInTheDocument()

  auth.state = { status: 'open', user: person }
  rerender(site())
  expect(screen.getByText('/join/HLQ-ABCD')).toBeInTheDocument()
})

it('does not open the page of the person who signed out for the next one', () => {
  auth.state = { status: 'open', user: person }
  const { rerender } = render(site())
  expect(screen.getByText('/join/HLQ-ABCD')).toBeInTheDocument()

  auth.state = { status: 'anonymous', user: null, hasSignedOut: true }
  rerender(site())
  auth.state = { status: 'open', user: { ...person, id: 'u2' } as AuthState['user'] }
  rerender(site())
  expect(screen.getByText('/home')).toBeInTheDocument()
})
