import { render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { expect, it, vi } from 'vitest'
import { arabicCounted } from '@/lib/arabicCount'
import { quranSurahs } from '@/lib/quranSurahs'
import { Button } from './Button'

it('stops a second press while an action is running', async () => {
  const press = vi.fn()
  render(<Button busy onClick={press}>حفظ</Button>)
  await userEvent.click(screen.getByRole('button', { name: 'حفظ' }))
  expect(press).not.toHaveBeenCalled()
})

it('chooses the Arabic noun form by the last two digits', () => {
  const forms = { few: 'آيات', many: 'آية', other: 'آية.' }
  expect([3, 10, 11, 99, 100, 103].map((count) => arabicCounted(count, forms))).toEqual(['آيات', 'آيات', 'آية', 'آية', 'آية.', 'آيات'])
})

it('holds the whole Quran', () => {
  expect(quranSurahs).toHaveLength(114)
  expect(quranSurahs.reduce((sum, surah) => sum + surah.ayahCount, 0)).toBe(6236)
})
