/** Where a student's own progress lives. The chosen circle travels in the address, so Back restores it. */
const withCircle = (path: string, circleId?: string) => (circleId ? `${path}?circle_id=${encodeURIComponent(circleId)}` : path)
export const myProgressPath = (circleId?: string) => withCircle('/progress', circleId)
export const mySurahPath = (surahId: number, circleId?: string) => withCircle(`/progress/surahs/${surahId}`, circleId)
export const myRecitationPath = (recitationId: string, circleId?: string) => withCircle(`/progress/recitations/${encodeURIComponent(recitationId)}`, circleId)

export const formerCirclesPath = '/progress/former-circles'
/** The staff pages of a circle. Former staff read them outside the circle, which no longer opens for them. */
export const staffPath = (circleId: string, isFormer: boolean) => (isFormer ? `${formerCirclesPath}/${circleId}` : `/circles/${circleId}/progress`)
