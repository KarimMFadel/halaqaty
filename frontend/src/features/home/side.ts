import { useState } from 'react'
import { useUser } from '@/auth/store'
import type { Home } from './queries'

export type Side = 'learning' | 'circles'

/** Kept in this browser for each account, also after sign-out: it says nothing private. */
const storageKey = (userId: string) => `halaqaty_home_side:${userId}`

/** The side to show. Only a person with both roles has a choice, which starts at their circles. */
export function useSide(home: Home | undefined) {
  const { id } = useUser()
  const [chosen, setChosen] = useState<Side>(() => (localStorage.getItem(storageKey(id)) === 'learning' ? 'learning' : 'circles'))
  const hasBoth = Boolean(home?.learning && home.circles)
  const choose = (side: Side) => {
    localStorage.setItem(storageKey(id), side)
    setChosen(side)
  }
  return { side: hasBoth ? chosen : home?.learning ? 'learning' : home?.circles ? 'circles' : null, hasBoth, choose } as const
}
