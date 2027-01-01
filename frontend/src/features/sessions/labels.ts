import { unknownText, type Text } from '@/i18n/locale'
import { arabicCounted } from '@/lib/arabicCount'
import { currentTurn, hasUnknownTurn, isKnownStage, orderedEntries, type StudentTurn } from './turns'
import type { Participant, QueueEntry, QueueState } from './events'
import type { MicrophoneNotice } from './liveSession'
import type { Grade, RoundType } from './queueStore'
import { personName } from '@/lib/personName'

export const grades: readonly Grade[] = ['excellent', 'good', 'acceptable', 'needs_review', 'repeat']
export const roundTypes: readonly RoundType[] = ['new_memorization', 'revision', 'old_revision', 'test']

export const gradeText: Record<Grade, Text> = {
  excellent: ['ممتاز', 'Excellent'],
  good: ['جيد', 'Good'],
  acceptable: ['مقبول', 'Acceptable'],
  needs_review: ['يحتاج مراجعة', 'Needs review'],
  repeat: ['إعادة', 'Repeat'],
}
export const roundTypeText: Record<RoundType, Text> = {
  new_memorization: ['حفظ جديد', 'New memorization'],
  revision: ['مراجعة قريبة', 'Near revision'],
  old_revision: ['مراجعة بعيدة', 'Far revision'],
  test: ['اختبار', 'Test'],
}
export const entryStatusText: Record<QueueEntry['status'] | 'selected', Text> = {
  reciting: ['يتلو الآن', 'Reciting'],
  waiting: ['بانتظار الدور', 'Waiting'],
  selected: ['جاء الدور', 'Up now'],
  completed: ['تمت التلاوة', 'Completed'],
  skipped: ['تم التخطي', 'Skipped'],
  opted_out: ['معتذر', 'Opted out'],
}

export const microphoneNotices: Record<MicrophoneNotice, Text> = {
  muted: ['تم كتم ميكروفونك. يمكنك فتحه مرة أخرى.', 'Your microphone was muted. You can turn it on again.'],
  openFailed: ['تعذر فتح الميكروفون. حاول مرة أخرى.', 'Could not turn on the microphone. Try again.'],
  noDevice: ['لم نجد ميكروفونًا. وصّل واحدًا أو اختر غيره من إعدادات الصوت.', 'No microphone was found. Connect one, or choose another in sound settings.'],
  denied: ['لم يُسمح باستخدام الميكروفون. ما زال بإمكانك الاستماع.', 'Microphone access was not allowed. You can still listen.'],
  blocked: ['الميكروفون غير مسموح به. اسمح به من إعدادات المتصفح لتتحدث. ما زال بإمكانك الاستماع.', 'Microphone access is blocked. Allow it in your browser settings to speak. You can still listen.'],
  voiceMessage: ['الميكروفون مغلق أثناء الرسالة الصوتية. يمكنك فتحه بعدها.', 'Your microphone is off during the voice message. You can turn it on when it ends.'],
  refusedOffline: ['لم يُفتح ميكروفونك لأن الاتصال انقطع. افتحه بعد عودة الاتصال.', 'Your microphone did not turn on because the connection was lost. Turn it on when you are connected again.'],
  refusedVoiceMessage: ['لم يُفتح ميكروفونك أثناء الرسالة الصوتية. يمكنك فتحه بعدها.', 'Your microphone did not turn on during the voice message. You can turn it on when it ends.'],
}

export const speakRequestText = (role: Participant['role']): Text =>
  role === 'supervisor'
    ? ['المشرف يطلب منك التحدث', 'The supervisor is asking you to speak']
    : role === 'teacher'
      ? ['المعلم يطلب منك التحدث', 'The teacher is asking you to speak']
      : ['مطلوب منك التحدث', 'You are asked to speak']

/** Words with a count, where Arabic has a form of its own for one and two. */
function counted(count: number, arabic: { zero: string; one: string; two: string; few: string; many: string; other?: string }, english: string): Text {
  const special = [arabic.zero, arabic.one, arabic.two][count]
  return [special ?? `${count} ${arabicCounted(count, { ...arabic, other: arabic.other ?? arabic.many })}`, english]
}

export const presentText = (count: number) =>
  counted(count, { zero: 'لا أحد حاضر', one: 'حاضر واحد', two: 'حاضران', few: 'حاضرين', many: 'حاضرًا', other: 'حاضر' }, `${count} present`)

export const participantsText = (count: number) =>
  counted(count, { zero: 'لا مشاركين', one: 'مشارك واحد', two: 'مشاركان', few: 'مشاركين', many: 'مشاركًا' }, count === 1 ? '1 participant' : `${count} participants`)

export const handsRaisedText = (count: number): Text => [
  count === 1 ? 'يد مرفوعة واحدة' : `الأيدي المرفوعة: ${count}`,
  count === 1 ? '1 hand raised' : `${count} hands raised`,
]

export function skipRequestsText(count: number, place: 'grading' | 'inOrder' | 'elsewhere'): Text {
  const [arabic, english] = counted(
    count,
    { zero: '', one: 'طلب اعتذار واحد', two: 'طلبا اعتذار', few: 'طلبات اعتذار', many: 'طلب اعتذار', other: 'طلب اعتذار' },
    count === 1 ? '1 skip request' : `${count} skip requests`,
  )
  const [arabicPlace, englishPlace] = {
    grading: ['بعد حفظ التقييم', 'after you save the grade'],
    inOrder: ['الرد بجوار الاسم', 'answer beside the name'],
    elsewhere: ['الرد في ترتيب التلاوة', 'answer in the recitation order'],
  }[place]
  return [`${arabic}: ${arabicPlace}`, `${english}: ${englishPlace}`]
}

export const studentsBeforeText = (count: number): Text => [
  count === 0 ? 'أنت التالي'
  : count === 1 ? 'قبلك طالب واحد'
  : count === 2 ? 'قبلك طالبان'
  : `قبلك ${count} ${count <= 10 ? 'طلاب' : 'طالبًا'}`,
  count === 0 ? 'You are next' : count === 1 ? '1 student before you' : `${count} students before you`,
]

export const studentsPresentText = (count: number): Text => [
  count === 0 ? 'لا يوجد طلاب حاضرون الآن.'
  : count === 1 ? 'ما زال طالب واحد حاضرًا.'
  : count === 2 ? 'ما زال طالبان حاضرين.'
  : `ما زال ${count} ${count <= 10 ? 'طلاب' : 'طالبًا'} حاضرين.`,
  count === 0 ? 'No students are present now.' : count === 1 ? '1 student is still present.' : `${count} students are still present.`,
]

/** What the student's own card says. The microphone is null while nobody can be told to speak. */
export function studentTurnWords(turn: StudentTurn, isMicrophoneOn: boolean | null): { title: Text; detail: Text | null } {
  const microphone: Text | null =
    isMicrophoneOn === null ? null
    : isMicrophoneOn ? ['ميكروفونك مفتوح. ابدأ التلاوة.', 'Your microphone is on. You can begin.']
    : ['افتح الميكروفون من أسفل الشاشة.', 'Turn on your microphone at the bottom.']
  const inTheCircle: Text = ['أنت في الحلقة الآن', 'You are in the circle']
  switch (turn.kind) {
    case 'noRound':
      return { title: inTheCircle, detail: ['سيظهر دورك هنا عندما يجهّز المعلم الجولة.', 'Your turn appears here when the teacher prepares the round.'] }
    case 'notInRound': return { title: ['لست ضمن هذه الجولة', 'You are not in this round'], detail: null }
    // First in a round that has not started is not "next" yet.
    case 'waiting': return { title: turn.before === 0 && !turn.isNext ? inTheCircle : studentsBeforeText(turn.before), detail: null }
    case 'chosen': return { title: ['استعد، جاء دورك', 'Get ready, it is your turn'], detail: microphone }
    case 'reciting': return { title: ['دورك الآن', 'It is your turn now'], detail: microphone }
    case 'finished': {
      const grade = turn.entry?.grade
      const [arabic, english] = (grade && gradeText[grade]) ?? unknownText
      return { title: ['تمت تلاوتك', 'Your recitation is finished'], detail: grade ? [`التقييم: ${arabic}`, `Grade: ${english}`] : null }
    }
    case 'skipped': return { title: ['تم تخطي دورك', 'Your turn was skipped'], detail: null }
    case 'finishedByTeacher': return { title: ['أنهى المعلم هذه الجولة', 'The teacher finished this round'], detail: null }
    case 'optedOut': return { title: ['قُبل اعتذارك عن الدور', 'Your skip request was accepted'], detail: ['يمكنك متابعة الاستماع.', 'You can keep listening.'] }
    case 'unknown': return { title: ['دورك: غير معروف', 'Your turn: Unknown'], detail: null }
  }
}

export const roundNumberText = (number: number): Text => [`الجولة ${number}`, `Round ${number}`]

/** What the circle says in its centre: a caption, and the name or fact under it. */
export function stageWords(queue: QueueState | null): { caption: Text; headline: Text } {
  if (!queue) return { caption: ['لم تبدأ جولة بعد', 'No round yet'], headline: ['أهلًا بك', 'Welcome'] }
  const round = roundNumberText(queue.round_number)
  if (queue.lifecycle === 'prepared') return { caption: round, headline: ['جاهزة', 'Ready'] }
  const current = currentTurn(queue)
  if (current) {
    return { caption: current.status === 'reciting' ? ['يتلو الآن', 'Reciting now'] : entryStatusText.selected, headline: personName(current.student_name) }
  }
  const entries = orderedEntries(queue)
  if (queue.lifecycle === 'active') {
    if (entries.length === 0) return { caption: round, headline: ['بانتظار الطلاب', 'Waiting for students'] }
    const next = entries.find((entry) => entry.status === 'waiting')
    if (next) return { caption: ['التالي', 'Next'], headline: personName(next.student_name) }
  }
  if (!isKnownStage(queue) || (queue.lifecycle === 'active' && hasUnknownTurn(queue))) return { caption: round, headline: unknownText }
  const done = entries.filter((entry) => entry.status === 'completed').length
  return { caption: ['انتهت الجولة', 'Round finished'], headline: [`${done} من ${entries.length}`, `${done} of ${entries.length}`] }
}
