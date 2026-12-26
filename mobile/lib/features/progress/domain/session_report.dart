import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

/// Ready words for the teacher's part of a report.
enum ReportPhrase {
  effort('بارك الله في هذا الجهد.', 'May Allah bless this effort.'),
  attentive('كان الانتباه والتركيز جيدين.', 'Attention and focus were good.'),
  focus('نحتاج إلى مزيد من التركيز أثناء التسميع.',
      'More focus is needed while reciting.'),
  revision('المراجعة اليومية في البيت تساعد على التثبيت.',
      'Daily revision at home helps a lot.'),
  punctual('نرجو المساعدة على الحضور في الموعد.',
      'Please help with joining on time.');

  const ReportPhrase(this._arabic, this._english);

  final String _arabic;
  final String _english;

  String text({required bool rtl}) => rtl ? _arabic : _english;
}

/// The language of a report, chosen apart from the app's.
enum ReportLanguage { arabic, english }

/// What a parent receives about one student and one session. It is never
/// stored or sent to the server.
class SessionReport {
  const SessionReport({
    required this.student,
    required this.language,
    required this.timezone,
    this.circleName,
    this.startedAt,
    this.assignment = const {},
    this.phrases = const {},
    this.ownWords = '',
  });

  final SessionStudent student;
  final ReportLanguage language;

  /// IANA zone that places [startedAt] on a calendar day.
  final String timezone;
  final String? circleName;
  final DateTime? startedAt;

  /// The next assignment as the student sees it.
  final OpenParts assignment;
  final Set<ReportPhrase> phrases;
  final String ownWords;

  bool get rtl => language == ReportLanguage.arabic;

  /// The teacher's word, one item for each line.
  List<String> get note => [
        for (final phrase in ReportPhrase.values)
          if (phrases.contains(phrase)) phrase.text(rtl: rtl),
        for (final line in ownWords.trim().split('\n'))
          if (line.trim().isNotEmpty) line.trim(),
      ];
}
