import { useQuery } from '@tanstack/react-query'
import { useLocale } from '@/i18n/locale'
import { Card, Loading, LoadError } from '@/ui'
import { GateFrame } from './GateFrame'
import { ProfileForm } from './ProfileForm'
import { profileQuery } from './profileQuery'

/** The step after the terms: a person without a date of birth is held here (OQ-069, ADR-040). */
export function CompleteProfilePage() {
  const { t } = useLocale()
  const { data: profile, error, refetch } = useQuery(profileQuery)
  return (
    <GateFrame
      title={t('أكمل ملفك الشخصي', 'Complete your profile')}
      intro={t(
        'قبل أن تبدأ، اكتب اسمك واختر بلدك وتاريخ ميلادك. حلقاتي حاليًا لمن عمره 13 سنة فأكثر، ونحفظ سنة الميلاد فقط.',
        'Before you start, add your name, country and date of birth. Halaqaty is for people aged 13 and over for now, and only the year is kept.',
      )}
    >
      {profile ? <ProfileForm profile={profile} isCompletion /> : error ? <LoadError error={error} onRetry={() => void refetch()} /> : <Card><Loading label={t('جارٍ تحميل ملفك الشخصي...', 'Loading your profile...')} /></Card>}
    </GateFrame>
  )
}
