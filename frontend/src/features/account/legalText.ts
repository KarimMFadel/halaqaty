import type { Language, Text } from '@/i18n/locale'

export type LegalName = 'terms' | 'privacy'

export const legalTexts: { name: LegalName; title: Text }[] = [
  { name: 'terms', title: ['الشروط الكاملة', 'Full terms of use'] },
  { name: 'privacy', title: ['سياسة الخصوصية', 'Privacy policy'] },
]

// The app's own files are the only copy (OQ-078).
const files: Record<`${LegalName}_${Language}`, () => Promise<{ default: string }>> = {
  terms_ar: () => import('../../../../mobile/assets/legal/terms_ar.md?raw'),
  terms_en: () => import('../../../../mobile/assets/legal/terms_en.md?raw'),
  privacy_ar: () => import('../../../../mobile/assets/legal/privacy_ar.md?raw'),
  privacy_en: () => import('../../../../mobile/assets/legal/privacy_en.md?raw'),
}

export const loadLegalText = async (name: LegalName, language: Language) => parseLegalText((await files[`${name}_${language}`]()).default)

/** A run of text. `privacy` links to the privacy policy; `draft` is a `{placeholder}` still to be filled (FR-077). */
export interface Span {
  kind: 'plain' | 'bold' | 'privacy' | 'draft'
  text: string
}

export type Block =
  | { kind: 'heading' | 'summary' | 'paragraph'; spans: Span[] }
  | { kind: 'list'; items: Span[][] }
  | { kind: 'table'; columns: Span[][]; rows: Span[][][] }

const inline = /\*\*(.+?)\*\*|\[([^\]]+)\]\([^)]+\)|(\{[a-z_]+\})/g

export function parseSpans(text: string): Span[] {
  const spans: Span[] = []
  let end = 0
  const plainUntil = (index: number) => {
    if (index > end) spans.push({ kind: 'plain', text: text.slice(end, index) })
  }
  for (const match of text.matchAll(inline)) {
    plainUntil(match.index)
    end = match.index + match[0].length
    if (match[1]) spans.push({ kind: 'bold', text: match[1] })
    else if (match[2]) spans.push({ kind: 'privacy', text: match[2] })
    else spans.push({ kind: 'draft', text: match[0] })
  }
  plainUntil(text.length)
  return spans
}

const cells = (line: string) => line.slice(1, -1).split('|').map((cell) => cell.trim())

/** Reads the part of Markdown the texts use: headings, "in short" lines, paragraphs, bullets and tables. The page shows its own title. */
export function parseLegalText(source: string): Block[] {
  const blocks: Block[] = []
  for (const line of source.split('\n').map((raw) => raw.trim())) {
    const last = blocks.at(-1)
    if (line === '' || line.startsWith('# ')) continue
    if (line.startsWith('## ')) {
      blocks.push({ kind: 'heading', spans: parseSpans(line.slice(3)) })
    } else if (line.startsWith('- ')) {
      const item = parseSpans(line.slice(2))
      if (last?.kind === 'list') last.items.push(item)
      else blocks.push({ kind: 'list', items: [item] })
    } else if (line.startsWith('|')) {
      const row = cells(line)
      if (last?.kind !== 'table') blocks.push({ kind: 'table', columns: row.map(parseSpans), rows: [] })
      else if (!row.every((cell) => cell.startsWith('---'))) last.rows.push(row.map(parseSpans))
    } else {
      const isSummary = line.startsWith('**') && last?.kind === 'heading'
      blocks.push({ kind: isSummary ? 'summary' : 'paragraph', spans: parseSpans(line) })
    }
  }
  return blocks
}
