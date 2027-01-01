import { Component, createRef, type ReactNode } from 'react'
import { cx } from '@/ui'

interface KeepFocusProps { className: string; children: ReactNode }

/**
 * Keeps the keyboard in its place when new data removes the control it was on: it moves to the
 * nearest one that is left, or else to the page itself. A class, because only a class can look at the page just before a change.
 */
export class KeepFocus extends Component<KeepFocusProps> {
  private readonly root = createRef<HTMLDivElement>()

  /** What the focused control is in, from the inside out. */
  override getSnapshotBeforeUpdate(): Element[] {
    const around: Element[] = []
    const focused = document.activeElement
    if (!this.root.current?.contains(focused)) return around
    for (let element = focused; element && element !== this.root.current.parentElement; element = element.parentElement) around.push(element)
    return around
  }

  override componentDidUpdate(_props: KeepFocusProps, _state: unknown, around: Element[]) {
    if (around.length === 0 || around[0]!.isConnected) return
    for (const element of around) {
      const control = element.isConnected && element.querySelector<HTMLElement>('a[href], button:not(:disabled)')
      if (control) return control.focus({ preventScroll: true })
    }
    this.root.current?.focus({ preventScroll: true })
  }

  override render() {
    return <div ref={this.root} tabIndex={-1} className={cx('outline-none', this.props.className)}>{this.props.children}</div>
  }
}
