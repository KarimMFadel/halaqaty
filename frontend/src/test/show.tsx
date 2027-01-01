import { QueryClient, QueryClientProvider, type QueryKey } from '@tanstack/react-query'
import { render } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router'
import { LocaleProvider } from '@/i18n/locale'

interface Shown {
  /** What the server already answered, by query key. */
  data?: [QueryKey, unknown][]
  path?: string
  at?: string
}

/** Renders a page in English with the answers it needs, without a server. */
export function show(page: React.ReactNode, { data = [], path = '*', at = '/' }: Shown = {}) {
  const client = new QueryClient({ defaultOptions: { queries: { staleTime: Infinity, retry: false } } })
  for (const [key, value] of data) client.setQueryData(key, value)
  return render(
    <QueryClientProvider client={client}>
      <LocaleProvider><MemoryRouter initialEntries={[at]}><Routes><Route path={path} element={page} /></Routes></MemoryRouter></LocaleProvider>
    </QueryClientProvider>,
  )
}

/** A value that only a newer server knows. */
export const fromNewerServer = 'from_newer_server' as never
