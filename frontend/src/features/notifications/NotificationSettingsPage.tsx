import { useQuery } from '@tanstack/react-query'
import { useState } from 'react'
import type { Schema } from '@/api/client'
import { useLocale } from '@/i18n/locale'
import { timeZoneLabel } from '@/lib/timeZones'
import { Card, Loading, LoadError, PageHeader, TextField } from '@/ui'
import { groupSettings } from './notices'
import { preferencesQuery } from './queries'
import { useSavePreferences } from './useSavePreferences'

type QuietHours = Schema<'NotificationQuietHours'>
type Save = ReturnType<typeof useSavePreferences>['mutate']

/** Which notices reach the person, and when their phone stays silent. */
export function NotificationSettingsPage() {
  const { t, pick } = useLocale()
  const query = useQuery(preferencesQuery)
  const save = useSavePreferences()
  return (
    <>
      <PageHeader title={t('إعدادات الإشعارات', 'Notification settings')} back="/notifications" />
      {save.isError && <p role="alert" className="mb-4 text-danger">{t('تعذّر حفظ الإعدادات. حاول مجدداً.', 'Could not save settings. Please retry.')}</p>}
      {query.isPending && <Loading label={t('جارٍ تحميل الإعدادات...', 'Loading settings...')} />}
      {query.error && !query.data && <LoadError error={query.error} title={t('تعذّر تحميل إعدادات الإشعارات.', 'Could not load notification settings.')} onRetry={() => void query.refetch()} />}
      {query.data && (
        <div className="gap-4 lg:columns-2">
          <QuietHoursCard quietHours={query.data.quiet_hours} onSave={save.mutate} />
          {groupSettings(query.data.types).map(({ title, settings }) => (
            <Card key={title[1]} className="mb-4 break-inside-avoid">
              <h2 className="mb-1 text-lg font-semibold">{pick(title)}</h2>
              <ul className="divide-y divide-line">
                {settings.map(({ type, label, sent }) => (
                  <li key={type}>
                    {sent.configurable
                      ? <Switch label={pick(label)} checked={sent.enabled} onChange={(enabled) => save.mutate({ types: [{ type, enabled }] })} />
                      : <div className="flex min-h-14 items-center justify-between gap-3"><span>{pick(label)}</span><span className="text-sm text-muted">{t('دائمًا', 'Always on')}</span></div>}
                  </li>
                ))}
              </ul>
            </Card>
          ))}
        </div>
      )}
    </>
  )
}

function Switch({ label, checked, onChange }: { label: string; checked: boolean; onChange: (checked: boolean) => void }) {
  return (
    <label className="flex min-h-14 cursor-pointer items-center justify-between gap-3">
      <span>{label}</span>
      <input
        type="checkbox"
        role="switch"
        checked={checked}
        onChange={(event) => onChange(event.target.checked)}
        className="h-7 w-12 shrink-0 cursor-pointer appearance-none rounded-full border-2 border-outline bg-surface-variant p-0.5 transition-colors before:block before:size-5 before:rounded-full before:bg-outline before:transition-transform checked:border-primary checked:bg-primary checked:before:translate-x-5 checked:before:bg-on-primary rtl:checked:before:-translate-x-5 forced-colors:appearance-auto"
      />
    </label>
  )
}

function QuietHoursCard({ quietHours, onSave }: { quietHours: QuietHours; onSave: Save }) {
  const { t, language } = useLocale()
  const { enabled, start_local: start, end_local: end, timezone } = quietHours
  const put = (change: Partial<QuietHours>) => onSave({ quiet_hours: { enabled, start_local: start, end_local: end, ...change } })
  return (
    <Card className="mb-4 break-inside-avoid">
      <h2 className="mb-1 text-lg font-semibold">{t('ساعات الهدوء', 'Quiet hours')}</h2>
      <Switch label={t('إيقاف تنبيهات الهاتف', 'Silence phone alerts')} checked={enabled} onChange={(value) => put({ enabled: value })} />
      <p className="mb-3 text-sm text-muted">{t('لا تصلك تنبيهات على الهاتف في هذه الساعات، وتبقى في قائمة الإشعارات.', 'No phone alerts during these hours. They stay in your notification list.')}</p>
      <div className="grid gap-3 sm:grid-cols-2">
        <ClockField key={`start-${start}`} label={t('البداية', 'Start')} value={start} other={end} onSave={(value) => put({ start_local: value })} />
        <ClockField key={`end-${end}`} label={t('النهاية', 'End')} value={end} other={start} onSave={(value) => put({ end_local: value })} />
      </div>
      <p className="mt-3 text-sm text-muted">{t('المنطقة الزمنية', 'Time zone')}: {timeZoneLabel(timezone, language)}</p>
    </Card>
  )
}

/** Saves when the person leaves the field, because every key press can already be a full time. */
function ClockField({ label, value, other, onSave }: { label: string; value: string; other: string; onSave: (value: string) => void }) {
  const { t } = useLocale()
  const [draft, setDraft] = useState(value)
  const isSame = draft === other
  const finish = () => {
    if (draft === '') setDraft(value)
    else if (draft !== value && !isSame) onSave(draft)
  }
  return (
    <TextField
      type="time"
      label={label}
      value={draft}
      error={isSame ? t('اختر وقتين مختلفين للبداية والنهاية.', 'Choose different start and end times.') : null}
      onChange={(event) => setDraft(event.target.value)}
      onBlur={finish}
    />
  )
}
