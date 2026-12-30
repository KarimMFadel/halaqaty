import { Download, Share2 } from 'lucide-react'
import { useCallback, useEffect, useMemo, useState } from 'react'
import { useUser } from '@/auth/store'
import type { Language, Text } from '@/i18n/locale'
import { viewerTimeZone } from '@/lib/viewerTimeZone'
import { Button, Checkbox, ConfirmDialog, Dialog, TextArea } from '@/ui'
import type { OpenPart } from './assignment'
import { useProgressLabels } from './labels'
import { Segments } from './parts'
import { drawReport, reportContent, reportPhrases, type ReportContent } from './reportPicture'
import type { SessionStudent } from './sessionSummary'

/** Longest text of one's own that staff can add. */
const maxOwnWords = 300
const fileName = 'halaqaty-report.png'

interface SessionReportDialogProps {
  student: SessionStudent
  assignment: OpenPart[]
  circleName?: string
  startedAt?: string
  /** The picture was handed to the share list or saved. Nobody knows whether it was then sent. */
  onShared: () => void
  onClose: () => void
}

/** Shows staff the picture about one student, lets them add a word, and shares or saves it. What they add is kept nowhere. */
export function SessionReportDialog({ student, assignment, circleName, startedAt, onShared, onClose }: SessionReportDialogProps) {
  const { t, pick, language: siteLanguage } = useProgressLabels()
  const timeZone = viewerTimeZone(useUser().timezone)
  const [language, setLanguage] = useState<Language>(siteLanguage)
  const [phrases, setPhrases] = useState<readonly Text[]>([])
  const [ownWords, setOwnWords] = useState('')
  const [sharedWords, setSharedWords] = useState('')
  const [isLeaving, setLeaving] = useState(false)
  const [canvas, setCanvas] = useState<HTMLCanvasElement | null>(null)
  const { deliver, isBusy, hasFailed, canShare } = useDelivery(canvas)
  const content = useMemo(
    () => reportContent({ student, language, timeZone, circleName, startedAt, assignment, phrases, ownWords }),
    [student, language, timeZone, circleName, startedAt, assignment, phrases, ownWords],
  )
  const words = ownWords.trim()
  const close = () => (words && words !== sharedWords ? setLeaving(true) : onClose())
  const send = async (way: 'share' | 'save') => {
    if (!(await deliver(way))) return
    setSharedWords(words)
    onShared()
  }
  return (
    <Dialog
      title={t('تقرير المتابعة', 'Follow-up report')}
      onClose={close}
      busy={isBusy}
      actions={
        <>
          <Button variant={canShare ? 'outlined' : 'filled'} icon={Download} busy={isBusy} onClick={() => void send('save')}>{t('حفظ الصورة', 'Save picture')}</Button>
          {canShare && <Button icon={Share2} busy={isBusy} onClick={() => void send('share')}>{t('مشاركة', 'Share')}</Button>}
        </>
      }
    >
      <p className="rounded-xl bg-soft px-4 py-3 text-on-soft">
        {t('شارك التقرير مع ولي أمر الطالب فقط. الموقع لا يرسله ولا يحتفظ بنسخة منه.', "Share the report only with the student's parent. The site does not send it or keep a copy of it.")}
      </p>
      <Segments name={t('لغة التقرير', 'Report language')} options={[['ar', 'العربية'], ['en', 'English']]} selected={language} onSelect={setLanguage} />
      <ReportPreview content={content} language={language} onCanvas={setCanvas} />
      <fieldset>
        <legend className="mb-1 font-semibold">{t('كلمة المعلم (اختياري)', "The teacher's word (optional)")}</legend>
        {reportPhrases.map((phrase) => (
          <Checkbox key={phrase[1]} label={pick(phrase)} checked={phrases.includes(phrase)} onChange={(event) => setPhrases(event.target.checked ? [...phrases, phrase] : phrases.filter((other) => other !== phrase))} />
        ))}
      </fieldset>
      <TextArea label={t('كلماتك', 'Your own words')} maxLength={maxOwnWords} value={ownWords} onChange={(event) => setOwnWords(event.target.value)} hint={`${ownWords.length}/${maxOwnWords}`} dir="auto" />
      {hasFailed && <p role="alert" className="text-danger">{t('تعذّر فتح المشاركة. حاول مرة أخرى.', 'Could not open sharing. Try again.')}</p>}
      {isLeaving && (
        <ConfirmDialog title={t('هل تترك ما كتبته؟', 'Discard your words?')} confirm={t('ترك', 'Discard')} onConfirm={onClose} onClose={() => setLeaving(false)}>
          <p>{t('لم تشارك كلماتك بعد، ولن تُحفظ.', 'You have not shared your words yet. They will not be kept.')}</p>
        </ConfirmDialog>
      )}
    </Dialog>
  )
}

/** The picture itself, scaled to the page, with its words for screen readers. */
function ReportPreview({ content, language, onCanvas }: { content: ReportContent; language: Language; onCanvas: (canvas: HTMLCanvasElement | null) => void }) {
  const [canvas, setCanvas] = useState<HTMLCanvasElement | null>(null)
  const [logo, setLogo] = useState<HTMLImageElement | null>(null)
  const attach = useCallback((element: HTMLCanvasElement | null) => { setCanvas(element); onCanvas(element) }, [onCanvas])

  useEffect(() => {
    const image = new Image()
    image.onload = () => setLogo(image)
    image.src = `${import.meta.env.BASE_URL}logo.svg`
    return () => { image.onload = null }
  }, [])

  useEffect(() => {
    if (!canvas) return
    let isCurrent = true
    // A canvas does not ask for a web font by itself.
    const words = JSON.stringify(content)
    void Promise.allSettled([document.fonts.load('400 17px Cairo', words), document.fonts.load('700 17px Cairo', words)]).then(() => {
      if (isCurrent) drawReport(canvas, content, { isRtl: language === 'ar', logo })
    })
    return () => { isCurrent = false }
  }, [canvas, content, language, logo])

  return (
    <div className="mx-auto w-full max-w-md shrink-0 overflow-hidden rounded-2xl border border-line">
      <canvas ref={attach} aria-hidden className="block w-full" />
      <div className="sr-only" lang={language}>
        <p>{content.name}</p>
        <p>{content.facts}</p>
        {content.sections.map((section) => (
          <div key={section.title}>
            <p>{section.title}{section.beside && `: ${section.beside.text}`}</p>
            {section.rows.map((row, index) => <p key={index}>{[row.title, row.detail, row.beside?.text, row.under?.text].filter(Boolean).join(', ')}</p>)}
            {section.lines.map((line, index) => <p key={index}>{line}</p>)}
          </div>
        ))}
      </div>
    </div>
  )
}

const canShareFiles = () => typeof navigator.canShare === 'function' && navigator.canShare({ files: [new File([], fileName, { type: 'image/png' })] })

/** Hands the picture to the device's own share list, or saves it as a file. */
function useDelivery(canvas: HTMLCanvasElement | null) {
  const [isBusy, setBusy] = useState(false)
  const [hasFailed, setFailed] = useState(false)
  const [canShare] = useState(canShareFiles)
  /** Whether the picture left the page. Closing the share list is neither that nor a failure. */
  const deliver = async (way: 'share' | 'save') => {
    setBusy(true)
    setFailed(false)
    try {
      const picture = await new Promise<Blob | null>((resolve) => { if (canvas) canvas.toBlob(resolve, 'image/png'); else resolve(null) })
      if (!picture) throw new Error('The report picture could not be drawn')
      if (way === 'share') await navigator.share({ files: [new File([picture], fileName, { type: 'image/png' })] })
      else save(picture)
      return true
    } catch (error) {
      if ((error as Error).name !== 'AbortError') setFailed(true)
      return false
    } finally {
      setBusy(false)
    }
  }
  return { deliver, isBusy, hasFailed, canShare }
}

function save(picture: Blob) {
  const link = document.createElement('a')
  link.href = URL.createObjectURL(picture)
  link.download = fileName
  link.click()
  setTimeout(() => URL.revokeObjectURL(link.href), 10_000)
}
