import { Link, useNavigate } from 'react-router'
import type { ReactNode } from 'react'
import { Menu } from '@/ui'

export interface Destination { id: string; label: string; to: string }

interface OpenOneProps {
  destinations: Destination[]
  /** Names the menu for screen readers. */
  label: string
  className: string
  coversCard?: boolean
  children: ReactNode
}

/** Opens its page, or a small menu to choose from when there are several. */
export function OpenOne({ destinations, label, className, coversCard, children }: OpenOneProps) {
  const navigate = useNavigate()
  const [only, ...others] = destinations
  if (!only) return null
  if (others.length === 0) return <Link to={only.to} className={className}>{children}</Link>
  const items = destinations.map(({ id, label: text, to }) => ({ id, label: text, onSelect: () => void navigate(to) }))
  return <Menu label={label} items={items} trigger={{ className, content: children }} coversCard={coversCard} />
}
