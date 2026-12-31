/**
 * The Arabic noun form after a count, decided by its last two digits: `few`
 * for 3 to 10, `many` for 11 to 99, `other` after round hundreds. Zero, one
 * and two have their own words, so callers name them first.
 */
export function arabicCounted(count: number, forms: { few: string; many: string; other: string }) {
  const rest = count % 100
  if (rest >= 3 && rest <= 10) return forms.few
  return rest >= 11 ? forms.many : forms.other
}
