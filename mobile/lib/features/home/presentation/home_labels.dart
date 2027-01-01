import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/text/arabic_count.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';

/// The words that Home counts, from the table in
/// `docs/engineering/design/HOME_COPY.md`.
enum HomeCount {
  day('يوم', 'يومين', 'أيام', 'يومًا', 'day', 'days', other: 'يوم'),
  hour('ساعة', 'ساعتين', 'ساعات', 'ساعة', 'hour', 'hours'),
  minute('دقيقة', 'دقيقتين', 'دقائق', 'دقيقة', 'minute', 'minutes'),
  ayah('آية واحدة', 'آيتان', 'آيات', 'آية', 'Ayah', 'Ayahs', twoOf: 'آيتين'),
  surah('سورة', 'سورتان', 'سور', 'سورة', 'Surah', 'Surahs'),
  juz('جزء', 'جزآن', 'أجزاء', 'جزءًا', "Juz'", "Juz'",
      twoOf: 'جزأين', other: 'جزء'),
  session('جلسة واحدة', 'جلستان', 'جلسات', 'جلسة', 'session', 'sessions',
      twoOf: 'جلستين'),
  student('طالب واحد', 'طالبان', 'طلاب', 'طالبًا', 'student', 'students',
      twoOf: 'طالبين', other: 'طالب'),
  thing('أمر واحد', 'أمران', 'أمور', 'أمرًا', 'thing', 'things', other: 'أمر'),
  invitation('دعوة', 'دعوتان', 'دعوات', 'دعوة', 'invitation', 'invitations'),
  joinRequest('طلب انضمام', 'طلبا انضمام', 'طلبات انضمام', 'طلب انضمام',
      'join request', 'join requests'),
  excuse('عذر', 'عذران', 'أعذار', 'عذرًا', 'excuse', 'excuses', other: 'عذر');

  const HomeCount(
      this.one, this.two, this.few, this.many, this.english, this.englishMany,
      {String? twoOf, String? other})
      : twoOf = twoOf ?? two,
        other = other ?? many;

  final String one;
  final String two;

  /// The two after a preposition or as an object.
  final String twoOf;
  final String few;
  final String many;

  /// After round hundreds.
  final String other;
  final String english;
  final String englishMany;
}

/// How many names a sentence holds before it only counts the rest.
const _namedAtMost = 3;

/// The sentences of Home that more than one card uses, or that need a rule.
class HomeLabels extends ProgressLabels {
  const HomeLabels({required super.rtl, required super.timezone});

  /// The labels in the reader's language and time zone.
  static HomeLabels watch(BuildContext context, WidgetRef ref) => HomeLabels(
        rtl: Directionality.of(context) == TextDirection.rtl,
        timezone: ref.watch(viewerTimeZoneProvider),
      );

  /// The noun that follows [count] when the number stands on its own.
  String noun(HomeCount word, int count, {bool isObject = false}) {
    if (!rtl) return count == 1 ? word.english : word.englishMany;
    return switch (count) {
      1 => word.one,
      2 => isObject ? word.twoOf : word.two,
      _ =>
        arabicCounted(count, few: word.few, many: word.many, other: word.other),
    };
  }

  /// Arabic says one and two in the noun, without a digit.
  bool hasDigits(int count) => !rtl || count != 1 && count != 2;

  /// The number and its noun. [isObject] is for after "in", "of" or a verb.
  String count(HomeCount word, int count, {bool isObject = false}) => [
        if (hasDigits(count)) '$count',
        noun(word, count, isObject: isObject),
      ].join(' ');

  String range(RecitationRange range) => range.text(rtl: rtl);

  String surahOf(int surahId) => unbrokenSurah(surahName(surahId, rtl: rtl));

  /// How many calendar days [moment] is after [now], for the reader.
  int daysTo(DateTime moment, DateTime now) =>
      _dayOf(moment).difference(_dayOf(now)).inDays;

  // In UTC, where every day has 24 hours.
  DateTime _dayOf(DateTime moment) {
    final local = calendarTimeInZone(moment, timezone);
    return DateTime.utc(local.year, local.month, local.day);
  }

  /// The day of a grade. Its year is never in doubt on Home.
  String gradeDay(DateTime moment) =>
      localizedDayMonth(calendarTimeInZone(moment, timezone), rtl);

  /// Day and time of a coming session, as they stand after the circle's name.
  /// The date is added once the weekday alone could mean another week.
  String sessionTime(DateTime startsAt, DateTime now) {
    final local = calendarTimeInZone(startsAt, timezone);
    final days = daysTo(startsAt, now);
    final day = switch (days) {
      0 => text('اليوم', 'today'),
      1 => text('غدًا', 'tomorrow'),
      _ => localizedWeekday(local.weekday, rtl),
    };
    final date = days < 7
        ? ''
        : '${text('', ',')} ${localizedDayMonth(local, rtl)}${text('', ',')}';
    return '$day$date ${localizedTime(local, rtl)}';
  }

  /// Joins names, and counts those beyond [_namedAtMost] up to [total].
  String names(List<String> names, {int? total}) {
    final shown = names.take(_namedAtMost).map(person).toList();
    final rest = (total ?? names.length) - shown.length;
    if (rest > 0) return [...shown, '+$rest'].join(text('، ', ', '));
    if (shown.length < 2) return shown.join();
    if (shown.length == 2) return shown.join(text(' و', ' and '));
    return rtl
        ? shown.join('، و')
        : '${shown.take(shown.length - 1).join(', ')} and ${shown.last}';
  }

  /// How many [things] wait for the reader.
  String needAnswer(int things) {
    final counted = count(HomeCount.thing, things);
    final verb = switch (things) {
      1 => 'يحتاج',
      2 => 'يحتاجان',
      _ => 'تحتاج',
    };
    return text('$counted $verb إلى ردك',
        '$counted ${things == 1 ? 'needs' : 'need'} your answer');
  }

  /// One part of an assignment: what is left of it, once some was recited.
  String assigned(AssignmentPart part, OpenPart open) {
    final range = switch (open.rest) {
      null => this.range(open.range),
      final rest => text('بقي ${this.range(rest)}', '${this.range(rest)} left'),
    };
    return '$range${text(' ', ', ')}${switch (part) {
      AssignmentPart.newMemorization => text('حفظ جديد', 'new'),
      AssignmentPart.nearRevision => text('مراجعة قريبة', 'near revision'),
      AssignmentPart.farRevision => text('مراجعة بعيدة', 'far revision'),
      AssignmentPart.unknown => unknownValueLabel(rtl),
    }}';
  }

  /// A passage in the line of proof: a whole Surah needs no Ayah numbers.
  String _provenPassage(RecitationRange range) {
    final isWholeSurah = range.surahId == range.toSurahId &&
        range.fromAyah == 1 &&
        range.toAyah == quranSurahs[range.surahId - 1].ayahCount;
    if (!isWholeSurah) return this.range(range);
    return text(
        'سورة ${surahOf(range.surahId)}', 'Surah ${surahOf(range.surahId)}');
  }

  /// A passage that went from a weak grade to a good one (FR-014).
  String proof(HomePassage passage) {
    final name = _provenPassage(passage.range);
    final first = grade(passage.steps.first.grade);
    final last = grade(passage.steps.last.grade);
    return text('$name بدأتها بدرجة «$first»، وأصبحت «$last»',
        '$name: from “$first” to “$last”');
  }

  String steady(int sessions) => text(
      'سمّعت في آخر ${count(HomeCount.session, sessions, isObject: true)} حضرتها',
      'You recited in your last ${count(HomeCount.session, sessions)}');

  /// What the journey says about the recited share of the 30 Juz'.
  String journey(List<double> juz) {
    final complete = [
      for (final (index, share) in juz.indexed)
        if (share >= 100) index + 1
    ];
    final started = juz.where((share) => share > 0 && share < 100).length;
    if (complete.isEmpty && started == 0) {
      return text('أول تلاوة تلوّن أول جزء هنا',
          "Your first recitation colours your first Juz' here");
    }
    final startedText = count(HomeCount.juz, started, isObject: true);
    if (complete.isEmpty) {
      return text('بدأت في $startedText', '$startedText started');
    }
    final completeText = switch (complete) {
      [30] => text('جزء عمّ', 'Juz Amma'),
      [final only] => text('الجزء $only', "Juz' $only"),
      _ => count(HomeCount.juz, complete.length, isObject: true),
    };
    if (started == 0) {
      return text('أتممت تلاوة $completeText', '$completeText complete');
    }
    return text('أتممت تلاوة $completeText، وبدأت في $startedText',
        '$completeText complete, $started more started');
  }

  /// The strip of the 30 Juz' for a screen reader.
  String journeyChart(List<double> juz) => [
        for (final (index, share) in juz.indexed)
          if (share >= 100)
            text('الجزء ${index + 1} مكتمل', "Juz' ${index + 1} complete")
          else if (share > 0)
            text('الجزء ${index + 1} بنسبة ${percent(share)}',
                "Juz' ${index + 1} at ${percent(share)}")
      ].join(text('، ', ', '));
}
