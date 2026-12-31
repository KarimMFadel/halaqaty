import { useEffect } from 'react'
import { api, unwrap } from '@/api/client'
import { useUser } from '@/auth/store'
import { browserTimeZone, unchosenTimeZone } from '@/lib/timeZones'
import { saveProfile } from './profileQuery'

async function saveOwnZone(zone: string) {
  const current = await unwrap(api.GET('/auth/me'))
  // A zone may have been chosen meanwhile, on another device.
  if (current.timezone === unchosenTimeZone) await saveProfile({ timezone: zone })
}

/**
 * Saves this device's time zone once for an account that never chose one, so
 * its quiet hours run on the person's own clock (OQ-062).
 */
export function TimeZoneSaver() {
  const isUnchosen = useUser().timezone === unchosenTimeZone
  useEffect(() => {
    const zone = browserTimeZone()
    if (!isUnchosen || zone === unchosenTimeZone) return
    // Nothing on screen depends on it; the next visit tries again.
    saveOwnZone(zone).catch(() => {})
  }, [isUnchosen])
  return null
}
