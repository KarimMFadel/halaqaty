import '@testing-library/jest-dom/vitest'
import { cleanup } from '@testing-library/react'
import { afterEach } from 'vitest'

afterEach(cleanup)

// jsdom does not lay out pages, so it has nothing to scroll.
Element.prototype.scrollIntoView = () => {}
