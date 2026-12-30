import type { Text } from '@/i18n/locale'
import { speakRequestText } from './labels'
import type { LiveView } from './liveSession'
import { studentTurn } from './turns'

/** What the live session says on other pages, most urgent first: the words of mobile/lib/core/audio/live_room_words.dart. */
export function standingWords(view: LiveView): { title: Text; text: Text | null; isMyTurn: boolean } {
  const words = (title: Text, text: Text | null, isMyTurn = false) => ({ title, text, isMyTurn })
  if (view.status === 'ended') return words(['انتهت الجلسة', 'Session ended'], null)
  if (view.status === 'loading') return words(['جارٍ إعادة الاتصال', 'Reconnecting...'], view.isMicrophoneOn ? open : ['ميكروفونك مغلق.', 'Your microphone is off.'])
  if (view.status === 'error') {
    if (view.problem === 'removed') return words(['تمت إزالتك من الجلسة', 'You were removed from the session'], null)
    if (view.problem === 'elsewhere') return words(['الجلسة مفتوحة في مكان آخر', 'The session is open somewhere else'], null)
    return words(['انقطع الاتصال', 'Connection lost'], ['ارجع إلى الجلسة لتحاول مرة أخرى.', 'Return to the session to try again.'])
  }
  const closed = (text: Text) => (view.isMicrophoneOn ? open : view.isVoiceBusy ? voiceMessage : text)
  if (view.speakRequest) {
    return words(speakRequestText(view.speakRequest.role), closed(['ميكروفونك مغلق. افتحه لتتحدث.', 'Your microphone is off. Turn it on to speak.']))
  }
  const turn = view.isModerator ? null : studentTurn(view.queue?.queue ?? null, view.userId)
  if (turn?.kind === 'reciting') return words(['دورك الآن', 'It is your turn now'], closed(['ميكروفونك مغلق. افتحه لتبدأ التلاوة.', 'Your microphone is off. Turn it on to recite.']), true)
  if (turn?.kind === 'chosen') return words(['استعد، جاء دورك', 'Get ready, it is your turn'], closed(['ميكروفونك مغلق. افتحه عندما تكون جاهزًا.', 'Your microphone is off. Turn it on when you are ready.']), true)
  if (turn?.isNext) return words(['أنت التالي', 'You are next'], closed(['استعد، دورك قريب.', 'Get ready, your turn is coming up.']))
  if (view.isMicrophoneOn) return words(['ميكروفونك مفتوح', 'Your microphone is on'], ['المشاركون في الجلسة يسمعونك.', 'People in the session can hear you.'])
  if (view.notice === 'muted') return words(['تم كتم ميكروفونك', 'Your microphone was muted'], ['يمكنك فتحه مرة أخرى.', 'You can turn it on again.'])
  return words(['أنت في الجلسة', 'You are in the session'], closed(['ميكروفونك مغلق، والاستماع مستمر.', 'Your microphone is off. You can still listen.']))
}

const open: Text = ['ميكروفونك مفتوح.', 'Your microphone is on.']
const voiceMessage: Text = ['الميكروفون مغلق أثناء الرسالة الصوتية.', 'Your microphone is off during the voice message.']
