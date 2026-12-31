import { apiBase, authHeaders, type Schema } from '@/api/client'
import { ApiError } from '@/api/errors'
import type { Text } from '@/i18n/locale'
import type { Conversation } from './conversation'

export type MediaKind = 'image' | 'file' | 'voice'

const megabyte = 1024 * 1024
const maxBytes: Record<MediaKind, number> = { image: 5 * megabyte, file: 10 * megabyte, voice: 20 * megabyte }
export const maxVoiceSeconds = 300
const maxImageWidth = 2560
/** How long an upload may go without progress or an answer: a slow connection may finish, and a lost one ends. Longer than the server's 60 seconds, so its own answer arrives first. */
const uploadPatience = 70_000

const tooLarge: Record<MediaKind, Text> = {
  image: ['حجم الصورة يتجاوز ٥ ميجابايت', 'Image exceeds 5 MB'],
  file: ['حجم الملف يتجاوز ١٠ ميجابايت', 'File exceeds 10 MB'],
  voice: ['حجم التسجيل يتجاوز ٢٠ ميجابايت', 'Recording exceeds 20 MB'],
}
const unsupported: Text = ['نوع الملف غير مدعوم', 'Unsupported file type']

/** A file that is refused before it is sent. */
export class MediaRefused extends Error {
  constructor(readonly text: Text) {
    super(text[1])
  }
}

/** The kind of a chosen file: a JPEG or PNG image, or a PDF. Nothing else is accepted. */
export function mediaKindOf({ type }: File): 'image' | 'file' {
  if (type === 'image/jpeg' || type === 'image/png') return 'image'
  if (type === 'application/pdf') return 'file'
  throw new MediaRefused(unsupported)
}

/** Makes a large photo smaller, as the app does when a photo is chosen. */
export async function fitImage(file: File): Promise<File> {
  const bitmap = await createImageBitmap(file).catch(() => {
    throw new MediaRefused(unsupported)
  })
  try {
    if (file.size <= maxBytes.image && bitmap.width <= maxImageWidth) return file
    const scale = Math.min(1, maxImageWidth / bitmap.width)
    const canvas = Object.assign(document.createElement('canvas'), { width: Math.round(bitmap.width * scale), height: Math.round(bitmap.height * scale) })
    canvas.getContext('2d')?.drawImage(bitmap, 0, 0, canvas.width, canvas.height)
    const smaller = await new Promise<Blob | null>((done) => canvas.toBlob(done, 'image/jpeg', 0.85))
    return smaller ? new File([smaller], file.name.replace(/\.\w+$/, '') + '.jpg', { type: 'image/jpeg' }) : file
  } finally {
    bitmap.close()
  }
}

interface Upload {
  conversation: Conversation
  kind: MediaKind
  file: File
  /** Required for a voice message. */
  seconds?: number
  onProgress?: (percent: number) => void
  signal?: AbortSignal
}

/** Stores a file for one conversation and returns the ID that a message attaches. */
export async function upload({ conversation, kind, file, seconds, onProgress, signal }: Upload): Promise<string> {
  if (file.size > maxBytes[kind]) throw new MediaRefused(tooLarge[kind])
  const form = new FormData()
  form.append('file', file)
  form.append(conversation.kind === 'circle' ? 'circle_id' : 'dm_peer_id', conversation.id)
  if (seconds !== undefined) form.append('duration_seconds', String(seconds))
  const headers = await authHeaders()
  signal?.throwIfAborted()

  // `fetch` cannot report how much was sent.
  const request = new XMLHttpRequest()
  request.open('POST', `${apiBase}/uploads/${kind}`)
  for (const [name, value] of Object.entries(headers)) request.setRequestHeader(name, value)
  signal?.addEventListener('abort', () => request.abort())
  let timer: ReturnType<typeof setTimeout> | undefined
  await new Promise<void>((done, fail) => {
    const lose = () => fail(new ApiError(0, null))
    const watch = () => {
      clearTimeout(timer)
      timer = setTimeout(() => { lose(); request.abort() }, uploadPatience)
    }
    request.upload.onprogress = ({ loaded, total }) => {
      watch()
      onProgress?.(Math.round((loaded * 100) / total))
    }
    request.onload = () => done()
    request.onerror = lose
    request.onabort = () => fail(new DOMException('', 'AbortError'))
    watch()
    request.send(form)
  }).finally(() => clearTimeout(timer))
  const body = parseJson(request.responseText)
  if (request.status !== 200) throw new ApiError(request.status, body)
  const { upload_id: uploadId } = body as Schema<'UploadResponse'>
  if (!uploadId) throw new ApiError(500, null)
  return uploadId
}

function parseJson(text: string): unknown {
  try {
    return JSON.parse(text)
  } catch {
    return null // A proxy can answer with a page instead of the API's error.
  }
}

/** The words for a file that was not sent, and whether trying again can help. */
export function mediaProblem(error: unknown, kind: MediaKind): { text: Text; canRetry: boolean } {
  if (error instanceof MediaRefused) return { text: error.text, canRetry: false }
  const status = error instanceof ApiError ? error.status : 0
  if (status === 413) return { text: tooLarge[kind], canRetry: false }
  if (status === 415) return { text: unsupported, canRetry: false }
  if (status === 422) return { text: ['تفاصيل الملف غير صالحة', 'Invalid file details'], canRetry: false }
  if (status === 429) return { text: ['محاولات كثيرة؛ حاول لاحقًا', 'Too many attempts; try again later'], canRetry: true }
  if (status === 0 || status >= 500) return { text: ['تعذر الاتصال؛ حاول مجددًا', 'Connection failed; try again'], canRetry: true }
  return { text: ['تعذر إرفاق الوسائط بالرسالة', 'Could not attach the media'], canRetry: false }
}
