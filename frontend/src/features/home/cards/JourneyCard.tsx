import { BookOpen } from 'lucide-react'
import type { ReactNode } from 'react'
import { cx } from '@/ui'
import { useHomeTexts, type HomeTexts } from '../useHomeTexts'
import { HomeCard } from './HomeCard'
import { quranMapPath } from './progress'

/** Enough of a started Juz' to see. */
const leastShare = 12

/** The 30 Juz' of the person's journey: "recited", never "memorized". It is the only chart that may be empty. */
export function JourneyCard({ juz, children }: { juz: number[]; children?: ReactNode }) {
  const texts = useHomeTexts()
  const { t } = texts
  const isEmpty = juz.every((share) => share === 0)
  const says = isEmpty ? t('أول تلاوة تلوّن أول جزء هنا', "Your first recitation colours your first Juz' here") : summary(juz, texts)
  return (
    <HomeCard icon={BookOpen} title={t('رحلتك في القرآن', 'Your journey')} says={says} to={isEmpty ? undefined : quranMapPath}>
      {!isEmpty && <p className="text-sm text-muted max-sm:hidden">{t('الأجزاء الثلاثون', "The 30 Juz'")}</p>}
      <div
        {...(isEmpty ? { 'aria-hidden': true } : { role: 'img', 'aria-label': inWords(juz, texts) })}
        className="mt-1.5 mb-1 grid grid-cols-[repeat(30,minmax(0,1fr))] gap-0.5 text-center text-xs font-semibold sm:mt-3.5 sm:mb-2 sm:gap-1"
      >
        {juz.map((share, index) => (
          <span
            key={index}
            className={cx('grid h-4 place-items-center overflow-hidden rounded-[3px] border max-sm:text-[0px] sm:h-11 sm:rounded-[5px]', share >= 100 ? 'border-primary bg-primary text-on-primary' : cx('border-outline', share > 0 ? 'text-ink' : 'text-muted'))}
            style={share > 0 && share < 100 ? { background: `linear-gradient(to top, var(--part) ${Math.max(share, leastShare)}%, transparent 0)` } : undefined}
          >
            {index + 1}
          </span>
        ))}
      </div>
      {!isEmpty && children}
    </HomeCard>
  )
}

const numbersOf = (juz: number[], matches: (share: number) => boolean) => juz.flatMap((share, index) => (matches(share) ? [index + 1] : []))

function summary(juz: number[], { t, count }: HomeTexts) {
  const complete = numbersOf(juz, (share) => share >= 100)
  const started = numbersOf(juz, (share) => share > 0 && share < 100).length
  const [only] = complete
  const completeText = complete.length !== 1 ? count('juz', complete.length, true) : only === 30 ? t('جزء عمّ', 'Juz Amma') : t(`الجزء ${only}`, `Juz' ${only}`)
  if (complete.length === 0) return t(`بدأت في ${count('juz', started, true)}`, `${count('juz', started)} started`)
  if (started === 0) return t(`أتممت تلاوة ${completeText}`, `${completeText} complete`)
  return t(`أتممت تلاوة ${completeText}، وبدأت في ${count('juz', started, true)}`, `${completeText} complete, ${started} more started`)
}

const inWords = (juz: number[], { t, percent }: HomeTexts) =>
  numbersOf(juz, (share) => share > 0)
    .map((number) => {
      const share = juz[number - 1]!
      return share >= 100 ? t(`الجزء ${number} مكتمل`, `Juz' ${number} complete`) : t(`الجزء ${number} بنسبة ${percent(share)}`, `Juz' ${number} at ${percent(share)}`)
    })
    .join(t('، ', ', '))
