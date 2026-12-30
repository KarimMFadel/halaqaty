import { Languages } from 'lucide-react'
import { Link, useLocation } from 'react-router'
import { useLocale } from '@/i18n/locale'

/** The name of the app, and the other language in its own words. For pages outside the site's frame. */
export function VisitorHeader({ canChooseLanguage = true }: { canChooseLanguage?: boolean }) {
  const { t, isRtl, choose } = useLocale()
  const { state } = useLocation()
  return (
    <header className="flex items-center justify-between gap-4 py-4">
      <Link to="/welcome" state={state} className="flex min-h-12 items-center gap-2.5 text-2xl font-bold">
        <img src={`${import.meta.env.BASE_URL}logo-dark.svg`} alt="" className="size-11" />
        {t('حلقاتي', 'Halaqaty')}
      </Link>
      {canChooseLanguage && (
        <button type="button" lang={isRtl ? 'en' : 'ar'} onClick={() => choose(isRtl ? 'en' : 'ar')} className="flex min-h-12 items-center gap-2 rounded-xl px-3 font-semibold hover:bg-white/10">
          <Languages className="size-5" aria-hidden />
          {isRtl ? 'English' : 'العربية'}
        </button>
      )}
    </header>
  )
}
