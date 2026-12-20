import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';

void main() {
  group('matchesSurah', () {
    for (final (query, number, arabic, latin, matches) in [
      ('', 2, 'البقرة', 'Al-Baqarah', true),
      ('البقره', 2, 'البقرة', 'Al-Baqarah', true),
      ('الْبَقَرَة', 2, 'البقرة', 'Al-Baqarah', true),
      ('سورة البقرة', 2, 'البقرة', 'Al-Baqarah', true),
      ('ال عمران', 3, 'آل عمران', 'Ali Imran', true),
      ('الانعام', 6, 'الأنعام', 'Al-Anam', true),
      ('النسا', 4, 'النساء', 'An-Nisa', true),
      ('الاعلي', 87, 'الأعلى', 'Al-Ala', true),
      ('AL BAQ', 2, 'البقرة', 'Al-Baqarah', true),
      ('٦٧', 67, 'الملك', 'Al-Mulk', true),
      ('۶۷', 67, 'الملك', 'Al-Mulk', true),
      (' 67 ', 67, 'الملك', 'Al-Mulk', true),
      ('67', 6, 'الأنعام', 'Al-Anam', false),
      ('الناس', 2, 'البقرة', 'Al-Baqarah', false),
      ('!', 2, 'البقرة', 'Al-Baqarah', false),
    ]) {
      test('"$query" against $number $latin is $matches', () {
        expect(
          matchesSurah(query,
              number: number, nameArabic: arabic, nameTransliterated: latin),
          matches,
        );
      });
    }
  });

  group('matchesNumber', () {
    for (final (query, matches) in [
      ('', true),
      ('30', true),
      ('٣٠', true),
      (' 3 ', true),
      ('31', false),
      ('عم', false),
      ('!', false),
    ]) {
      test('"$query" against 30 is $matches', () {
        expect(matchesNumber(query, 30), matches);
      });
    }
  });
}
