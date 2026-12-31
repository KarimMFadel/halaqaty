import { queryOptions } from '@tanstack/react-query'
import { api, unwrap, type Schema } from '@/api/client'

/** Read again for each visit, because the profile may have changed on another device. */
export const profileQuery = queryOptions({
  queryKey: ['account', 'profile'],
  queryFn: () => unwrap(api.GET('/auth/me')),
  staleTime: 0,
  gcTime: 0,
})

export const saveProfile = (body: Schema<'UpdateProfileRequest'>) => unwrap(api.PUT('/auth/me', { body }))
