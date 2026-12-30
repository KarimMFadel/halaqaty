import type { Text } from '@/i18n/locale'

/** The title the server stores for a session nobody named. */
export const defaultSessionTitle = 'Circle Session'
const defaultTitle: Text = ['جلسة الحلقة', defaultSessionTitle]

/** A session's title for `pick`. A title someone wrote stays as it is. */
export const sessionTitle = (title: string): Text => (title === defaultSessionTitle ? defaultTitle : [title, title])

/** The title to store. An empty one and the default of either language become the server's default. */
export function storedSessionTitle(text: string): string {
  const title = text.trim()
  return title === '' || title === defaultTitle[0] ? defaultSessionTitle : title
}
