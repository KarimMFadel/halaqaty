/** Brings the first refused field of a form into view, once its message is on the page. */
export function focusFirstProblem(form: HTMLFormElement | null) {
  requestAnimationFrame(() => {
    const field = form?.querySelector<HTMLElement>('[aria-invalid=true], [data-invalid]')
    field?.focus()
    field?.scrollIntoView({ block: 'center' })
  })
}
