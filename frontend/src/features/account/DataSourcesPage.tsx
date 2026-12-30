import type { ReactNode } from 'react'
import { useLocale } from '@/i18n/locale'
import { Card, PageHeader } from '@/ui'

/** Credits the reference data the site carries, as its licences require. */
export function DataSourcesPage() {
  const { t } = useLocale()
  return (
    <>
      <PageHeader title={t('مصادر البيانات', 'Data sources')} back="/profile" />
      <div className="flex max-w-3xl flex-col gap-4">
        <Source
          title={t('حدود الأجزاء والأحزاب والأرباع', "Juz, Hizb, and Rub' boundaries")}
          text={t('من بيانات موقع Tanzil، مع تصحيح بداية الربع 106 إلى الآية 49 من سورة الحجر لتوافق مصحف المدينة.', "From Tanzil's data. The start of Rub' 106 was corrected to Al-Hijr 49 to match the Medina Mushaf.")}
        >
          <p>Quran Metadata 1.0</p>
          <p>Copyright (C) 2008-2009 Tanzil.info</p>
          <SourceLink href="https://tanzil.net" />
          <p>CC BY 3.0: <SourceLink href="https://creativecommons.org/licenses/by/3.0/" /></p>
        </Source>
        <Source title={t('أسماء الأجزاء', 'Juz names')} text={t('لا توجد قائمة رسمية للأسماء. يسمى كل جزء هنا بأول كلماته.', 'There is no official list. Each Juz is named here by its opening words.')}>
          <SourceLink href="https://consquran.com/q/7125" />
          <SourceLink href="https://shamela.ws/book/2915/6" />
        </Source>
        <Source title={t('أسماء الدول', 'Country names')} text={t('من بيانات Unicode CLDR 47 كما هي.', 'From the Unicode CLDR 47 data, unchanged.')}>
          <p>Copyright © 1991-2025 Unicode, Inc.</p>
          <SourceLink href="https://www.unicode.org/license.txt" />
        </Source>
      </div>
    </>
  )
}

function Source({ title, text, children }: { title: string; text: string; children: ReactNode }) {
  return (
    <Card className="p-5">
      <h2 className="text-lg font-semibold">{title}</h2>
      <p className="mt-1">{text}</p>
      <div dir="ltr" lang="en" className="mt-3 flex flex-col items-start text-sm text-muted">{children}</div>
    </Card>
  )
}

const SourceLink = ({ href }: { href: string }) => (
  <a href={href} target="_blank" rel="noreferrer" className="inline-block py-1 text-primary underline wrap-anywhere">{href}</a>
)
