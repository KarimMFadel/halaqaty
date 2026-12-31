import { useQuery } from '@tanstack/react-query'
import { ArrowRight } from 'lucide-react'
import { Link, useLocation, useNavigate, useParams } from 'react-router'
import { NotFoundPage } from '@/app/FallbackPages'
import { useAuth } from '@/auth/store'
import { useLocale } from '@/i18n/locale'
import { Loading, LoadError } from '@/ui'
import './account.css'
import { legalTexts, loadLegalText, type Block, type Span } from './legalText'
import { VisitorHeader } from './VisitorHeader'

const plainText = (spans: Span[]) => spans.map((span) => span.text).join('')
const sectionId = (index: number) => `section-${index}`

/** One legal text in the person's language. It opens in every sign-in state (FR-070). */
export function LegalTextPage() {
  const { t, pick, language } = useLocale()
  const params = useParams()
  const text = legalTexts.find(({ name }) => name === params.text)
  const isVisitor = useAuth((auth) => auth.user === null)
  const isStarting = useAuth((auth) => auth.status === 'starting')
  const { key } = useLocation()
  const navigate = useNavigate()
  const { data: blocks, error, refetch } = useQuery({
    queryKey: ['account', 'legal', text?.name, language],
    queryFn: () => loadLegalText(text!.name, language),
    // Settling a visitor's sign-in clears the query cache, which would drop a load already running.
    enabled: text !== undefined && !isStarting,
    staleTime: Infinity,
  })
  if (!text) return <NotFoundPage />
  const other = legalTexts.find(({ name }) => name !== text.name)!
  // A page opened in its own tab has nothing to go back to.
  const canGoBack = key !== 'default'
  return (
    <div className="min-h-dvh">
      <div className="court px-4 pb-8 sm:px-8">
        <div className="mx-auto max-w-5xl">
          <VisitorHeader canChooseLanguage={isVisitor} />
          <div className="mt-4 flex items-center gap-2">
            {canGoBack && (
              <button type="button" onClick={() => void navigate(-1)} aria-label={t('رجوع', 'Back')} title={t('رجوع', 'Back')} className="-ms-3 grid size-12 shrink-0 place-items-center rounded-xl hover:bg-white/10">
                <ArrowRight className="flip size-5" aria-hidden />
              </button>
            )}
            <h1 className="text-3xl font-bold sm:text-4xl">{pick(text.title)}</h1>
          </div>
        </div>
      </div>
      <div className="mx-auto max-w-5xl px-4 py-8 sm:px-8 lg:grid lg:grid-cols-[16rem_minmax(0,1fr)] lg:items-start lg:gap-12">
        {error ? <LoadError error={error} onRetry={() => void refetch()} /> : !blocks ? <Loading label={t('جارٍ فتح النص...', 'Opening the text...')} /> : (
          <>
            <Contents blocks={blocks} />
            <main className="max-w-[46rem] text-lg">
              {blocks.map((block, index) => <LegalBlock key={index} block={block} id={sectionId(index)} />)}
              <p className="mt-10 border-t border-line pt-4">
                <Link to={`/legal/${other.name}`} className="inline-flex min-h-12 items-center font-semibold text-primary hover:underline">{pick(other.title)}</Link>
              </p>
            </main>
          </>
        )}
      </div>
    </div>
  )
}

/** The sections: always open beside the text, or a closed list above it on a narrow screen. */
function Contents({ blocks }: { blocks: Block[] }) {
  const { t } = useLocale()
  const title = t('محتويات الصفحة', 'On this page')
  const links = (
    <ol className="flex flex-col">
      {blocks.map((block, index) => block.kind === 'heading' && (
        <li key={index}><a href={`#${sectionId(index)}`} className="flex min-h-12 items-center rounded-lg px-3 py-1 text-muted hover:bg-soft hover:text-on-soft lg:min-h-10">{plainText(block.spans)}</a></li>
      ))}
    </ol>
  )
  return (
    <>
      <details className="mb-6 rounded-xl border border-line bg-surface lg:hidden">
        <summary className="min-h-12 px-4 py-3 font-semibold">{title}</summary>
        <nav aria-label={title} className="px-1 pb-2">{links}</nav>
      </details>
      <nav aria-label={title} className="sticky top-6 hidden max-h-[calc(100dvh-3rem)] overflow-y-auto lg:block">
        <p className="px-3 pb-2 font-semibold">{title}</p>
        {links}
      </nav>
    </>
  )
}

function LegalBlock({ block, id }: { block: Block; id: string }) {
  switch (block.kind) {
    case 'heading':
      return <h2 id={id} className="mt-10 mb-3 scroll-mt-6 text-2xl font-semibold text-title">{plainText(block.spans)}</h2>
    case 'summary':
      return <p className="mb-4 rounded-lg bg-soft px-4 py-3 text-on-soft"><Spans spans={block.spans} /></p>
    case 'paragraph':
      return <p className="my-3"><Spans spans={block.spans} /></p>
    case 'list':
      return <ul className="my-3 list-disc space-y-2 ps-6">{block.items.map((item, index) => <li key={index}><Spans spans={item} /></li>)}</ul>
    case 'table':
      return <LegalTable columns={block.columns} rows={block.rows} />
  }
}

/** On a narrow screen each row becomes a small card, with its column names when there are more than two. */
function LegalTable({ columns, rows }: Omit<Extract<Block, { kind: 'table' }>, 'kind'>) {
  return (
    <table className="my-4 block w-full border-collapse text-base sm:table">
      <thead className="sr-only sm:not-sr-only sm:table-header-group">
        <tr>{columns.map((column, index) => <th key={index} scope="col" className="border-b-2 border-line px-3 py-2 text-start font-semibold"><Spans spans={column} /></th>)}</tr>
      </thead>
      <tbody className="block sm:table-row-group">
        {rows.map((row, index) => (
          <tr key={index} className="block border-b border-line py-3 sm:table-row sm:py-0">
            {row.map((cell, column) => (
              <td key={column} className="block align-top first:font-semibold sm:table-cell sm:px-3 sm:py-3">
                {column > 0 && columns.length > 2 && <span aria-hidden className="text-muted sm:hidden">{plainText(columns[column] ?? [])}: </span>}
                <Spans spans={cell} />
              </td>
            ))}
          </tr>
        ))}
      </tbody>
    </table>
  )
}

function Spans({ spans }: { spans: Span[] }) {
  return spans.map(({ kind, text }, index) => {
    if (kind === 'bold') return <strong key={index}>{text}</strong>
    if (kind === 'privacy') return <Link key={index} to="/legal/privacy" className="font-semibold text-primary underline">{text}</Link>
    if (kind === 'draft') return <mark key={index} className="rounded bg-gold px-1 text-on-gold">{text}</mark>
    return text
  })
}
