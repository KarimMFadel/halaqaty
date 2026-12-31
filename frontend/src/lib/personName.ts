import type { Text } from '@/i18n/locale'

/** The name the server sends for a person who gave no name. */
const serverMemberName = 'Member'
const member: Text = ['عضو', 'Member']
const deletedUser: Text = ['مستخدم محذوف', 'Deleted user']

/** A person's name in words for `pick`. Null is a person erased without a kept name. */
export function personName(name: string | null): Text {
  if (name === null) return deletedUser
  return name === '' || name === serverMemberName ? member : [name, name]
}
