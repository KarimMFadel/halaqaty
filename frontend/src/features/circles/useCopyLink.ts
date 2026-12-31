import { useLocale, type Text } from '@/i18n/locale'
import { toast } from '@/ui'

/** Copies a link and says so. Browsers may refuse; the link is also written on the page. */
export function useCopyLink() {
  const { t, pick } = useLocale()
  return async (link: string, copied: Text) => {
    try {
      await navigator.clipboard.writeText(link)
      toast(pick(copied))
    } catch {
      toast(t('تعذّر النسخ. انسخ الرابط بنفسك.', 'Could not copy. Copy the link yourself.'))
    }
  }
}
