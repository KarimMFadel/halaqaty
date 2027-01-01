import 'package:halaqaty_mobile/core/audio/live_room_standing.dart';

/// The words of a live session's notification, in both languages. Karim
/// approved the Arabic on 2026-12-24
/// (`docs/engineering/design/lock-screen-microphone-study.md`, section 4); the
/// English is in the F-020 plan.
abstract final class LiveRoomWords {
  /// The notification channel's name in the phone's settings.
  static String channel(bool arabic) =>
      arabic ? 'الجلسة المباشرة' : 'Live session';

  static String title(LiveRoomNotice notice, bool arabic) =>
      switch (notice.standing) {
        LiveRoomStanding.reconnecting =>
          arabic ? 'جارٍ إعادة الاتصال' : 'Reconnecting…',
        LiveRoomStanding.disconnected =>
          arabic ? 'انقطع الاتصال' : 'Connection lost',
        LiveRoomStanding.askedByTeacher => arabic
            ? 'المعلم يطلب منك التحدث'
            : 'The teacher is asking you to speak',
        LiveRoomStanding.askedBySupervisor => arabic
            ? 'المشرف يطلب منك التحدث'
            : 'The supervisor is asking you to speak',
        LiveRoomStanding.asked =>
          arabic ? 'مطلوب منك التحدث' : 'You are asked to speak',
        LiveRoomStanding.reciting =>
          arabic ? 'دورك الآن' : 'It is your turn now',
        LiveRoomStanding.chosen =>
          arabic ? 'استعد، جاء دورك' : 'Get ready, it is your turn',
        LiveRoomStanding.next => arabic ? 'أنت التالي' : 'You are next',
        // These two end when the microphone opens.
        _ when notice.microphoneOpen =>
          arabic ? 'ميكروفونك مفتوح' : 'Your microphone is on',
        LiveRoomStanding.muted =>
          arabic ? 'تم كتم ميكروفونك' : 'Your microphone was muted',
        LiveRoomStanding.audioTaken =>
          arabic ? 'تم إغلاق ميكروفونك' : 'Your microphone was turned off',
        LiveRoomStanding.listening =>
          arabic ? 'أنت في الجلسة' : 'You are in the session',
      };

  static String text(LiveRoomNotice notice, bool arabic) {
    final standing = notice.standing;
    if (notice.microphoneOpen) {
      return switch (standing) {
        LiveRoomStanding.muted ||
        LiveRoomStanding.audioTaken ||
        LiveRoomStanding.listening =>
          arabic
              ? 'المشاركون في الجلسة يسمعونك.'
              : 'People in the session can hear you.',
        _ => arabic ? 'ميكروفونك مفتوح.' : 'Your microphone is on.',
      };
    }
    final voice = arabic
        ? 'الميكروفون مغلق أثناء الرسالة الصوتية.'
        : 'Your microphone is off during the voice message.';
    return switch (standing) {
      LiveRoomStanding.reconnecting =>
        arabic ? 'ميكروفونك مغلق.' : 'Your microphone is off.',
      LiveRoomStanding.disconnected =>
        arabic ? 'المس هنا لفتح الجلسة.' : 'Tap here to open the session.',
      _ when notice.voiceMessage => voice,
      LiveRoomStanding.askedByTeacher ||
      LiveRoomStanding.askedBySupervisor ||
      LiveRoomStanding.asked =>
        arabic
            ? 'ميكروفونك مغلق. افتحه لتتحدث.'
            : 'Your microphone is off. Turn it on to speak.',
      LiveRoomStanding.reciting => arabic
          ? 'ميكروفونك مغلق. افتحه لتبدأ التلاوة.'
          : 'Your microphone is off. Turn it on to recite.',
      LiveRoomStanding.chosen => arabic
          ? 'ميكروفونك مغلق. افتحه عندما تكون جاهزًا.'
          : 'Your microphone is off. Turn it on when you are ready.',
      LiveRoomStanding.next =>
        arabic ? 'استعد، دورك قريب.' : 'Get ready, your turn is coming up.',
      LiveRoomStanding.muted =>
        arabic ? 'يمكنك فتحه مرة أخرى.' : 'You can turn it on again.',
      LiveRoomStanding.audioTaken => arabic
          ? 'مكالمة أو تطبيق آخر استخدم الصوت.'
          : 'A call or another app used the audio.',
      LiveRoomStanding.listening => arabic
          ? 'ميكروفونك مغلق، والاستماع مستمر.'
          : 'Your microphone is off. You can still listen.',
    };
  }

  static String button(LiveRoomCommand command, bool arabic) =>
      command == LiveRoomCommand.close
          ? (arabic ? 'إغلاق الميكروفون' : 'Turn off microphone')
          : (arabic ? 'فتح الميكروفون' : 'Turn on microphone');
}
