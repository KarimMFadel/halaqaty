import { useQuery } from '@tanstack/react-query'
import { Mic } from 'lucide-react'
import { useState } from 'react'
import { useLocale } from '@/i18n/locale'
import { Button, Dialog, SelectField } from '@/ui'
import { liveSession, useLiveSession } from '../liveSession'

/** Says who hears the live microphone and when it keeps working, before the browser's own question (FR-076). */
export function MicrophoneDisclosure() {
  const { t } = useLocale()
  const { asksDisclosure } = useLiveSession()
  if (!asksDisclosure) return null
  const lines = [
    t('يرسل حلقتي صوتك إلى من معك في الجلسة ليسمعوا تلاوتك.', 'Halaqaty sends your voice to the people in your session so they can hear your recitation.'),
    t('يظل الميكروفون يعمل وأنت في صفحة أو نافذة أخرى، حتى تغلقه أو تخرج أو تنتهي الجلسة.', 'The microphone keeps working while you are on another page or window, until you turn it off, leave, or the session ends.'),
    t('لا يسجل حلقتي الجلسة، ولا يفتح الميكروفون من تلقاء نفسه.', 'Halaqaty does not record the session and never turns the microphone on by itself.'),
  ]
  return (
    <Dialog
      title={t('سيسمعك من في الجلسة', 'People in the session will hear you')}
      onClose={() => void liveSession.answerDisclosure(false)}
      actions={
        <>
          <Button variant="text" onClick={() => void liveSession.answerDisclosure(false)}>{t('ليس الآن', 'Not now')}</Button>
          <Button onClick={() => void liveSession.answerDisclosure(true)}>{t('أوافق وأفتح الميكروفون', 'Agree and turn on microphone')}</Button>
        </>
      }
    >
      <span className="mx-auto grid size-16 place-items-center rounded-full bg-soft text-on-soft"><Mic className="size-8" aria-hidden /></span>
      <ul className="list-disc space-y-2 ps-5">{lines.map((line) => <li key={line}>{line}</li>)}</ul>
    </Dialog>
  )
}

let chosenMicrophone = ''

/** Chooses the microphone. Browsers name the devices only after the microphone was allowed once. */
export function SoundSettings({ onClose }: { onClose: () => void }) {
  const { t } = useLocale()
  const [chosen, setChosen] = useState(chosenMicrophone)
  const [hasFailed, setFailed] = useState(false)
  const { data = [] } = useQuery({ queryKey: ['session', 'microphones'], queryFn: liveSession.microphones, staleTime: 0 })
  const named = data.filter((device) => device.label && device.deviceId !== 'default' && device.deviceId !== 'communications')
  const choose = async (deviceId: string) => {
    const earlier = chosen
    setChosen(deviceId)
    setFailed(false)
    try {
      await liveSession.useMicrophone(deviceId || null)
      chosenMicrophone = deviceId
    } catch {
      setChosen(earlier)
      setFailed(true)
    }
  }
  return (
    <Dialog title={t('إعدادات الصوت', 'Sound settings')} onClose={onClose} actions={<Button onClick={onClose}>{t('تم', 'Done')}</Button>}>
      <SelectField
        label={t('الميكروفون', 'Microphone')}
        value={chosen}
        disabled={named.length === 0}
        onChange={(event) => void choose(event.target.value)}
        hint={named.length === 0 ? t('افتح الميكروفون مرة واحدة لتظهر أسماء الأجهزة هنا.', 'Turn on your microphone once to see the devices here.') : undefined}
        error={hasFailed ? t('تعذر استخدام هذا الميكروفون. اختر غيره.', 'Could not use this microphone. Choose another.') : null}
      >
        <option value="">{t('اختيار المتصفح', "The browser's choice")}</option>
        {named.map((device) => <option key={device.deviceId} value={device.deviceId}>{device.label}</option>)}
      </SelectField>
    </Dialog>
  )
}
