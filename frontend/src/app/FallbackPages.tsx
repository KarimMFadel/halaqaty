import { useRouteError } from 'react-router'
import { useLocale } from '@/i18n/locale'
import { Button, EmptyState, LinkButton } from '@/ui'

export function NotFoundPage() {
  const { t } = useLocale()
  return (
    <main className="mx-auto grid min-h-[60dvh] max-w-lg content-center p-4">
      <EmptyState title={t('هذه الصفحة غير موجودة', 'This page does not exist')} hint={t('ربما تغيّر الرابط أو كُتب خطأ.', 'The link may have changed or was mistyped.')} action={<LinkButton to="/home">{t('إلى الرئيسية', 'Go to home')}</LinkButton>} />
    </main>
  )
}

/** How browsers and Vite say that a file of the site did not load: a new version replaced it, or the connection failed. */
const missingFile = /dynamically imported module|importing a module script failed|unable to preload/i

export function CrashPage() {
  const { t } = useLocale()
  const error = useRouteError()
  const [title, hint] = error instanceof Error && missingFile.test(error.message)
    ? [t('ربما توجد نسخة جديدة من الموقع', 'A newer version of the site may be available'), t('أعد تحميل الصفحة لفتحها. إن لم تُفتح فتحقق من الاتصال.', 'Reload the page to open it. If it does not open, check your connection.')]
    : [t('تعذّر عرض هذه الصفحة', 'This page could not be shown'), t('أعد تحميلها. إن تكرر الأمر فارجع إلى الرئيسية.', 'Reload it. If this repeats, go back to home.')]
  return (
    <main className="mx-auto grid min-h-[60dvh] max-w-lg content-center p-4">
      <EmptyState title={title} hint={hint} action={<Button onClick={() => window.location.reload()}>{t('إعادة التحميل', 'Reload')}</Button>} />
    </main>
  )
}
