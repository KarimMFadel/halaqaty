const letterForms: Record<string, string> = {
  أ: 'ا', إ: 'ا', آ: 'ا', ٱ: 'ا', ة: 'ه', ى: 'ي', ئ: 'ي', ؤ: 'و',
  å: 'a', ã: 'a', ç: 'c', é: 'e', í: 'i', ô: 'o', ü: 'u',
}

const foldLetters = (text: string) =>
  text.toLowerCase()
    .replace(/[٠-٩۰-۹]/g, (digit) => String(digit.charCodeAt(0) & 0xf))
    .replace(/./gu, (letter) => letterForms[letter] ?? letter)

/** What people actually type: one form per letter, ASCII digits, no marks, hamza, spaces or punctuation. */
const searchKey = (text: string) => foldLetters(text).replace(/[^0-9a-zا-غف-ي]/g, '').replace(/^سوره/, '')

/** One spelling of a name in any script, to search or sort it by. */
export const nameKey = (name: string) => foldLetters(name).replace(/[^\p{L}\p{N}]|ـ/gu, '')

/** Whether a query names a Surah by number, Arabic name or transliteration. An empty query matches all. */
export function matchesSurah(query: string, surah: { surah_id: number; name_arabic: string; name_transliterated: string }) {
  if (!query.trim()) return true
  const term = searchKey(query)
  if (!term) return false
  if (/^\d+$/.test(term)) return String(surah.surah_id).includes(term)
  return searchKey(surah.name_arabic).includes(term) || searchKey(surah.name_transliterated).includes(term)
}

export function matchesNumber(query: string, number: number) {
  if (!query.trim()) return true
  const term = searchKey(query)
  return term !== '' && String(number).includes(term)
}

export function matchesName(query: string, name: string) {
  if (!query.trim()) return true
  const term = nameKey(query)
  return term !== '' && nameKey(name).includes(term)
}
