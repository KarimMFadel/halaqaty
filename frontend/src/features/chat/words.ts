import { personName } from '@/lib/personName'
import type { Text } from '@/i18n/locale'
import type { Message } from './history'

export const imageText: Text = ['صورة', 'Image']
export const fileText: Text = ['ملف', 'File']
export const voiceText: Text = ['رسالة صوتية', 'Voice message']
export const deletedText: Text = ['الرسالة محذوفة', 'Message deleted']
export const unknownMessageText: Text = ['رسالة لا تعرضها هذه النسخة. أعد تحميل الصفحة.', 'This version cannot show this message. Reload the page.']
export const retryText: Text = ['إعادة المحاولة', 'Retry']

/** The sender's name. Chat says "Member" for anyone the server gives no name for, as the app does. */
export const senderName = (name: string | null | undefined) => personName(name ?? '')

/** One line that stands for a message in a quote or the pinned list. */
export function previewOf({ message_type: type, content, file_name: fileName }: Message): Text {
  if (type === 'image') return imageText
  if (type === 'voice') return voiceText
  if (type === 'file') return fileName ? [fileName, fileName] : fileText
  if (type === 'text') return [content ?? '', content ?? '']
  return unknownMessageText
}

/** `2:05` */
export const minutesAndSeconds = (seconds: number) => `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, '0')}`
