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

export function CrashPage() {
  const { t } = useLocale()
  return (
    <main className="mx-auto grid min-h-[60dvh] max-w-lg content-center p-4">
      <EmptyState title={t('تعذّر عرض هذه الصفحة', 'This page could not be shown')} hint={t('أعد تحميلها. إن تكرر الأمر فارجع إلى الرئيسية.', 'Reload it. If this repeats, go back to home.')} action={<Button onClick={() => window.location.reload()}>{t('إعادة التحميل', 'Reload')}</Button>} />
    </main>
  )
}
