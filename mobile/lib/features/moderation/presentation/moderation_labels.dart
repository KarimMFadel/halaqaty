import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/moderation/application/moderation_failure.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';

/// Words shared by the F-022 pages.
class ModerationLabels {
  const ModerationLabels(this.rtl);

  final bool rtl;

  String _text(String arabic, String english) => rtl ? arabic : english;

  String get reports => _text('البلاغات', 'Reports');
  String get warning => _text('تحذير على حسابك', 'Warning on your account');
  String get cancel => _text('إلغاء', 'Cancel');

  /// Told to screen readers when a decision or a reversal was saved.
  String get decisionRecorded => _text('تم تسجيل القرار', 'Decision recorded');
  String get decisionReversed => _text('أُلغي القرار', 'Decision reversed');

  String reason(ModerationReason reason) => switch (reason) {
        ModerationReason.spam => _text('رسائل مزعجة', 'Spam'),
        ModerationReason.harassment =>
          _text('إساءة أو تحرش', 'Abuse or harassment'),
        ModerationReason.inappropriate =>
          _text('محتوى غير لائق', 'Inappropriate content'),
        ModerationReason.impersonation =>
          _text('انتحال شخصية', 'Impersonation'),
        ModerationReason.sexualContent => _text('محتوى جنسي', 'Sexual content'),
        ModerationReason.threats => _text('تهديد', 'Threats'),
        ModerationReason.childSafety =>
          _text('إيذاء الأطفال', 'Harm to children'),
        ModerationReason.other => _text('سبب آخر', 'Something else'),
        ModerationReason.unknown => unknownValueLabel(rtl),
      };

  String target(ReportTarget target) => switch (target) {
        ReportTarget.message => _text('بلاغ عن رسالة', 'About a message'),
        ReportTarget.person => _text('بلاغ عن شخص', 'About a person'),
        ReportTarget.unknown => unknownValueLabel(rtl),
      };

  String outcome(ReportOutcome outcome) => switch (outcome) {
        ReportOutcome.dismissed => _text('لا مخالفة', 'No breach'),
        ReportOutcome.warned => _text('تحذير', 'Warned'),
        ReportOutcome.closed => _text('أُغلق الحساب', 'Account closed'),
        ReportOutcome.removed => _text('حُذفت الرسالة', 'Message removed'),
        ReportOutcome.unknown => unknownValueLabel(rtl),
      };

  /// Who sent the report, for its row in the list.
  String sentBy(ReporterRole role) => switch (role) {
        ReporterRole.teacher => _text('من معلم', 'From a teacher'),
        ReporterRole.supervisor => _text('من مشرف', 'From a supervisor'),
        ReporterRole.student => _text('من طالب', 'From a student'),
        ReporterRole.unknown => unknownValueLabel(rtl),
      };

  String reporterRole(ReporterRole? role) => switch (role) {
        ReporterRole.teacher => _text('معلم في حلقة جمعتهما وقت البلاغ',
            'Teacher in a circle they shared when it was sent'),
        ReporterRole.supervisor => _text('مشرف في حلقة جمعتهما وقت البلاغ',
            'Supervisor in a circle they shared when it was sent'),
        ReporterRole.student => _text('طالب في حلقة جمعتهما وقت البلاغ',
            'Student in a circle they shared when it was sent'),
        ReporterRole.unknown => unknownValueLabel(rtl),
        null => _text('لا توجد حلقة مسجلة جمعتهما وقت البلاغ',
            'No circle on record that they shared when it was sent'),
      };

  /// The name of someone whose account still exists.
  String person(ReportPerson person) => switch (person.displayName) {
        final name? when name.isNotEmpty => localizedPersonName(name, rtl: rtl),
        _ => memberName(rtl: rtl),
      };

  String actionKind(AccountActionKind kind) => switch (kind) {
        AccountActionKind.warning => _text('تحذير', 'Warning'),
        AccountActionKind.closure => _text('إغلاق الحساب', 'Account closure'),
        AccountActionKind.unknown => unknownValueLabel(rtl),
      };

  /// What closing does to the [count] active circles the person owns.
  String circlesArchived(int count) => _text(
      'الحلقات النشطة التي يملكها هذا الشخص وستُؤرشف: $count.',
      count == 1
          ? 'The 1 active circle they own is archived.'
          : 'The $count active circles they own are archived.');

  /// The same, told to the owner in a warning.
  String myCirclesWouldBeArchived(int count) => _text(
      'إذا أُغلق حسابك فستُؤرشف الحلقات النشطة التي تملكها، وعددها الآن: $count.',
      count == 1
          ? 'If your account is closed, the 1 active circle you own is archived.'
          : 'If your account is closed, the $count active circles you own are archived.');

  String ownedCircles(int count) => _text(
      'الحلقات النشطة التي يملكها: $count', 'Active circles owned: $count');

  String otherReports(int count) => _text('بلاغات أخرى عن هذا الشخص: $count',
      'Other reports about this person: $count');

  String closeQuestion(String name) => _text(
      'إغلاق حساب ${isolatedName(name)}؟',
      'Close the account of ${isolatedName(name)}?');

  String failure(ModerationFailure failure) => switch (failure) {
        ModerationFailure.network => _text(
            'انقطع الاتصال ولا نعرف هل اكتمل الطلب. تحقق من الاتصال ثم حاول مرة أخرى.',
            'The connection was lost, and we do not know if this finished. Check your connection, then try again.'),
        ModerationFailure.forbidden => _text('مراجعة البلاغات لم تعد متاحة لك.',
            'You can no longer review reports.'),
        ModerationFailure.missing => _text(
            'لم يعد هذا البلاغ أو القرار موجودًا. ربما مُحيت بيانات الشخص.',
            'This report or decision no longer exists. The data may have been erased.'),
        ModerationFailure.reviewed => _text(
            'سُجّل قرار على هذا البلاغ من قبل، وهو المعروض هنا.',
            'A decision was already recorded for this report. It is shown here.'),
        ModerationFailure.needsWarning => _text(
            'لا يمكن إغلاق الحساب لهذا السبب دون تحذير سارٍ يسبق ما حدث. يمكنك إرسال تحذير.',
            'The account cannot be closed for this reason without a warning in force from before this happened. You can send a warning.'),
        ModerationFailure.staffAccount => _text(
            'هذا الشخص من مسؤولي التطبيق، فلا يمكن تحذيره أو إغلاق حسابه من هنا.',
            'This person is app staff, so they cannot be warned or closed here.'),
        ModerationFailure.alreadyClosed =>
          _text('هذا الحساب مغلق بالفعل.', 'This account is already closed.'),
        ModerationFailure.notReversible => _text(
            'لا يمكن التراجع عن هذا القرار. ربما أُلغي من قبل أو مُحيت بيانات الشخص.',
            'This decision cannot be reversed. It may already be reversed, or the data was erased.'),
        ModerationFailure.invalid => _text(
            'لم تُقبل البيانات. راجع السبب والنص ثم حاول مرة أخرى.',
            'This was not accepted. Check the reason and the text, then try again.'),
        ModerationFailure.rateLimited =>
          errorText('ERR_RATE_LIMIT_EXCEEDED', rtl: rtl),
        ModerationFailure.unknown => errorText(unknownErrorKey, rtl: rtl),
      };
}
