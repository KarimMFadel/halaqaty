import { useQuery } from '@tanstack/react-query'
import { useEffect } from 'react'
import { useLocation, useNavigate } from 'react-router'
import { warningsQuery } from './queries'

/** Warnings already shown since the site was loaded. */
const shownIds = new Set<string>()

/** Opens the warnings page by itself, once for each warning the person has not confirmed, but never over a live room. */
export function WarningOpener() {
  const navigate = useNavigate()
  const { pathname } = useLocation()
  // Coming back to the tab reads them again, which finds a warning sent meanwhile.
  const { data } = useQuery(warningsQuery)
  useEffect(() => {
    if (/^\/circles\/[^/]+\/room\//.test(pathname)) return
    const unshown = data?.filter((warning) => warning.acknowledged_at === null && !shownIds.has(warning.id)) ?? []
    if (unshown.length === 0) return
    for (const { id } of unshown) shownIds.add(id)
    if (pathname !== '/warnings') void navigate('/warnings')
  }, [data, pathname, navigate])
  return null
}
