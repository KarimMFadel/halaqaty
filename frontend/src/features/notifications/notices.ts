import { Archive, ArchiveRestore, Bell, BookOpen, CalendarClock, CircleCheck, FileCheck2, FileClock, Flag, Hourglass, KeyRound, MailOpen, MessageCircle, MessagesSquare, Radio, Star, TriangleAlert, UserCheck, UserPlus, type LucideIcon } from 'lucide-react'
import type { Text } from '@/i18n/locale'
import type { Notification } from './destination'

export type NotificationType = Notification['type']
interface Notice { icon: LucideIcon; title: Text; body: Text }

/** What each notice says. The server stores its own text in English only. */
const notices: Record<NotificationType, Notice> = {
  session_reminder: {
    icon: CalendarClock,
    title: ['تذكير بجلسة قادمة', 'Upcoming session reminder'],
    body: ['ستبدأ الجلسة قريباً حسب جدول الحلقة.', 'The circle session starts soon per the schedule.'],
  },
  group_message: {
    icon: MessagesSquare,
    title: ['رسالة جديدة في الحلقة', 'New group message'],
    body: ['توجد رسالة جديدة في محادثة الحلقة.', 'A new message arrived in a circle conversation.'],
  },
  private_message: {
    icon: MessageCircle,
    title: ['رسالة خاصة جديدة', 'New private message'],
    body: ['توجد رسالة خاصة جديدة في محادثتك.', 'A new private message arrived in your conversation.'],
  },
  grade_posted: {
    icon: Star,
    title: ['نُشر تقييم تلاوتك', 'Evaluation posted'],
    body: ['أصبح تقييم تلاوتك متاحاً للاطلاع.', 'Your recitation evaluation is now available.'],
  },
  circle_invitation: {
    icon: MailOpen,
    title: ['دعوة إلى حلقة', 'Circle invitation'],
    body: ['وصلتك دعوة للانضمام إلى حلقة.', 'You were invited to join a circle.'],
  },
  queue_next_soon: {
    icon: Hourglass,
    title: ['اقترب دورك في التلاوة', 'Your turn is coming'],
    body: ['أنت التالي في دور التلاوة؛ استعد.', 'You are next in the recitation queue; get ready.'],
  },
  queue_your_turn: {
    icon: BookOpen,
    title: ['جاء دورك في التلاوة', 'Your turn!'],
    body: ['حان وقت تلاوتك الآن.', 'It\'s your turn to recite.'],
  },
  student_joined_circle: {
    icon: UserPlus,
    title: ['انضم عضو جديد إلى حلقتك', 'A member joined your circle'],
    body: ['انضم طالب إلى الحلقة التي تديرها.', 'A student joined the circle you manage.'],
  },
  circle_archived: {
    icon: Archive,
    title: ['أُرشفت الحلقة', 'Circle archived'],
    body: ['أُرشفت إحدى حلقاتك وتوقفت عن النشاط.', 'One of your circles was archived and became inactive.'],
  },
  session_started: {
    icon: Radio,
    title: ['بدأت الجلسة', 'The session started'],
    body: ['بدأت جلسة الحلقة الآن؛ يمكنك الانضمام.', 'The circle session has started; you can join.'],
  },
  session_ended: {
    icon: CircleCheck,
    title: ['انتهت الجلسة', 'The session ended'],
    body: ['انتهت جلسة الحلقة.', 'The circle session has ended.'],
  },
  excuse_requested: {
    icon: FileClock,
    title: ['طلب عذر جديد', 'An excuse was submitted'],
    body: ['يوجد عذر في إحدى حلقاتك يحتاج إلى مراجعة.', 'An excuse in one of your circles needs a review.'],
  },
  excuse_decided: {
    icon: FileCheck2,
    title: ['هناك تحديث على طلب العذر', 'Your excuse request was updated'],
    body: ['افتح الإشعار لمعرفة التفاصيل.', 'Open this to see the details.'],
  },
  ownership_transfer_requested: {
    icon: KeyRound,
    title: ['طلب جديد بخصوص حلقة', 'New circle request'],
    body: ['افتح الإشعار للاطلاع عليه والرد.', 'Open it to read and answer.'],
  },
  ownership_transfer_decided: {
    icon: KeyRound,
    title: ['رد على طلبك', 'Answer to your request'],
    body: ['افتح الإشعار لمعرفة التفاصيل.', 'Open it for details.'],
  },
  circle_join_requested: {
    icon: UserPlus,
    title: ['طلب انضمام جديد', 'New join request'],
    body: ['طلب شخص الانضمام إلى حلقتك. افتح الإشعار للرد.', 'Someone asked to join your circle. Open it to answer.'],
  },
  circle_join_resolved: {
    icon: UserCheck,
    title: ['رد على طلب الانضمام', 'Answer to your join request'],
    body: ['افتح الإشعار لمعرفة التفاصيل.', 'Open it for details.'],
  },
  circle_takeover_available: {
    icon: KeyRound,
    title: ['حلقة تحتاج إلى من يتولّاها', 'A circle needs someone in charge'],
    body: ['لم يعد مالكها قادرًا على إدارتها. عندما يصبح توليها متاحًا يظهر زره في صفحة الحلقة.', 'Its owner can no longer manage it. When you can take it over, the circle page shows the button.'],
  },
  circle_reopened: {
    icon: ArchiveRestore,
    title: ['فُتحت الحلقة من جديد', 'Circle open again'],
    body: ['عادت الحلقة إلى العمل.', 'The circle is open again.'],
  },
  report_received: {
    icon: Flag,
    title: ['بلاغ جديد', 'New report'],
    body: ['يوجد بلاغ يحتاج إلى مراجعة.', 'A report needs a review.'],
  },
  account_warning: {
    icon: TriangleAlert,
    title: ['رسالة مهمة بخصوص حسابك', 'Important message about your account'],
    body: ['افتح الإشعار لقراءة التفاصيل.', 'Open it to read the details.'],
  },
}

/** The words of a notice. One from a newer server keeps the text it came with. */
export const noticeOf = ({ type, title, body }: Pick<Notification, 'type' | 'title' | 'body'>): Notice =>
  (notices as Partial<typeof notices>)[type] ?? { icon: Bell, title: [title, title], body: [body, body] }

/** The settings by subject. They name the event instead of announcing it. */
const settingGroups: readonly { title: Text; types: Partial<Record<NotificationType, Text>> }[] = [
  {
    title: ['الجلسات والأعذار', 'Sessions and excuses'],
    types: {
      session_reminder: ['تذكير قبل الجلسة', 'Reminder before a session'],
      session_started: ['بدء الجلسة', 'Session started'],
      session_ended: ['انتهاء الجلسة', 'Session ended'],
      excuse_requested: ['أعذار الطلاب', 'Student excuses'],
      excuse_decided: ['الرد على عذري', 'Answer to my excuse'],
    },
  },
  {
    title: ['تلاوتي', 'My recitation'],
    types: {
      queue_next_soon: ['اقتراب دوري', 'My turn is next'],
      queue_your_turn: ['حان دوري', 'My turn now'],
      grade_posted: ['تقييم تلاوتي', 'My recitation grade'],
    },
  },
  {
    title: ['الحلقات', 'Circles'],
    types: {
      circle_invitation: ['دعوة إلى حلقة', 'Circle invitation'],
      student_joined_circle: ['انضمام طالب إلى حلقتي', 'Student joined my circle'],
      circle_archived: ['أرشفة حلقة', 'Circle archived'],
      circle_join_requested: ['طلبات الانضمام', 'Join requests'],
      circle_join_resolved: ['الرد على طلب انضمامي', 'Answer to my join request'],
      ownership_transfer_requested: ['طلبات نقل ملكية حلقة إليّ', 'Requests to own a circle'],
      ownership_transfer_decided: ['الرد على طلب نقل الملكية', 'Answer to my ownership request'],
      circle_takeover_available: ['حلقة تحتاج إلى من يتولّاها', 'A circle needs someone in charge'],
      circle_reopened: ['إعادة فتح حلقة', 'Circle reopened'],
    },
  },
  {
    title: ['الرسائل', 'Messages'],
    types: {
      private_message: ['الرسائل الخاصة', 'Private messages'],
      group_message: ['رسائل الحلقة', 'Circle messages'],
    },
  },
  {
    title: ['الحساب', 'Account'],
    types: {
      account_warning: ['رسائل مهمة بخصوص حسابي', 'Important messages about my account'],
    },
  },
]

interface Setting { type: NotificationType; label: Text }
/** Only app staff receive these, and always, so the settings that everyone sees leave them out. */
const staffTypes: ReadonlySet<string> = new Set<NotificationType>(['report_received'])

/** The settings the server sent, by subject. Types this version does not know go last under their own name. */
export function groupSettings<Sent extends { type: NotificationType }>(sent: readonly Sent[]): { title: Text; settings: (Setting & { sent: Sent })[] }[] {
  const left = new Map(sent.filter(({ type }) => !staffTypes.has(type)).map((setting) => [setting.type, setting]))
  const groups = settingGroups.map(({ title, types }) => ({
    title,
    settings: (Object.entries(types) as [NotificationType, Text][]).flatMap(([type, label]) => {
      const found = left.get(type)
      left.delete(type)
      return found ? [{ type, label, sent: found }] : []
    }),
  }))
  const others = [...left.values()].map((setting) => ({ type: setting.type, label: [setting.type, setting.type] as Text, sent: setting }))
  return [...groups, { title: ['أخرى', 'Other'] as Text, settings: others }].filter(({ settings }) => settings.length > 0)
}
