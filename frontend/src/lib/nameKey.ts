const letterForms: Record<string, string> = {
  أ: 'ا', إ: 'ا', آ: 'ا', ٱ: 'ا', ة: 'ه', ى: 'ي', ئ: 'ي', ؤ: 'و',
  å: 'a', ã: 'a', ç: 'c', é: 'e', í: 'i', ô: 'o', ü: 'u',
}
const foldedLetters = new RegExp(`[${Object.keys(letterForms).join('')}]`, 'g')

/** One spelling of a name, to search or sort it by: one form per letter, no diacritics, spaces or punctuation. */
export const nameKey = (name: string) =>
  name
    .toLowerCase()
    .replace(foldedLetters, (letter) => letterForms[letter] ?? letter)
    .replace(/[^\p{L}\p{N}]|ـ/gu, '')

/** Whether a name contains the query in any Arabic spelling. An empty query matches every name. */
export function matchesName(query: string, name: string) {
  if (!query.trim()) return true
  const key = nameKey(query)
  return key !== '' && nameKey(name).includes(key)
}
