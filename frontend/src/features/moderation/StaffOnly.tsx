import type { ReactNode } from 'react'
import { useUser } from '@/auth/store'
import { Unavailable } from '@/features/progress/parts'

/** Shows its content to app staff only. The server checks every request again. */
export function StaffOnly({ children }: { children: ReactNode }) {
  return useUser().is_staff ? children : <Unavailable />
}
