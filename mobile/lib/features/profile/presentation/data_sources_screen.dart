import 'package:flutter/material.dart';

/// Credits the reference data the app carries, as its licences require.
class DataSourcesScreen extends StatelessWidget {
  const DataSourcesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final textTheme = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: Text(rtl ? 'مصادر البيانات' : 'Data sources')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text(
              rtl
                  ? 'حدود الأجزاء والأحزاب والأرباع'
                  : "Juz, Hizb, and Rub' boundaries",
              style: textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(rtl
                ? 'من بيانات موقع Tanzil، مع تصحيح بداية الربع 106 إلى الآية 49 من سورة الحجر لتوافق مصحف المدينة.'
                : "From Tanzil's data. The start of Rub' 106 was corrected to "
                    'Al-Hijr 49 to match the Medina Mushaf.'),
            const SizedBox(height: 8),
            const SelectableText(
              'Quran Metadata 1.0\n'
              'Copyright (C) 2008-2009 Tanzil.info\n'
              'https://tanzil.net\n'
              'CC BY 3.0: https://creativecommons.org/licenses/by/3.0/',
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 24),
            Text(rtl ? 'أسماء الأجزاء' : 'Juz names',
                style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(rtl
                ? 'لا توجد قائمة رسمية للأسماء. يسمى كل جزء هنا بأول كلماته.'
                : 'There is no official list. Each Juz is named here by its '
                    'opening words.'),
            const SizedBox(height: 8),
            const SelectableText(
              'https://consquran.com/q/7125\n'
              'https://shamela.ws/book/2915/6',
              textDirection: TextDirection.ltr,
            ),
            const SizedBox(height: 24),
            Text(rtl ? 'أسماء الدول' : 'Country names',
                style: textTheme.titleMedium),
            const SizedBox(height: 8),
            Text(rtl
                ? 'من بيانات Unicode CLDR 47 كما هي.'
                : 'From the Unicode CLDR 47 data, unchanged.'),
            const SizedBox(height: 8),
            const SelectableText(
              'Copyright © 1991-2025 Unicode, Inc.\n'
              'https://www.unicode.org/license.txt',
              textDirection: TextDirection.ltr,
            ),
          ],
        ),
      ),
    );
  }
}
