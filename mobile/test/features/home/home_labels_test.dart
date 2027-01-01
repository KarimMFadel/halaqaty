import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';

const _arabic = HomeLabels(rtl: true, timezone: 'Africa/Cairo');
const _english = HomeLabels(rtl: false, timezone: 'Africa/Cairo');

/// The marks that keep names in order say nothing.
String _plain(String text) =>
    text.replaceAll(RegExp('[\u2060\u2066-\u2069]'), '');

/// 30 Juz' of which those in [shares] were recited, by number.
List<double> _juz(Map<int, double> shares) =>
    [for (var number = 1; number <= 30; number++) shares[number] ?? 0];

void main() {
  test('Arabic counts one, two, few and many by their own rules', () {
    for (final (word, texts) in [
      (HomeCount.day, ['يوم', 'يومين', '3 أيام', '11 يومًا', '100 يوم']),
      (HomeCount.surah, ['سورة', 'سورتان', '3 سور', '11 سورة', '100 سورة']),
      (
        HomeCount.student,
        ['طالب واحد', 'طالبان', '3 طلاب', '11 طالبًا', '100 طالب']
      ),
      (HomeCount.excuse, ['عذر', 'عذران', '3 أعذار', '11 عذرًا', '100 عذر']),
    ]) {
      expect([
        for (final n in [1, 2, 3, 11, 100]) _arabic.count(word, n)
      ], texts);
    }
    expect(_arabic.count(HomeCount.ayah, 2, isObject: true), 'آيتين');
    expect(_arabic.count(HomeCount.student, 2, isObject: true), 'طالبين');
    expect(_english.count(HomeCount.day, 1), '1 day');
    expect(_english.count(HomeCount.day, 2), '2 days');
  });

  test('a part that only a newer version knows still shows its range', () {
    final open = (
      range: (surahId: 67, fromAyah: 1, toSurahId: 67, toAyah: 30),
      rest: null,
      setAt: DateTime.utc(2027),
    );
    expect(_plain(_arabic.assigned(AssignmentPart.unknown, open)),
        'الملك 1–30 غير معروف');
    expect(_plain(_english.assigned(AssignmentPart.unknown, open)),
        endsWith('1–30, Unknown'));
  });

  test('what waits agrees with its verb', () {
    for (final (count, arabic, english) in [
      (1, 'أمر واحد يحتاج إلى ردك', '1 thing needs your answer'),
      (2, 'أمران يحتاجان إلى ردك', '2 things need your answer'),
      (3, '3 أمور تحتاج إلى ردك', '3 things need your answer'),
      (11, '11 أمرًا تحتاج إلى ردك', '11 things need your answer'),
    ]) {
      expect(_arabic.needAnswer(count), arabic);
      expect(_english.needAnswer(count), english);
    }
  });

  test('the journey keeps complete and started Juz apart', () {
    for (final (shares, arabic, english) in [
      (
        <int, double>{},
        'أول تلاوة تلوّن أول جزء هنا',
        "Your first recitation colours your first Juz' here"
      ),
      ({30: 99.9}, 'بدأت في جزء', "1 Juz' started"),
      ({30: 100.0}, 'أتممت تلاوة جزء عمّ', 'Juz Amma complete'),
      ({29: 100.0}, 'أتممت تلاوة الجزء 29', "Juz' 29 complete"),
      ({29: 100.0, 30: 100.0}, 'أتممت تلاوة جزأين', "2 Juz' complete"),
      (
        {1: 5.0, 2: 6.0, 30: 100.0},
        'أتممت تلاوة جزء عمّ، وبدأت في جزأين',
        'Juz Amma complete, 2 more started'
      ),
    ]) {
      expect(_arabic.journey(_juz(shares)), arabic);
      expect(_english.journey(_juz(shares)), english);
    }
    expect(_arabic.journeyChart(_juz({1: 60, 30: 100})),
        'الجزء 1 بنسبة 60%، الجزء 30 مكتمل');
  });

  test('names are whole, and only those after the third are counted', () {
    expect(_plain(_arabic.names(['يوسف أحمد', 'يوسف علي'])),
        'يوسف أحمد ويوسف علي');
    expect(
        _plain(_english.names(['Ali', 'Omar', 'Huda'])), 'Ali, Omar and Huda');
    expect(_plain(_arabic.names(['علي', 'عمر', 'هدى', 'ليان', 'أنس'])),
        'علي، عمر، هدى، +2');
    expect(_plain(_english.names(['Ali', 'Omar', 'Huda'], total: 7)),
        'Ali, Omar, Huda, +4');
  });
}
