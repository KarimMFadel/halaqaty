/// Display-copy resolver for notification history rows.
///
/// The history and the foreground alert follow the app language, keyed off the
/// notification `type` plus `source_ref.type`. The server `title`/`body` are
/// stored in English and are a FALLBACK here, for unknown or future types, so
/// the list stays honest instead of blank. The server words the pushes itself,
/// in the profile language (`push_copy.go`; Karim, 2026-12-24).
///
/// Today every event type in the contract enum maps to exactly one
/// `source_ref.type` (per specs/008-notification-system contracts and the
/// backend projections), so the table is type-keyed. `sourceRefType` is
/// kept in the resolution signature deliberately: if a future type ever
/// spans sources, the pair key plugs in without changing callers.
///
/// No ARB/l10n framework exists yet (F-019 defers one): this typed resolver
/// must migrate to generated .arb strings when that framework lands. The
/// keys below are the wire `type` values straight from openapi.yaml, so the
/// migration stays mechanical.
library;

/// Resolved display copy for one history row.
class NotificationCopy {
  const NotificationCopy({required this.title, required this.body});

  final String title;
  final String body;
}

/// Arabic-first copy keyed by wire `type`; English fallback strings in
/// the parallel table below.
const _arabicByType = {
  'session_reminder': (
    'تذكير بجلسة قادمة',
    'ستبدأ الجلسة قريباً حسب جدول الحلقة.'
  ),
  'group_message': (
    'رسالة جديدة في الحلقة',
    'توجد رسالة جديدة في محادثة الحلقة.'
  ),
  'private_message': ('رسالة خاصة جديدة', 'توجد رسالة خاصة جديدة في محادثتك.'),
  'grade_posted': ('نُشر تقييم تلاوتك', 'أصبح تقييم تلاوتك متاحاً للاطلاع.'),
  'circle_invitation': ('دعوة إلى حلقة', 'وصلتك دعوة للانضمام إلى حلقة.'),
  'queue_next_soon': (
    'اقترب دورك في التلاوة',
    'أنت التالي في دور التلاوة؛ استعد.'
  ),
  'queue_your_turn': ('جاء دورك في التلاوة', 'حان وقت تلاوتك الآن.'),
  'student_joined_circle': (
    'انضم عضو جديد إلى حلقتك',
    'انضم طالب إلى الحلقة التي تديرها.'
  ),
  'circle_archived': ('أُرشفت الحلقة', 'أُرشفت إحدى حلقاتك وتوقفت عن النشاط.'),
  'session_started': ('بدأت الجلسة', 'بدأت جلسة الحلقة الآن؛ يمكنك الانضمام.'),
  'session_ended': ('انتهت الجلسة', 'انتهت جلسة الحلقة.'),
  'excuse_requested': (
    'طلب عذر جديد',
    'يوجد عذر في إحدى حلقاتك يحتاج إلى مراجعة.'
  ),
  'excuse_decided': (
    'هناك تحديث على طلب العذر',
    'افتح الإشعار لمعرفة التفاصيل.'
  ),
  'ownership_transfer_requested': (
    'طلب جديد بخصوص حلقة',
    'افتح الإشعار للاطلاع عليه والرد.'
  ),
  'ownership_transfer_decided': (
    'رد على طلبك',
    'افتح الإشعار لمعرفة التفاصيل.'
  ),
  'circle_join_requested': (
    'طلب انضمام جديد',
    'طلب شخص الانضمام إلى حلقتك. افتح الإشعار للرد.'
  ),
  'circle_join_resolved': (
    'رد على طلب الانضمام',
    'افتح الإشعار لمعرفة التفاصيل.'
  ),
  'circle_takeover_available': (
    'حلقة تحتاج إلى من يتولّاها',
    'أُرشفت حلقة تعلّم أو تشرف فيها. يمكنك أن تتولّاها وتعيد فتحها إذا حُذف حساب صاحبها.'
  ),
  'circle_reopened': (
    'فُتحت الحلقة من جديد',
    'تولّى أحد معلمي الحلقة أو مشرفيها مسؤوليتها، وعادت مفتوحة.'
  ),
  'report_received': ('بلاغ جديد', 'يوجد بلاغ يحتاج إلى مراجعة.'),
  'account_warning': (
    'رسالة مهمة بخصوص حسابك',
    'افتح الإشعار لقراءة التفاصيل.'
  ),
};

const _englishByType = {
  'session_reminder': (
    'Upcoming session reminder',
    'The circle session starts soon per the schedule.'
  ),
  'group_message': (
    'New group message',
    'A new message arrived in a circle conversation.'
  ),
  'private_message': (
    'New private message',
    'A new private message arrived in your conversation.'
  ),
  'grade_posted': (
    'Evaluation posted',
    'Your recitation evaluation is now available.'
  ),
  'circle_invitation': (
    'Circle invitation',
    'You were invited to join a circle.'
  ),
  'queue_next_soon': (
    'Your turn is coming',
    'You are next in the recitation queue; get ready.'
  ),
  'queue_your_turn': ('Your turn!', "It's your turn to recite."),
  'student_joined_circle': (
    'A member joined your circle',
    'A student joined the circle you manage.'
  ),
  'circle_archived': (
    'Circle archived',
    'One of your circles was archived and became inactive.'
  ),
  'session_started': (
    'The session started',
    'The circle session has started; you can join.'
  ),
  'session_ended': ('The session ended', 'The circle session has ended.'),
  'excuse_requested': (
    'An excuse was submitted',
    'An excuse in one of your circles needs a review.'
  ),
  'excuse_decided': (
    'Your excuse request was updated',
    'Open this to see the details.'
  ),
  'ownership_transfer_requested': (
    'New circle request',
    'Open it to read and answer.'
  ),
  'ownership_transfer_decided': (
    'Answer to your request',
    'Open it for details.'
  ),
  'circle_join_requested': (
    'New join request',
    'Someone asked to join your circle. Open it to answer.'
  ),
  'circle_join_resolved': (
    'Answer to your join request',
    'Open it for details.'
  ),
  'circle_takeover_available': (
    'A circle needs someone in charge',
    "A circle you teach or supervise in was archived. You can take it over and reopen it if its owner's account has been removed."
  ),
  'circle_reopened': (
    'Circle open again',
    'One of its teachers or supervisors took the circle over, and it is open again.'
  ),
  'report_received': ('New report', 'A report needs a review.'),
  'account_warning': (
    'Important message about your account',
    'Open it to read the details.'
  ),
};

/// Resolves display copy for one history row.
///
/// [type] is the wire value; unknown values (future events) render the
/// server's generic `fallbackTitle`/`fallbackBody` verbatim.
NotificationCopy resolveNotificationCopy({
  required String type,
  required String sourceRefType,
  required String fallbackTitle,
  required String fallbackBody,
  required bool isArabic,
}) {
  final typed = isArabic ? _arabicByType[type] : _englishByType[type];
  if (typed == null) {
    return NotificationCopy(title: fallbackTitle, body: fallbackBody);
  }
  return NotificationCopy(title: typed.$1, body: typed.$2);
}

/// One settings label, in Arabic and English.
typedef NotificationLabel = (String, String);

/// Notification settings by topic. They name the event instead of announcing
/// it, unlike the history copy above.
const notificationSettingGroups =
    <(NotificationLabel, Map<String, NotificationLabel>)>[
  (
    ('الجلسات والأعذار', 'Sessions and excuses'),
    {
      'session_reminder': ('تذكير قبل الجلسة', 'Reminder before a session'),
      'session_started': ('بدء الجلسة', 'Session started'),
      'session_ended': ('انتهاء الجلسة', 'Session ended'),
      'excuse_requested': ('أعذار الطلاب', 'Student excuses'),
      'excuse_decided': ('الرد على عذري', 'Answer to my excuse'),
    },
  ),
  (
    ('تلاوتي', 'My recitation'),
    {
      'queue_next_soon': ('اقتراب دوري', 'My turn is next'),
      'queue_your_turn': ('حان دوري', 'My turn now'),
      'grade_posted': ('تقييم تلاوتي', 'My recitation grade'),
    },
  ),
  (
    ('الحلقات', 'Circles'),
    {
      'circle_invitation': ('دعوة إلى حلقة', 'Circle invitation'),
      'student_joined_circle': (
        'انضمام طالب إلى حلقتي',
        'Student joined my circle'
      ),
      'circle_archived': ('أرشفة حلقة', 'Circle archived'),
      'circle_join_requested': ('طلبات الانضمام', 'Join requests'),
      'circle_join_resolved': (
        'الرد على طلب انضمامي',
        'Answer to my join request'
      ),
      'ownership_transfer_requested': (
        'طلبات نقل ملكية حلقة إليّ',
        'Requests to own a circle'
      ),
      'ownership_transfer_decided': (
        'الرد على طلب نقل الملكية',
        'Answer to my ownership request'
      ),
      'circle_takeover_available': (
        'حلقة تحتاج إلى من يتولّاها',
        'A circle needs someone in charge'
      ),
      'circle_reopened': ('إعادة فتح حلقة', 'Circle reopened'),
    },
  ),
  (
    ('الرسائل', 'Messages'),
    {
      'private_message': ('الرسائل الخاصة', 'Private messages'),
      'group_message': ('رسائل الحلقة', 'Circle messages'),
    },
  ),
  (
    ('الحساب', 'Account'),
    {
      'account_warning': (
        'رسائل مهمة بخصوص حسابي',
        'Important messages about my account'
      ),
    },
  ),
];

/// Types only app staff receive. They are always on, so the settings, which
/// everyone sees, leave them out (F-022).
const staffNotificationTypes = {'report_received'};
