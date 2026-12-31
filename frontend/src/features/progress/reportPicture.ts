import type { Language, Text } from '@/i18n/locale'
import { inPartOrder, type OpenPart } from './assignment'
import { attendanceLabel, progressLabels, rangeInWords, type Recitation } from './labels'
import { endSurahOf, isolated, surahName } from './quran'
import type { SessionStudent } from './sessionSummary'

/** Ready words for the teacher's part of a report. */
export const reportPhrases: readonly Text[] = [
  ['بارك الله في هذا الجهد.', 'May Allah bless this effort.'],
  ['كان الانتباه والتركيز جيدين.', 'Attention and focus were good.'],
  ['نحتاج إلى مزيد من التركيز أثناء التسميع.', 'More focus is needed while reciting.'],
  ['المراجعة اليومية في البيت تساعد على التثبيت.', 'Daily revision at home helps a lot.'],
  ['نرجو المساعدة على الحضور في الموعد.', 'Please help with joining on time.'],
]

/** What a parent receives about one student and one session. It is never stored or sent to the server. */
export interface SessionReport {
  student: SessionStudent
  /** Chosen apart from the site's language. */
  language: Language
  timeZone?: string
  circleName?: string
  startedAt?: string
  /** The next assignment as the student sees it. */
  assignment: OpenPart[]
  phrases: readonly Text[]
  ownWords: string
}

interface Chip { text: string; isGold?: boolean }
interface Row { title: string; detail: string; beside?: Chip; under?: Chip }
interface ReportSection { title: string; beside?: Chip; rows: Row[]; lines: string[] }
export interface ReportContent { name: string; facts: string; sections: ReportSection[]; footer: string }

/** The words of a report, in the order they are drawn. */
export function reportContent(report: SessionReport): ReportContent {
  const { student, language, circleName, startedAt } = report
  const labels = progressLabels(language, report.timeZone)
  const { t, isRtl } = labels
  const status = student.attendance?.status
  const words = [
    ...reportPhrases.filter((phrase) => report.phrases.includes(phrase)).map(labels.pick),
    ...report.ownWords.split('\n').map((line) => line.trim()).filter(Boolean),
  ]
  const sections: ReportSection[] = [
    ...(status ? [{ title: t('الحضور', 'Attendance'), beside: { text: labels.pick(attendanceLabel(status).text), isGold: status === 'late' || status === 'absent' }, rows: [], lines: [] }] : []),
    { title: t('التسميع', 'Recitation'), rows: student.turns.map((turn) => turnRow(turn, labels)), lines: [] },
    {
      title: t('الواجب القادم', 'Next assignment'),
      // The whole part, as the student sees it, not the suggested rest.
      rows: inPartOrder(report.assignment).map(({ part, range }) => ({
        title: labels.recitationType(part),
        detail: rangeInWords({
          surah: surahName(range.surah_id, language), from: range.from_ayah,
          endSurah: endSurahOf(range) === range.surah_id ? null : surahName(endSurahOf(range), language), to: range.to_ayah,
        }, isRtl),
      })),
      lines: [],
    },
    { title: t('كلمة المعلم', "The teacher's word"), rows: [], lines: words },
  ]
  return {
    name: labels.person(student.name),
    facts: [circleName && isolated(circleName), startedAt && labels.weekdayDate(startedAt)].filter(Boolean).join(' · '),
    sections: sections.filter((section) => section.beside || section.rows.length > 0 || section.lines.length > 0),
    footer: t('تطبيق حلقتي', 'Halaqaty app'),
  }
}

function turnRow(turn: Recitation, labels: ReturnType<typeof progressLabels>): Row {
  const { t, isRtl } = labels
  const row = {
    title: labels.recitationType(turn.type),
    detail: rangeInWords({
      surah: t(turn.surah_name_arabic, turn.surah_name_transliterated), from: turn.from_ayah,
      endSurah: turn.to_surah_id ? t(turn.to_surah_name_arabic ?? '', turn.to_surah_name_transliterated ?? '') : null, to: turn.to_ayah,
    }, isRtl),
  }
  if (turn.grade === null) return row
  // A sentence instead of the one word that sounds harsh to a parent.
  if (turn.grade === 'repeat') return { ...row, under: { text: t('يُعاد التسميع بعد مزيد من التثبيت', 'To be recited again after more practice'), isGold: true } }
  return { ...row, beside: { text: labels.grade(turn.grade) } }
}

/** Width of the picture in its own units. It is drawn at twice that. */
const width = 450
const scale = 2
const margin = 16
// A picture for other people looks the same in light and dark, so its colours are its own.
const colors = {
  page: '#f8f6f0', header: '#1b7e3c', onHeader: '#ffffff', card: '#ffffff', line: '#dcd9e0', ink: '#1c1c1e', detail: '#555555',
  note: '#fbf3e7', gold: '#e8c8a0', onGold: '#3f2e1b', soft: '#e3efe6', onSoft: '#0f5627', footer: '#616161',
}

/** Draws downwards and keeps the current height. With `isDrawing` false it only measures. */
class Pen {
  y = 0
  private readonly context: CanvasRenderingContext2D
  private readonly isRtl: boolean
  private readonly isDrawing: boolean

  constructor(context: CanvasRenderingContext2D, isRtl: boolean, isDrawing: boolean) {
    this.context = context
    this.isRtl = isRtl
    this.isDrawing = isDrawing
    context.direction = isRtl ? 'rtl' : 'ltr'
    context.textBaseline = 'middle'
  }

  /** A pen that starts at the top and only measures. */
  measuring() {
    return new Pen(this.context, this.isRtl, false)
  }

  /** The canvas position of a distance from the side where lines start. */
  private at(start: number, size = 0) {
    return this.isRtl ? width - start - size : start
  }

  box(start: number, y: number, size: { width: number; height: number }, style: { fill: string; stroke?: string; radius?: number }) {
    if (!this.isDrawing) return
    const { context } = this
    context.beginPath()
    context.roundRect(this.at(start, size.width), y, size.width, size.height, style.radius ?? 0)
    context.fillStyle = style.fill
    context.fill()
    if (!style.stroke) return
    context.strokeStyle = style.stroke
    context.lineWidth = 1
    context.stroke()
  }

  image(image: HTMLImageElement, start: number, y: number, size: number) {
    if (this.isDrawing) this.context.drawImage(image, this.at(start, size), y, size, size)
  }

  private useFont(size: number, isBold: boolean) {
    this.context.font = `${isBold ? 700 : 400} ${size}px Cairo, sans-serif`
  }

  /** Writes wrapped text from `start` and moves below it. */
  text(text: string, start: number, room: number, style: { size: number; bold?: boolean; color: string; centered?: boolean }) {
    this.useFont(style.size, style.bold ?? false)
    const height = style.size * 1.6
    for (const line of this.wrap(text, room)) {
      if (this.isDrawing) {
        this.context.fillStyle = style.color
        this.context.textAlign = style.centered ? 'center' : 'start'
        this.context.fillText(line, style.centered ? width / 2 : this.at(start), this.y + height / 2)
      }
      this.y += height
    }
  }

  private wrap(text: string, room: number) {
    const lines: string[] = []
    let line = ''
    // A number stays on the line of the word it belongs to.
    for (const word of text.split(/ (?!\d)/).flatMap((part) => this.fit(part, room))) {
      const longer = line ? `${line} ${word}` : word
      if (line && this.context.measureText(longer).width > room) { lines.push(line); line = word } else line = longer
    }
    return [...lines, line]
  }

  /** Splits a word that is wider than a whole line, so nothing is cut. */
  private fit(word: string, room: number) {
    if (this.context.measureText(word).width <= room) return [word]
    const pieces = ['']
    for (const letter of word) {
      const longer = pieces.at(-1) + letter
      if (this.context.measureText(longer).width > room) pieces.push(letter); else pieces[pieces.length - 1] = longer
    }
    return pieces
  }

  chipWidth(text: string) {
    this.useFont(15, true)
    return this.context.measureText(text).width + 28
  }

  chip({ text, isGold }: Chip, start: number, y: number) {
    const chipWidth = this.chipWidth(text)
    this.box(start, y, { width: chipWidth, height: 28 }, { fill: isGold ? colors.gold : colors.soft, radius: 14 })
    if (!this.isDrawing) return
    this.context.fillStyle = isGold ? colors.onGold : colors.onSoft
    this.context.textAlign = 'center'
    this.context.fillText(text, this.at(start, chipWidth) + chipWidth / 2, y + 15)
  }
}

const inner = { start: margin + 16, room: width - 2 * (margin + 16) }

function drawHeader(pen: Pen, content: ReportContent, logo: HTMLImageElement | null) {
  const textStart = 22 + 52 + 14
  const height = headerHeight(pen, content, textStart)
  pen.box(0, 0, { width, height }, { fill: colors.header })
  pen.box(22, (height - 52) / 2, { width: 52, height: 52 }, { fill: colors.onHeader, radius: 14 })
  if (logo) pen.image(logo, 27, (height - 42) / 2, 42)
  pen.y = 16
  writeHeader(pen, content, textStart)
  pen.y = height + margin
}

function writeHeader(pen: Pen, content: ReportContent, start: number) {
  pen.text(content.name, start, width - start - 22, { size: 23, bold: true, color: colors.onHeader })
  if (content.facts) pen.text(content.facts, start, width - start - 22, { size: 15, color: colors.onHeader })
}

function headerHeight(pen: Pen, content: ReportContent, start: number) {
  const measuring = pen.measuring()
  writeHeader(measuring, content, start)
  return Math.max(measuring.y, 52) + 32
}

function drawSection(pen: Pen, section: ReportSection) {
  const measuring = pen.measuring()
  writeSection(measuring, section)
  const isNote = section.lines.length > 0
  pen.box(margin, pen.y, { width: width - 2 * margin, height: measuring.y }, { fill: isNote ? colors.note : colors.card, stroke: isNote ? colors.gold : colors.line, radius: 14 })
  writeSection(pen, section)
  pen.y += 12
}

function writeSection(pen: Pen, { title, beside, rows, lines }: ReportSection) {
  pen.y += 12
  if (beside) pen.chip(beside, inner.start + inner.room - pen.chipWidth(beside.text), pen.y - 1)
  pen.text(title, inner.start, inner.room, { size: 16, bold: true, color: colors.header })
  rows.forEach((row, index) => {
    if (index > 0) pen.box(inner.start, pen.y + 8, { width: inner.room, height: 1 }, { fill: colors.line })
    pen.y += index > 0 ? 17 : 8
    writeRow(pen, row)
  })
  for (const line of lines) pen.text(isolated(line), inner.start, inner.room, { size: 17, color: colors.ink })
  pen.y += 12
}

function writeRow(pen: Pen, { title, detail, beside, under }: Row) {
  const besideWidth = beside ? pen.chipWidth(beside.text) + 12 : 0
  if (beside) pen.chip(beside, inner.start + inner.room - besideWidth + 12, pen.y + 10)
  pen.text(title, inner.start, inner.room - besideWidth, { size: 17, bold: true, color: colors.ink })
  pen.text(detail, inner.start, inner.room - besideWidth, { size: 15, color: colors.detail })
  if (!under) return
  pen.chip(under, inner.start, pen.y + 6)
  pen.y += 34
}

/** Draws the report on a canvas, whose height grows so that nothing is cut. */
export function drawReport(canvas: HTMLCanvasElement, content: ReportContent, options: { isRtl: boolean; logo: HTMLImageElement | null }) {
  const context = canvas.getContext('2d')
  if (!context) return
  const draw = (pen: Pen) => {
    drawHeader(pen, content, options.logo)
    content.sections.forEach((section) => drawSection(pen, section))
    pen.text(content.footer, 0, width, { size: 14, color: colors.footer, centered: true })
    pen.y += 14
  }
  const measuring = new Pen(context, options.isRtl, false)
  draw(measuring)
  canvas.width = width * scale
  canvas.height = Math.ceil(measuring.y) * scale
  context.scale(scale, scale)
  context.fillStyle = colors.page
  context.fillRect(0, 0, width, measuring.y + 1)
  draw(new Pen(context, options.isRtl, true))
}
