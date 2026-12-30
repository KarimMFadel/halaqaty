import { useLayoutEffect, useRef } from 'react'

const leastHeight = 384

/** Gives an element the height left on the screen below it, so a chat scrolls inside itself and not with the page. */
export function useFillHeight<T extends HTMLElement>() {
  const ref = useRef<T>(null)
  useLayoutEffect(() => {
    const element = ref.current
    const main = element?.closest('main')
    if (!element || !main) return
    const fit = () => {
      const below = [...(main.parentElement?.children ?? [])]
        .filter((sibling) => main.compareDocumentPosition(sibling) & Node.DOCUMENT_POSITION_FOLLOWING)
        .reduce((sum, sibling) => sum + (getComputedStyle(sibling).position === 'fixed' ? 0 : sibling.clientHeight), 0)
      const padding = [main, main.parentElement].reduce((sum, box) => sum + (box ? parseFloat(getComputedStyle(box).paddingBottom) || 0 : 0), 0)
      const top = element.getBoundingClientRect().top + window.scrollY
      const height = `${Math.max(window.innerHeight - top - below - padding, leastHeight)}px`
      if (element.style.height !== height) element.style.height = height
    }
    fit()
    // Something above, such as a notice, or the live room's bar below can come and go.
    const watch = new ResizeObserver(fit)
    for (const box of [main, ...(main.parentElement?.children ?? []), ...(element.parentElement?.children ?? [])]) watch.observe(box)
    window.addEventListener('resize', fit)
    return () => {
      watch.disconnect()
      window.removeEventListener('resize', fit)
    }
  }, [])
  return ref
}
