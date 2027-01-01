import { fireEvent, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest'
import { arabicCounted } from '@/lib/arabicCount'
import { quranSurahs } from '@/lib/quranSurahs'
import { Button } from './Button'
import { Menu } from './Menu'

it('stops a second press while an action is running', async () => {
  const press = vi.fn()
  render(<Button busy onClick={press}>حفظ</Button>)
  await userEvent.click(screen.getByRole('button', { name: 'حفظ' }))
  expect(press).not.toHaveBeenCalled()
})

it('opens a list from a button of any shape, and keeps apart two people with one name', async () => {
  const choose = vi.fn()
  const warnings = vi.spyOn(console, 'error')
  const person = (id: string) => ({ id, label: 'يوسف', onSelect: () => choose(id) })
  render(<Menu label="الطلاب" items={[person('a'), person('b')]} trigger={{ className: '', content: 'طالبان' }} />)
  const button = screen.getByRole('button', { name: 'طالبان' })
  await userEvent.click(button)
  const items = screen.getAllByRole('menuitem', { name: 'يوسف' })
  expect(items).toHaveLength(2)
  await userEvent.click(items[1]!)
  expect(choose).toHaveBeenCalledExactlyOnceWith('b')
  expect(button).toHaveFocus()
  expect(warnings).not.toHaveBeenCalled()
  warnings.mockRestore()
})

it('closes with Escape and returns to its button', async () => {
  render(<Menu label="الطلاب" items={[{ label: 'يوسف', onSelect: vi.fn() }]} trigger={{ className: '', content: 'طالبان' }} />)
  const button = screen.getByRole('button', { name: 'طالبان' })
  await userEvent.click(button)
  expect(screen.getByRole('menuitem')).toHaveFocus()
  await userEvent.keyboard('{Escape}')
  expect(screen.queryByRole('menu')).toBeNull()
  expect(button).toHaveFocus()
})

describe('an open menu', () => {
  const items = ['أنس', 'ليان', 'هدى'].map((label) => ({ label, onSelect: vi.fn() }))
  const option = (name: string) => screen.getByRole('menuitem', { name })
  const open = async () => {
    const view = render(<><Menu label="الطلاب" items={items} /><button>بعدها</button></>)
    await userEvent.click(screen.getByRole('button', { name: 'الطلاب' }))
    return view
  }

  it('moves with the arrows, around both ends', async () => {
    await open()
    for (const [key, name] of [['ArrowDown', 'ليان'], ['ArrowDown', 'هدى'], ['ArrowDown', 'أنس'], ['ArrowUp', 'هدى'], ['ArrowUp', 'ليان']] as const) {
      await userEvent.keyboard(`{${key}}`)
      expect(option(name)).toHaveFocus()
    }
  })

  it('closes with Tab and with a press outside, but not with a press inside', async () => {
    await open()
    fireEvent.pointerDown(option('أنس'))
    expect(screen.getByRole('menu')).toBeVisible()
    await userEvent.tab()
    expect(screen.queryByRole('menu')).toBeNull()
    await userEvent.click(screen.getByRole('button', { name: 'الطلاب' }))
    fireEvent.pointerDown(screen.getByRole('button', { name: 'بعدها' }))
    expect(screen.queryByRole('menu')).toBeNull()
  })

  it('is scrolled into view when it opens near the bottom of the screen', async () => {
    const scroll = vi.spyOn(Element.prototype, 'scrollIntoView')
    render(<Menu label="الطلاب" items={[{ label: 'أنس', onSelect: () => {} }]} />)
    await userEvent.click(screen.getByRole('button'))
    expect(scroll.mock.contexts).toEqual([screen.getByRole('menu')])
    expect(scroll).toHaveBeenCalledWith({ block: 'nearest' })
    scroll.mockRestore()
  })

  describe('on a screen of 1024', () => {
    let width = 1024
    let sides = { left: 100, right: 400 }
    beforeEach(() => {
      width = 1024
      vi.spyOn(Element.prototype, 'getBoundingClientRect').mockImplementation(() => sides as DOMRect)
      vi.spyOn(document.documentElement, 'clientWidth', 'get').mockImplementation(() => width)
    })
    afterEach(() => void vi.restoreAllMocks())

    it.each([
      ['the left', { left: -40, right: 260 }, '48px'],
      ['the right', { left: 900, right: 1200 }, '-184px'],
      ['neither side', { left: 100, right: 400 }, ''],
    ])('moves back a list that leaves it on %s', async (_, where, moved) => {
      sides = where
      await open()
      expect(screen.getByRole('menu').style.translate).toBe(moved)
    })

    it('is placed again when its names change', async () => {
      sides = { left: 100, right: 400 }
      const view = await open()
      sides = { left: 900, right: 1200 }
      view.rerender(<><Menu label="الطلاب" items={[{ label: 'اسم أطول', onSelect: vi.fn() }]} /><button>بعدها</button></>)
      expect(screen.getByRole('menu').style.translate).toBe('-184px')
      sides = { left: 100, right: 400 }
      view.rerender(<><Menu label="الطلاب" items={items} /><button>بعدها</button></>)
      expect(screen.getByRole('menu').style.translate).toBe('')
    })

    it('closes when the width changes, but not when a keyboard makes the window lower', async () => {
      await open()
      fireEvent(window, new Event('resize'))
      expect(screen.getByRole('menu')).toBeVisible()
      width = 700
      fireEvent(window, new Event('resize'))
      expect(screen.queryByRole('menu')).toBeNull()
      expect(screen.getByRole('button', { name: 'الطلاب' })).toHaveFocus()
    })
  })
})

it('chooses the Arabic noun form by the last two digits', () => {
  const forms = { few: 'آيات', many: 'آية', other: 'آية.' }
  expect([3, 10, 11, 99, 100, 103].map((count) => arabicCounted(count, forms))).toEqual(['آيات', 'آيات', 'آية', 'آية', 'آية.', 'آيات'])
})

it('holds the whole Quran', () => {
  expect(quranSurahs).toHaveLength(114)
  expect(quranSurahs.reduce((sum, surah) => sum + surah.ayahCount, 0)).toBe(6236)
})
