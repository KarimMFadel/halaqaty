import { useMutation, useQueryClient } from '@tanstack/react-query'
import { useRef, useState, type FormEvent } from 'react'
import { ApiError, errorText, fieldErrorText } from '@/api/errors'
import { updateUser, type User } from '@/auth/store'
import { useLocale, type Language, type Text } from '@/i18n/locale'
import { browserTimeZone, unchosenTimeZone } from '@/lib/timeZones'
import { Button, Card, SectionTitle, SelectField, TextArea, TextField } from '@/ui'
import { TimeZoneField } from '@/ui/TimeZoneField'
import { birthDateProblem, isBelowMinimumAge, isoBirthDate, type BirthDateParts } from './birthDate'
import { BirthDateField } from './BirthDateField'
import { CountryField } from './CountryField'
import { focusFirstProblem } from './formFocus'
import { Notice } from './Notice'
import { profileQuery, saveProfile } from './profileQuery'

function fullNameProblem(name: string): Text | null {
  const { length } = name.trim()
  if (length === 0) return ['الاسم الكامل مطلوب', 'Full name is required']
  return length < 2 ? ['الاسم الكامل يجب أن يكون حرفين على الأقل', 'Full name must be at least 2 characters'] : null
}

const isMinimumAgeRefusal = (error: unknown) => error instanceof ApiError && error.code === 'ERR_BELOW_MINIMUM_AGE'

/**
 * The profile form. The first save completes sign-up and needs the date of
 * birth, checked to the day; only its year is kept (OQ-069).
 */
export function ProfileForm({ profile, isCompletion }: { profile: User; isCompletion?: boolean }) {
  const { t, pick } = useLocale()
  const queryClient = useQueryClient()
  const form = useRef<HTMLFormElement>(null)
  const [names, setNames] = useState({ full: profile.full_name ?? '', display: profile.display_name ?? '' })
  const [bio, setBio] = useState(profile.bio ?? '')
  const [phone, setPhone] = useState(profile.phone ?? '')
  const [country, setCountry] = useState(profile.country?.trim().toUpperCase() || null)
  const [birthDate, setBirthDate] = useState<BirthDateParts>({})
  const [chosenZone, setChosenZone] = useState<string | null>(null)
  const [wasTried, setTried] = useState(false)
  const [isTooYoung, setTooYoung] = useState(false)

  const save = useMutation({
    mutationFn: saveProfile,
    onSuccess: (saved) => {
      queryClient.setQueryData(profileQuery.queryKey, saved)
      updateUser(saved)
    },
    onError: () => focusFirstProblem(form.current),
  })

  const savedZone = profile.timezone ?? unchosenTimeZone
  // A person who never chose a zone gets this device's, shown before saving.
  const ownZone = browserTimeZone()
  const suggestedZone = savedZone === unchosenTimeZone && ownZone !== unchosenTimeZone ? ownZone : null

  const problems = {
    full_name: fullNameProblem(names.full),
    country: country ? null : (['الدولة مطلوبة', 'Country is required'] as const),
    birth_date: birthDateProblem(birthDate, { isRequired: !profile.birth_year }),
  }
  const shown = (field: string) => {
    const problem = (wasTried && problems[field as keyof typeof problems]) || fieldErrorText(save.error, field)
    return problem ? pick(problem) : null
  }

  const submit = (event: FormEvent) => {
    event.preventDefault()
    setTried(true)
    setTooYoung(false)
    save.reset()
    if (Object.values(problems).some(Boolean)) return focusFirstProblem(form.current)
    // The same day rule as the server, so the gentle message shows before any
    // request; the server still decides.
    const isoDate = isoBirthDate(birthDate)
    if (isoDate && isBelowMinimumAge(isoDate)) return setTooYoung(true)
    save.mutate({
      full_name: names.full.trim(),
      display_name: names.display.trim(),
      bio: bio.trim(),
      country: country ?? undefined,
      preferred_language: profile.preferred_language,
      timezone: chosenZone ?? suggestedZone ?? undefined,
      phone: phone.trim(),
      birth_date: isoDate,
    })
  }

  const hasFieldErrors = save.error instanceof ApiError && Object.keys(save.error.fields).length > 0
  return (
    <form ref={form} noValidate onSubmit={submit} className="flex flex-col gap-6">
      <Card className="p-5 sm:p-6">
        <SectionTitle>{t('تفاصيل الملف الشخصي', 'Profile details')}</SectionTitle>
        <div className="grid gap-5 sm:grid-cols-2">
          <TextField label={t('الاسم الكامل', 'Full Name')} autoComplete="name" value={names.full} onChange={(event) => setNames({ ...names, full: event.target.value })} error={shown('full_name')} />
          <TextField label={t('الاسم المعروض', 'Display Name')} autoComplete="nickname" value={names.display} onChange={(event) => setNames({ ...names, display: event.target.value })} error={shown('display_name')} />
          <CountryField code={country} onChange={setCountry} error={shown('country')} />
          <TextField label={t('الهاتف', 'Phone')} type="tel" dir="ltr" className="rtl:text-right" autoComplete="tel" placeholder={t('اختياري', 'Optional')} value={phone} onChange={(event) => setPhone(event.target.value)} error={shown('phone')} />
          <div className="sm:col-span-2">
            <BirthDateField parts={birthDate} onChange={setBirthDate} savedYear={profile.birth_year} error={shown('birth_date')} />
          </div>
          <div className="sm:col-span-2">
            <TextArea label={t('نبذة', 'Bio')} placeholder={t('اختياري', 'Optional')} value={bio} onChange={(event) => setBio(event.target.value)} error={shown('bio')} />
          </div>
        </div>
      </Card>
      <Card className="p-5 sm:p-6">
        <SectionTitle>{t('التفضيلات', 'Preferences')}</SectionTitle>
        <div className="grid gap-5 sm:grid-cols-2">
          <LanguageField profile={profile} isDisabled={save.isPending} />
          <TimeZoneField value={chosenZone ?? suggestedZone ?? savedZone} onChange={setChosenZone} error={shown('timezone')} />
        </div>
      </Card>
      {(isTooYoung || isMinimumAgeRefusal(save.error)) && <Notice tone="neutral">{t('حلقاتي حاليًا لمن عمره 13 سنة فأكثر', 'Halaqaty is for people aged 13 and over for now')}</Notice>}
      {save.isSuccess && !isCompletion && <Notice tone="done">{t('تم تحديث الملف الشخصي', 'Profile updated')}</Notice>}
      {save.isError && !hasFieldErrors && !isMinimumAgeRefusal(save.error) && <Notice tone="problem">{pick(errorText(save.error))}</Notice>}
      <Button type="submit" busy={save.isPending} className="sm:min-w-48 sm:self-start">{isCompletion ? t('متابعة', 'Continue') : t('حفظ', 'Save')}</Button>
    </form>
  )
}

/** Saves only the language, at once, so it needs no other field. Unsaved edits stay in the form. */
function LanguageField({ profile, isDisabled }: { profile: User; isDisabled: boolean }) {
  const { t } = useLocale()
  const queryClient = useQueryClient()
  const save = useMutation({
    mutationFn: (language: Language) => saveProfile({ preferred_language: language }),
    onSuccess: (saved) => {
      queryClient.setQueryData(profileQuery.queryKey, saved)
      updateUser(saved)
    },
  })
  const saved = profile.preferred_language ?? 'ar'
  return (
    <SelectField
      label={t('اللغة المفضلة', 'Preferred Language')}
      value={save.isPending ? save.variables : saved}
      disabled={isDisabled || save.isPending}
      onChange={(event) => save.mutate(event.target.value as Language)}
      hint={save.isPending ? t('جارٍ الحفظ...', 'Saving...') : save.isSuccess ? <span role="status">{t('تم تغيير اللغة إلى العربية.', 'Language changed to English.')}</span> : null}
      error={save.isError ? t('تعذر تغيير اللغة. حاول مرة أخرى.', 'Could not change the language. Try again.') : null}
    >
      {/* Each language is named in itself, so its speakers can always find it. */}
      <option value="ar">العربية</option>
      <option value="en">English</option>
    </SelectField>
  )
}
