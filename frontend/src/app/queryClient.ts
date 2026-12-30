import { QueryClient } from '@tanstack/react-query'
import { ApiError } from '@/api/errors'
import { onSessionClosed } from '@/auth/store'

export const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 15_000,
      // Only a lost connection or a busy server is worth asking again.
      retry: (count, error) => count < 2 && error instanceof ApiError && (error.status === 0 || error.status >= 502),
    },
  },
})

// Nothing one person loaded may be shown to the next.
onSessionClosed(() => queryClient.clear())
