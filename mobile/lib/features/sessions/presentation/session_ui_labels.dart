import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/text/arabic_count.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';

/// Arabic-first labels for the audio-only session room.
class SessionUiLabels {
  const SessionUiLabels._();

  static const title = 'الجلسة المباشرة';
  static const audioOnly = 'جلسة صوتية فقط';
  static const connected = 'تم الاتصال. يمكنك الاستماع الآن.';
  static const unableToConnect = 'تعذر الاتصال';
  static const recoverableConnectionError = 'انقطع الاتصال مؤقتًا';
  static const terminalConnectionError = 'انتهت صلاحية الوصول إلى الجلسة';
  static const retry = 'إعادة المحاولة';
  static const leave = 'مغادرة';
  static const start = 'بدء الجلسة';
  static const join = 'انضمام';
  static const loadingParticipants = 'جارٍ تحميل المشاركين...';
  static const reconnecting = 'جارٍ إعادة الاتصال...';
  static const participantsTitle = 'المشاركون';
  static const roleTeacher = 'معلم';
  static const roleSupervisor = 'مشرف';
  static const roleStudent = 'طالب';
  static const handRaised = 'رافع اليد';
  static const raiseHand = 'رفع اليد';
  static const lowerHand = 'إنزال اليد';
  static const lockSession = 'قفل الجلسة';
  static const unlockSession = 'إلغاء القفل';
  static const muteAll = 'كتم الجميع';
  static const muteParticipant = 'كتم';
  static const removeParticipant = 'إزالة';
  static const openSettings = 'فتح الإعدادات';
  static const microphoneClosedOutsideRoom =
      'أُغلق ميكروفونك لأنك غادرت شاشة الجلسة. ما زال بإمكانك الاستماع.';
  static const notNow = 'ليس الآن';
  static const acknowledge = 'حسنًا';
  static const requestSent = 'تم إرسال الطلب';
  static const sessionEnded = 'انتهت الجلسة';
  static const actionFailed = 'تعذر تنفيذ الإجراء';
  static const queueTitle = 'ترتيب التلاوة';
  static const queueLoading = 'جارٍ تحميل قائمة التلاوة...';
  static const queueUpdateFailed = 'تعذر تحديث قائمة التلاوة';
  static const queueEnded = 'انتهت جولة التلاوة';
  static const prepareRound = 'إعداد الجولة';
  static const reorderQueue = 'إعادة ترتيب الدور';
  static const moveStudent = 'نقل الطالب';
  static const startRecitation = 'بدء التلاوة';
  static const queuePolicy = 'إعدادات الدور';
  static const confirm = 'تأكيد';
  static const cancel = 'إلغاء';
  static const roundType = 'نوع الجولة';
  static const surah = 'السورة';
  static const fromAyah = 'من آية';
  static const toAyah = 'إلى آية';
  static const gradingRequired = 'التقييم مطلوب';
  static const student = 'الطالب';
  static const newPosition = 'الموضع الجديد';
  static const roundTypeNewMemorization = 'حفظ جديد';
  static const roundTypeRevision = 'مراجعة قريبة';
  static const roundTypeOldRevision = 'مراجعة بعيدة';
  static const roundTypeTest = 'اختبار';
  static const reciting = 'يتلو الآن';
  static const waiting = 'بانتظار الدور';
  static const selected = 'جاء الدور';
  static const completed = 'تمت التلاوة';
  static const skipped = 'تم التخطي';
  static const optedOut = 'معتذر';
  static const optOutAction = 'الاعتذار عن الدور';
  static String optOutAsked(bool rtl) =>
      rtl ? 'يعتذر عن هذا الدور' : 'Wants to skip this turn';
  static String optOutAccept(bool rtl) => rtl ? 'قبول الاعتذار' : 'Accept';
  static String optOutAcceptNamed(String name, bool rtl) =>
      rtl ? 'قبول اعتذار $name' : "Accept $name's request";
  static String optOutKeep(bool rtl) => rtl ? 'إبقاء الدور' : 'Keep the turn';
  static String optOutKeepNamed(String name, bool rtl) =>
      rtl ? 'إبقاء دور $name' : "Keep $name's turn";
  static const optOutRequesting = 'جارٍ إرسال الاعتذار...';
  static const optOutPending = 'اعتذارك بانتظار موافقة المعلم';
  static const optOutDeclined = 'يبقى دورك محفوظًا لك';
  static const optOutAutoApproved = 'تم اعتماد الاعتذار تلقائيًا';
  static const queueEmptyGuidance = 'سيظهر دورك هنا عندما يجهّز المعلم الجولة.';

  /// How many waiting turns come before the student's own.
  static String studentsBefore(int count, bool rtl) {
    if (!rtl) {
      return switch (count) {
        0 => 'You are next',
        1 => '1 student before you',
        _ => '$count students before you',
      };
    }
    return switch (count) {
      0 => 'أنت التالي',
      1 => 'قبلك طالب واحد',
      2 => 'قبلك طالبان',
      <= 10 => 'قبلك $count طلاب',
      _ => 'قبلك $count طالبًا',
    };
  }

  static String yourTurnNow(bool rtl) => rtl
      ? 'جاء دورك. افتح الميكروفون عندما تكون جاهزًا.'
      : "It's your turn. Open your microphone when you are ready.";
  static String getReady(bool rtl) =>
      rtl ? 'استعد، جاء دورك' : 'Get ready, it is your turn';
  static String turnOnBelow(bool rtl) => rtl
      ? 'افتح الميكروفون من أسفل الشاشة.'
      : 'Turn on your microphone at the bottom.';
  static String beginReciting(bool rtl) => rtl
      ? 'ميكروفونك مفتوح. ابدأ التلاوة.'
      : 'Your microphone is on. You can begin.';
  static String keepListening(bool rtl) =>
      rtl ? 'يمكنك متابعة الاستماع.' : 'You can keep listening.';
  static String inTheCircle(bool rtl) =>
      rtl ? 'أنت في الحلقة الآن' : 'You are in the circle';
  static String youAreReciting(bool rtl) =>
      rtl ? 'دورك الآن' : 'It is your turn now';
  static String yourTurnDone(bool rtl) =>
      rtl ? 'تمت تلاوتك' : 'Your recitation is finished';
  static String yourTurnSkipped(bool rtl) =>
      rtl ? 'تم تخطي دورك' : 'Your turn was skipped';
  static String teacherFinishedRound(bool rtl) =>
      rtl ? 'أنهى المعلم هذه الجولة' : 'The teacher finished this round';
  static String youOptedOut(bool rtl) =>
      rtl ? 'قُبل اعتذارك عن الدور' : 'Your skip request was accepted';
  static String notInRound(bool rtl) =>
      rtl ? 'لست ضمن هذه الجولة' : 'You are not in this round';
  static String recitingNow(String name, bool rtl) =>
      rtl ? 'يتلو الآن: $name' : 'Reciting now: $name';
  static String upNow(String name, bool rtl) =>
      rtl ? 'جاء الدور: $name' : 'Up now: $name';
  static const retryUnavailable =
      'إعادة المحاولة غير متاحة. يمكنك مغادرة الجلسة.';
  static const noParticipants = 'لا يوجد مشاركون حاضرون بعد';

  static String yourPosition(int position) => 'موضعك: $position';
  static String position(int position) => 'الموضع $position';

  /// What the live microphone does, said before its first use (FR-076).
  static List<String> microphoneDisclosure(bool rtl) => rtl
      ? const [
          'يرسل حلقتي صوتك إلى من معك في الجلسة ليسمعوا تلاوتك.',
          'يظل الميكروفون يعمل والهاتف مقفل أو وأنت في تطبيق آخر، حتى تغلقه أو تخرج أو تنتهي الجلسة.',
          'لا يسجل حلقتي الجلسة، ولا يفتح الميكروفون من تلقاء نفسه.',
        ]
      : const [
          'Halaqaty sends your voice to the people in your session so they can hear your recitation.',
          'The microphone keeps working while your phone is locked or you are in another app, until you turn it off, leave, or the session ends.',
          'Halaqaty does not record the session and never turns the microphone on by itself.',
        ];

  static String microphoneAction({required bool isOn, required bool rtl}) =>
      isOn
          ? (rtl ? 'إغلاق الميكروفون' : 'Turn off microphone')
          : (rtl ? 'فتح الميكروفون' : 'Turn on microphone');

  /// Said for as long as the microphone is open, wherever the person looks
  /// in the room (F-020 US4.1).
  static String everyoneHears(bool rtl) => rtl
      ? 'ميكروفونك مفتوح، والجميع يسمعك'
      : 'Your microphone is on. Everyone hears you';

  /// The same at large text, where the full words would fill the room; the
  /// button above it already says that the microphone is on.
  static String everyoneHearsShort(bool rtl) =>
      rtl ? 'الجميع يسمعك' : 'Everyone hears you';

  /// The same while the connection is lost, when nobody may hear.
  static String microphoneIsOn(bool rtl) =>
      rtl ? 'ميكروفونك مفتوح' : 'Your microphone is on';

  /// The bar's short name for [microphoneAction], which is spoken in full.
  static String microphoneShort({required bool isOn, required bool rtl}) => rtl
      ? microphoneAction(isOn: isOn, rtl: true)
      : (isOn ? 'Turn off mic' : 'Turn on mic');

  static String microphoneNotice(MicrophoneNotice notice, bool rtl) =>
      switch (notice) {
        MicrophoneNotice.muted => rtl
            ? 'تم كتم ميكروفونك. يمكنك فتحه مرة أخرى.'
            : 'Your microphone was muted. You can turn it on again.',
        MicrophoneNotice.openFailed => rtl
            ? 'تعذر فتح الميكروفون. حاول مرة أخرى.'
            : 'Could not turn on the microphone. Try again.',
        MicrophoneNotice.permissionDenied => rtl
            ? 'لم يُسمح باستخدام الميكروفون. ما زال بإمكانك الاستماع.'
            : 'Microphone access was not allowed. You can still listen.',
        MicrophoneNotice.permissionPermanentlyDenied => rtl
            ? 'الميكروفون غير مسموح به. اسمح به من إعدادات الهاتف لتتحدث. '
                'ما زال بإمكانك الاستماع.'
            : 'Microphone access is blocked. Allow it in your phone settings '
                'to speak. You can still listen.',
        MicrophoneNotice.interrupted => rtl
            ? 'تم إغلاق ميكروفونك لأن مكالمة أو تطبيقًا آخر استخدم الصوت. '
                'يمكنك فتحه مرة أخرى.'
            : 'Your microphone was turned off because a call or another app '
                'used the audio. You can turn it on again.',
        MicrophoneNotice.voiceMessage => rtl
            ? 'الميكروفون مغلق أثناء الرسالة الصوتية. يمكنك فتحه بعدها.'
            : 'Your microphone is off during the voice message. You can '
                'turn it on when it ends.',
        MicrophoneNotice.opening =>
          rtl ? 'جارٍ فتح الميكروفون…' : 'Turning on your microphone…',
        MicrophoneNotice.closed =>
          rtl ? 'تم إغلاق ميكروفونك' : 'Your microphone was turned off',
        MicrophoneNotice.refusedOffline => rtl
            ? 'لم يُفتح ميكروفونك لأن الاتصال انقطع. '
                'افتحه بعد عودة الاتصال.'
            : 'Your microphone did not turn on because the connection was '
                'lost. Turn it on when you are connected again.',
        MicrophoneNotice.refusedVoiceMessage => rtl
            ? 'لم يُفتح ميكروفونك أثناء الرسالة الصوتية. يمكنك فتحه بعدها.'
            : 'Your microphone did not turn on during the voice message. You '
                'can turn it on when it ends.',
        MicrophoneNotice.refusedAudioInUse => rtl
            ? 'لم يُفتح ميكروفونك لأن مكالمة أو تطبيقًا آخر يستخدم الصوت. '
                'افتحه بعد ذلك.'
            : 'Your microphone did not turn on because a call or another app '
                'is using the audio. Try again when it ends.',
      };

  static String speakRequest(CircleRole role, bool rtl,
      {required bool isMicrophoneOn}) {
    final request = switch (role) {
      CircleRole.teacher =>
        rtl ? 'المعلم يطلب منك التحدث' : 'The teacher is asking you to speak',
      CircleRole.supervisor => rtl
          ? 'المشرف يطلب منك التحدث'
          : 'The supervisor is asking you to speak',
      CircleRole.student ||
      CircleRole.unknown =>
        rtl ? 'مطلوب منك التحدث' : 'You are asked to speak',
    };
    if (!isMicrophoneOn) return request;
    return rtl
        ? '$request. ميكروفونك مفتوح.'
        : '$request. Your microphone is on.';
  }

  static String leaveAction(bool rtl) => rtl ? leave : 'Leave';
  static String chat(bool rtl) => rtl ? 'المحادثة' : 'Chat';
  static String people(bool rtl) => rtl ? 'المشاركون' : 'People';
  static String peopleTitle(int present, bool rtl) =>
      rtl ? 'المشاركون ($present)' : 'People ($present)';
  static String more(bool rtl) => rtl ? 'المزيد' : 'More';
  static String newMessages(bool rtl) => rtl ? 'رسائل جديدة' : 'New messages';
  static String skipRequests(int count, bool rtl,
      {required bool grading, required bool inOrder}) {
    final requests = rtl
        ? switch (count) {
            1 => 'طلب اعتذار واحد',
            2 => 'طلبا اعتذار',
            _ =>
              '$count ${arabicCounted(count, few: 'طلبات', many: 'طلبًا', other: 'طلب')} اعتذار',
          }
        : (count == 1 ? '1 skip request' : '$count skip requests');
    final where = grading
        ? (rtl ? 'بعد حفظ التقييم' : 'after you save the grade')
        : inOrder
            ? (rtl ? 'الرد بجوار الاسم' : 'answer beside the name')
            : (rtl
                ? 'الرد في ترتيب التلاوة'
                : 'answer in the recitation order');
    return '$requests: $where';
  }

  static String noRoundYet(bool rtl) =>
      rtl ? 'لم تبدأ جولة بعد' : 'No round yet';
  static String welcome(bool rtl) => rtl ? 'أهلًا بك' : 'Welcome';
  static String roundFinished(bool rtl) =>
      rtl ? 'انتهت الجولة' : 'Round finished';
  static String countOf(int done, int all, bool rtl) =>
      rtl ? '$done من $all' : '$done of $all';
  static String next(bool rtl) => rtl ? 'التالي' : 'Next';
  static String roundNumber(int number, bool rtl) =>
      rtl ? 'الجولة $number' : 'Round $number';
  static String ready(bool rtl) => rtl ? 'جاهزة' : 'Ready';
  static String waitingForStudents(bool rtl) =>
      rtl ? 'بانتظار الطلاب' : 'Waiting for students';
  static String moreSeats(int count, bool rtl) =>
      rtl ? '+$count آخرون' : '+$count more';
  static String you(bool rtl) => rtl ? 'أنت' : 'You';
  static String continuesWith(String name, bool rtl) =>
      rtl ? 'تستمر الحلقة مع $name' : 'The circle continues with $name';
  static String handsRaised(int count, bool rtl) => rtl
      ? (count == 1 ? 'يد مرفوعة واحدة' : 'الأيدي المرفوعة: $count')
      : (count == 1 ? '1 hand raised' : '$count hands raised');
  static String livePresent(int present, bool rtl) =>
      '${rtl ? 'مباشر' : 'Live'} · ${presentCount(present, rtl)}';
  static String presentCount(int present, bool rtl) => rtl
      ? switch (present) {
          0 => 'لا أحد حاضر',
          1 => 'حاضر واحد',
          2 => 'حاضران',
          _ =>
            '$present ${arabicCounted(present, few: 'حاضرين', many: 'حاضرًا', other: 'حاضر')}',
        }
      : '$present present';
  static String locked(bool rtl) => rtl ? 'الجلسة مقفلة' : 'Session locked';
  static String notStarted(bool rtl) =>
      rtl ? 'لم تبدأ الجلسة بعد' : 'The session has not started';
  static String sessionLive(bool rtl) =>
      rtl ? 'الجلسة مباشرة الآن' : 'The session is live';
  static String enterMicrophoneOff(bool rtl) => rtl
      ? 'تدخل وميكروفونك مغلق حتى تفتحه.'
      : 'You enter with your microphone off until you turn it on.';
  static String entering(bool rtl) =>
      rtl ? 'جارٍ دخول الحلقة...' : 'Entering the circle...';
  static String enteringSlow(bool rtl) => rtl
      ? 'يستغرق الدخول وقتًا أطول من المعتاد...'
      : 'Entering is taking longer than usual...';
  static String enteringStill(bool rtl) => rtl
      ? 'ما زلنا نحاول. يمكنك الانتظار أو الرجوع.'
      : 'Still trying. You can wait or go back.';
  static String goBack(bool rtl) => rtl ? 'رجوع' : 'Go back';
  static String somethingWrongTitle(bool rtl) =>
      rtl ? 'حدث خطأ' : 'Something went wrong';
  static String somethingWrongDetail(bool rtl) =>
      rtl ? 'حاول مرة أخرى بعد قليل.' : 'Try again in a moment.';
  static String microphoneIsOff(bool rtl) =>
      rtl ? 'ميكروفونك مغلق.' : 'Your microphone is off.';
  static String checkInternet(bool rtl) => rtl
      ? 'تحقق من الإنترنت ثم حاول مرة أخرى.'
      : 'Check your internet, then try again.';
  static String tooEarlyTitle(bool rtl) => rtl
      ? 'لم يحن موعد هذه الجلسة بعد'
      : 'This session has not reached its start time yet';
  static String tooEarlyDetail(bool rtl) =>
      rtl ? 'ابدأها عند وقتها.' : 'Start it when it is due.';
  static String removedTitle(bool rtl) =>
      rtl ? 'تمت إزالتك من الجلسة' : 'You were removed from the session';
  static String removedDetail(bool rtl) => rtl
      ? 'تواصل مع معلم الحلقة لمعرفة السبب.'
      : 'Contact the circle teacher to ask why.';
  static String endedForManager(bool rtl) => rtl
      ? 'يمكنك الآن مراجعة الحضور وتصحيحه.'
      : 'You can now review and correct attendance.';
  static String leaveQuestion(bool rtl) =>
      rtl ? 'هل تريد مغادرة الجلسة؟' : 'Leave the session?';
  static String stayInCircle(bool rtl) =>
      rtl ? 'البقاء في الحلقة' : 'Stay in the circle';
  static String leaveSession(bool rtl) =>
      rtl ? 'مغادرة الجلسة' : 'Leave the session';

  static String lastManagerTitle(bool rtl) =>
      rtl ? 'أنت آخر مسؤول في الجلسة' : 'You are the last one in charge';

  static String _studentsPresent(int students, bool rtl) => rtl
      ? switch (students) {
          0 => 'لا يوجد طلاب حاضرون الآن.',
          1 => 'ما زال طالب واحد حاضرًا.',
          2 => 'ما زال طالبان حاضرين.',
          >= 3 && <= 10 => 'ما زال $students طلاب حاضرين.',
          _ => 'ما زال $students طالبًا حاضرين.',
        }
      : switch (students) {
          0 => 'No students are present now.',
          1 => '1 student is still present.',
          _ => '$students students are still present.',
        };

  static String endSessionTitle(bool rtl) =>
      rtl ? 'إنهاء الجلسة للجميع؟' : 'End the session for everyone?';

  static String endSessionMessage(int students, bool rtl) =>
      '${_studentsPresent(students, rtl)} '
      '${rtl ? 'لن يستطيع أحد الرجوع إليها.' : 'Nobody can come back to it.'}';

  static String lastManagerMessage(int students, bool rtl) {
    final present = _studentsPresent(students, rtl);
    if (students == 0) {
      return rtl
          ? '$present إذا غادرت دون إنهاء الجلسة فستنتهي تلقائيًا بعد قليل.'
          : '$present If you leave without ending the session, it will end by '
              'itself shortly.';
    }
    final choice = rtl
        ? 'إذا أنهيت الجلسة فلن يستطيع أحد الرجوع إليها. '
            'وإذا غادرت وحدك فستستمر بدون معلم أو مشرف.'
        : 'If you end the session, nobody can come back to it. If you only '
            'leave, it continues without a teacher or supervisor.';
    return '$present $choice';
  }

  static String waitingForServer(bool rtl) =>
      rtl ? 'لحظة من فضلك...' : 'One moment...';

  static String endForEveryone(bool rtl) =>
      rtl ? 'إنهاء الجلسة للجميع' : 'End for everyone';
  static String leaveOnly(bool rtl) => rtl ? 'مغادرتي فقط' : 'Leave only';

  static String muteNamed(String name, bool rtl) =>
      rtl ? 'كتم $name' : 'Mute $name';
  static String removeNamed(String name, bool rtl) =>
      rtl ? 'إزالة $name' : 'Remove $name';
  static String moreActionsNamed(String name, bool rtl) =>
      rtl ? 'إجراءات أخرى: $name' : 'More actions for $name';
  static String askToSpeak(bool rtl) =>
      rtl ? 'اطلب منه التحدث' : 'Ask to speak';
  static String askToSpeakNamed(String name, bool rtl) =>
      rtl ? 'اطلب من $name التحدث' : 'Ask $name to speak';

  /// Localized label for a contract recitation type.
  static String roundTypeLabel(String value, bool rtl) => switch (value) {
        'new_memorization' =>
          rtl ? roundTypeNewMemorization : 'New memorization',
        'revision' => rtl ? roundTypeRevision : 'Near revision',
        'old_revision' => rtl ? roundTypeOldRevision : 'Far revision',
        'test' => rtl ? roundTypeTest : 'Test',
        _ => unknownValueLabel(rtl),
      };

  /// Localized label for a contract queue-entry status.
  static String entryStatus(String value, bool rtl) => switch (value) {
        'reciting' => rtl ? reciting : 'Reciting',
        'waiting' => rtl ? waiting : 'Waiting',
        'selected' => rtl ? selected : 'Up now',
        'completed' => rtl ? completed : 'Completed',
        'skipped' => rtl ? skipped : 'Skipped',
        'opted_out' => rtl ? optedOut : 'Opted out',
        _ => unknownValueLabel(rtl),
      };

  static String roundPrepared(int number, bool rtl) => rtl
      ? 'تم إعداد الجولة $number، وستبدأ بعد الجولة الحالية.'
      : 'Round $number is ready. It starts after the current round.';

  /// Localized label for a contract grade value (FR-028); never render the
  /// raw enum copy.
  static String gradeLabel(String value, bool rtl) => switch (value) {
        'excellent' => rtl ? 'ممتاز' : 'Excellent',
        'good' => rtl ? 'جيد' : 'Good',
        'acceptable' => rtl ? 'مقبول' : 'Acceptable',
        'needs_review' => rtl ? 'يحتاج مراجعة' : 'Needs review',
        'repeat' => rtl ? 'إعادة' : 'Repeat',
        _ => unknownValueLabel(rtl),
      };
}
