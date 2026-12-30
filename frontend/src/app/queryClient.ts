import { MutationCache, QueryClient } from '@tanstack/react-query'
import { ApiError } from '@/api/errors'
import { onSessionClosed } from '@/auth/store'

export const queryClient: QueryClient = new QueryClient({
  mutationCache: new MutationCache({
    // A refusal may mean that the person's role changed, or that they left, while the page was open.
    onError: (error) => {
      if (error instanceof ApiError && (error.status === 403 || error.status === 404)) void queryClient.invalidateQueries({ queryKey: ['circle'] })
    },
  }),
  defaultOptions: {
    // Offline, a press must fail with its words at once instead of waiting silently.
    mutations: { networkMode: 'always' },
    queries: {
      staleTime: 15_000,
      // Only a lost connection or a busy server is worth asking again.
      retry: (count, error) => count < 2 && error instanceof ApiError && (error.status === 0 || error.status >= 502),
    },
  },
})

// Nothing one person loaded may be shown to the next.
onSessionClosed(() => queryClient.clear())
