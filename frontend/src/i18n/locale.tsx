import { createContext, use, useEffect, useMemo, useState, type ReactNode } from 'react'
import { useAuth } from '@/auth/store'

export type Language = 'ar' | 'en'
/** The same words in Arabic and English, Arabic first. */
export type Text = readonly [arabic: string, english: string]
/** Stands for a value that only a newer server knows. */
export const unknownText: Text = ['غير معروف', 'Unknown']

const storageKey = 'halaqaty_profile_language'

const normalize = (value: string | null | undefined): Language => (value?.startsWith('en') ? 'en' : 'ar')

interface Locale {
  language: Language
  isRtl: boolean
  /** Picks the words of the current language: `t('العربية', 'English')`. */
  t: (arabic: string, english: string) => string
  /** Picks the words of a pair that is already in a table. A value the table does not hold reads as unknown. */
  pick: (text: Text) => string
  /** The choice of a visitor who is not signed in. A profile language wins over it. */
  choose: (language: Language) => void
}

const LocaleContext = createContext<Locale | null>(null)

/** Shows everything in the person's own language: their profile first, then their last choice, then the browser. */
export function LocaleProvider({ children }: { children: ReactNode }) {
  const profileLanguage = useAuth((state) => state.user?.preferred_language ?? state.staffClosure?.preferred_language)
  const [chosen, setChosen] = useState<Language>(() => normalize(localStorage.getItem(storageKey) ?? navigator.language))
  const language = profileLanguage ? normalize(profileLanguage) : chosen

  useEffect(() => {
    document.documentElement.lang = language
    document.documentElement.dir = language === 'ar' ? 'rtl' : 'ltr'
    document.title = language === 'ar' ? 'حلقاتي' : 'Halaqaty'
    localStorage.setItem(storageKey, language)
  }, [language])

  const locale = useMemo<Locale>(() => {
    const isRtl = language === 'ar'
    return {
      language,
      isRtl,
      t: (arabic, english) => (isRtl ? arabic : english),
      pick: ([arabic, english] = unknownText) => (isRtl ? arabic : english),
      choose: setChosen,
    }
  }, [language])
  return <LocaleContext value={locale}>{children}</LocaleContext>
}

export function useLocale(): Locale {
  const locale = use(LocaleContext)
  if (!locale) throw new Error('useLocale needs a LocaleProvider')
  return locale
}
