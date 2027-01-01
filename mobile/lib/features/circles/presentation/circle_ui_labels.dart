import 'package:halaqaty_mobile/core/server_value.dart';

String circleCancelLabel(bool rtl) => rtl ? 'إلغاء' : 'Cancel';
String circleMutationErrorLabel(bool rtl) => rtl
    ? 'تعذر إكمال الطلب. حاول مرة أخرى'
    : 'Could not complete the request. Try again.';
String circleLoadErrorLabel(bool rtl) =>
    rtl ? 'تعذر تحميل الحلقة' : 'Could not load the circle';
String circleMembersLoadErrorLabel(bool rtl) =>
    rtl ? 'تعذر تحميل الأعضاء' : 'Could not load the members';

/// Title of the switch that makes each new member wait for approval.
String joinApprovalTitle(bool rtl) =>
    rtl ? 'الانضمام بموافقة' : 'Members need approval';

/// What the approval switch does (ADR-039).
String joinApprovalHint(bool rtl) => rtl
    ? 'المعلّم أو المشرف يقبل كل من يطلب الانضمام'
    : 'A teacher or supervisor accepts each person who asks to join';

/// Shown to a person whose request to join waits for an answer.
String joinRequestWaitingLabel(bool rtl) =>
    rtl ? 'طلبك في انتظار الموافقة' : 'Your request is waiting for approval';

/// Button text for joining a circle that needs approval.
String askToJoinLabel(bool rtl) => rtl ? 'اطلب الانضمام' : 'Ask to join';

/// Localized display name for a circle language code so user-facing copy never
/// exposes the raw database value.
String circleLanguageLabel(String code, bool rtl) => switch (code) {
      'ar' => rtl ? 'العربية' : 'Arabic',
      'en' => rtl ? 'الإنجليزية' : 'English',
      _ => unknownValueLabel(rtl),
    };

/// Localized display name for a circle audience restriction. The single source
/// for the restriction→copy mapping (mirrors [CircleDetailLabels]).
String circleAudienceLabel(String restriction, bool rtl) =>
    switch (restriction) {
      'male' => rtl ? CircleDetailLabels.maleAr : CircleDetailLabels.maleEn,
      'female' =>
        rtl ? CircleDetailLabels.femaleAr : CircleDetailLabels.femaleEn,
      'mixed' => rtl ? CircleDetailLabels.mixedAr : CircleDetailLabels.mixedEn,
      'unspecified' => rtl
          ? CircleDetailLabels.unspecifiedAr
          : CircleDetailLabels.unspecifiedEn,
      _ => unknownValueLabel(rtl),
    };

abstract final class CircleDetailLabels {
  static const titleAr = 'تفاصيل الحلقة';
  static const titleEn = 'Circle details';
  static const archivedAr = 'هذه الحلقة مؤرشفة ومتاحة للقراءة فقط';
  static const archivedEn = 'This circle is archived and read-only.';
  // Tells students about the report staff can share (F-011).
  static const reportSharingAr =
      'قد يشارك المعلم أو المشرف ملخص جلساتك مع ولي أمرك.';
  static const reportSharingEn =
      'Your teacher or supervisor may share a summary of your sessions with '
      'your parent.';
  // Taking over a circle whose owner's account was removed (F-001 T149).
  static const takeOverAr = 'تولَّ الحلقة وأعد فتحها';
  static const takeOverEn = 'Take over and reopen';
  static const takeOverHintAr =
      'لم يعد مالكها قادرًا على إدارتها. يمكنك تولي مسؤوليتها.';
  static const takeOverHintEn =
      'Its owner can no longer manage it. You can take it over.';
  static const takeOverTitleAr = 'تتولّى هذه الحلقة؟';
  static const takeOverTitleEn = 'Take over this circle?';
  static const takeOverBodyAr =
      'ستصبح صاحب الحلقة ومعلمًا فيها، وتُفتح الحلقة من جديد، ويصل إشعار إلى كل أعضائها.';
  static const takeOverBodyEn =
      'You will own the circle and teach in it. The circle opens again, and all its members are told.';
  static const takeOverConfirmAr = 'تولَّ الحلقة';
  static const takeOverConfirmEn = 'Take over';
  static const tookOverAr = 'أصبحت صاحب الحلقة، وفُتحت من جديد.';
  static const tookOverEn = 'You now own this circle, and it is open again.';
  static const takeOverGoneAr =
      'تولّى شخص آخر هذه الحلقة، أو لم يعد ذلك ممكنًا.';
  static const takeOverGoneEn =
      'Someone else took over this circle, or it can no longer be taken over.';
  static const capacityAr = 'السعة القصوى';
  static const capacityEn = 'Maximum capacity';
  static const visibilityAr = 'نوع الحلقة';
  static const visibilityEn = 'Circle visibility';
  static const audienceAr = 'الفئة المستهدفة';
  static const audienceEn = 'Audience';
  static const languageAr = 'اللغة';
  static const languageEn = 'Language';
  static const rulesAr = 'قواعد الحلقة';
  static const rulesEn = 'Circle rules';
  static const membersAr = 'الأعضاء';
  static const membersEn = 'Members';
  static const chatAr = 'المحادثة';
  static const chatEn = 'Chat';
  static const scheduleAr = 'المواعيد';
  static const scheduleEn = 'Schedule';
  static const progressAr = 'تقدم الحلقة';
  static const progressEn = 'Circle progress';
  static const excusesAr = 'أعذار الحلقة';
  static const excusesEn = 'Circle excuses';
  static const manageAr = 'إدارة الحلقة';
  static const manageEn = 'Manage circle';
  static const archiveAr = 'أرشفة الحلقة';
  static const archiveEn = 'Archive circle';
  static const shareLinkAr = 'مشاركة رابط الحلقة';
  static const shareLinkEn = 'Share circle link';
  static const linkCopiedAr = 'تم نسخ رابط الحلقة';
  static const linkCopiedEn = 'Circle link copied';
  static const editAr = 'تعديل الحلقة';
  static const editEn = 'Edit circle';
  static const leaveAr = 'مغادرة الحلقة';
  static const leaveEn = 'Leave circle';
  static const leaveTitleAr = 'مغادرة الحلقة؟';
  static const leaveTitleEn = 'Leave circle?';
  static const leaveBodyAr =
      'لن تبقى عضواً في هذه الحلقة. يبقى سجل تسميعك وحضورك محفوظاً، ويمكنك الانضمام مرة أخرى لاحقاً.';
  static const leaveBodyEn =
      'You will no longer be a member of this circle. Your recitation and attendance history is kept, and you can join again later.';
  static const leaveConfirmAr = 'مغادرة';
  static const leaveConfirmEn = 'Leave';
  static const lastTeacherTitleAr = 'أنت المعلم الوحيد في الحلقة';
  static const lastTeacherTitleEn = 'You are the only teacher';
  static const lastTeacherBodyAr =
      'قبل المغادرة، ادعُ معلماً آخر وانتظر حتى يقبل الدعوة، أو أرشف الحلقة.';
  static const lastTeacherBodyEn =
      'Before you leave, invite another teacher and wait until they accept, or archive the circle.';
  static const ownerLeaveTitleAr = 'أنت مالك الحلقة';
  static const ownerLeaveTitleEn = 'You own this circle';
  static const ownerLeaveBodyAr =
      'لا يمكن لمالك الحلقة مغادرتها. انقل الملكية لمعلم أو مشرف في الحلقة يوافق، أو أرشف الحلقة.';
  static const ownerLeaveBodyEn =
      'The owner cannot leave the circle. Transfer ownership to a teacher or supervisor of the circle who accepts, or archive the circle.';
  static const okAr = 'حسناً';
  static const okEn = 'OK';
  static const archiveSessionActiveAr =
      'توجد جلسة نشطة في الحلقة. أنهِ الجلسة أولاً ثم أرشف الحلقة.';
  static const archiveSessionActiveEn =
      'This circle has an active session. End the session first, then archive the circle.';
  static const sessionEndedArchiveAr = 'انتهت الجلسة. يمكنك أرشفة الحلقة الآن.';
  static const sessionEndedArchiveEn =
      'The session has ended. You can archive the circle now.';
  static const openActiveSessionAr = 'الانتقال إلى الجلسة';
  static const openActiveSessionEn = 'Go to session';
  static const loadErrorAr = 'تعذر تحميل تفاصيل الحلقة';
  static const loadErrorEn = 'Could not load circle details';
  static const goneAr = 'هذه الحلقة لم تعد متاحة';
  static const goneEn = 'This circle is no longer available';
  static const goneHelpAr = 'إعادة المحاولة غير متاحة. عُد إلى الحلقات.';
  static const goneHelpEn = 'Retry is unavailable. Return to circles.';
  static const exitAr = 'العودة إلى الحلقات';
  static const exitEn = 'Back to circles';
  static const retryAr = 'إعادة المحاولة';
  static const retryEn = 'Retry';
  static const privateAr = 'خاصة';
  static const privateEn = 'Private';
  static const publicAr = 'عامة';
  static const publicEn = 'Public';
  static const maleAr = 'ذكور';
  static const maleEn = 'Male';
  static const femaleAr = 'إناث';
  static const femaleEn = 'Female';
  static const mixedAr = 'مختلطة';
  static const mixedEn = 'Mixed';
  static const unspecifiedAr = 'غير محدد';
  static const unspecifiedEn = 'Unspecified';
}
