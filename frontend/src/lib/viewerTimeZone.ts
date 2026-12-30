import { browserTimeZone, unchosenTimeZone } from './timeZones'

/** The zone to show times in: the profile's, or the browser's until the person chooses one. */
export const viewerTimeZone = (stored: string | null | undefined) =>
  stored && stored !== unchosenTimeZone ? stored : (browserTimeZone() ?? unchosenTimeZone)
