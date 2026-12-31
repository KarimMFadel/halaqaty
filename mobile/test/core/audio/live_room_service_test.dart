import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/core/audio/live_room_words.dart';

const _methods = MethodChannel('halaqaty/live_room_service');
const _presses = EventChannel('halaqaty/live_room_presses');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  group('the approved words (study, section 4)', () {
    for (final (standing, title, text, english, englishText) in [
      (
        LiveRoomStanding.reconnecting,
        'جارٍ إعادة الاتصال',
        'ميكروفونك مغلق.',
        'Reconnecting…',
        'Your microphone is off.'
      ),
      (
        LiveRoomStanding.disconnected,
        'انقطع الاتصال',
        'المس هنا لفتح الجلسة.',
        'Connection lost',
        'Tap here to open the session.'
      ),
      (
        LiveRoomStanding.askedByTeacher,
        'المعلم يطلب منك التحدث',
        'ميكروفونك مغلق. افتحه لتتحدث.',
        'The teacher is asking you to speak',
        'Your microphone is off. Turn it on to speak.'
      ),
      (
        LiveRoomStanding.askedBySupervisor,
        'المشرف يطلب منك التحدث',
        'ميكروفونك مغلق. افتحه لتتحدث.',
        'The supervisor is asking you to speak',
        'Your microphone is off. Turn it on to speak.'
      ),
      (
        LiveRoomStanding.asked,
        'مطلوب منك التحدث',
        'ميكروفونك مغلق. افتحه لتتحدث.',
        'You are asked to speak',
        'Your microphone is off. Turn it on to speak.'
      ),
      (
        LiveRoomStanding.reciting,
        'دورك الآن',
        'ميكروفونك مغلق. افتحه لتبدأ التلاوة.',
        'It is your turn now',
        'Your microphone is off. Turn it on to recite.'
      ),
      (
        LiveRoomStanding.chosen,
        'استعد، جاء دورك',
        'ميكروفونك مغلق. افتحه عندما تكون جاهزًا.',
        'Get ready, it is your turn',
        'Your microphone is off. Turn it on when you are ready.'
      ),
      (
        LiveRoomStanding.next,
        'أنت التالي',
        'استعد، دورك قريب.',
        'You are next',
        'Get ready, your turn is coming up.'
      ),
      (
        LiveRoomStanding.muted,
        'تم كتم ميكروفونك',
        'يمكنك فتحه مرة أخرى.',
        'Your microphone was muted',
        'You can turn it on again.'
      ),
      (
        LiveRoomStanding.audioTaken,
        'تم إغلاق ميكروفونك',
        'مكالمة أو تطبيق آخر استخدم الصوت.',
        'Your microphone was turned off',
        'A call or another app used the audio.'
      ),
      (
        LiveRoomStanding.listening,
        'أنت في الجلسة',
        'ميكروفونك مغلق، والاستماع مستمر.',
        'You are in the session',
        'Your microphone is off. You can still listen.'
      ),
    ]) {
      test(standing.name, () {
        final closed = _notice(standing: standing);
        expect(LiveRoomWords.title(closed, true), title);
        expect(LiveRoomWords.text(closed, true), text);
        expect(LiveRoomWords.title(closed, false), english);
        expect(LiveRoomWords.text(closed, false), englishText);
      });
    }

    test('an open microphone is said in every state', () {
      for (final standing in LiveRoomStanding.values) {
        final open = _notice(standing: standing, microphoneOpen: true);
        final said = '${LiveRoomWords.title(open, true)} '
            '${LiveRoomWords.text(open, true)}';
        expect(said, contains('ميكروفونك مفتوح'), reason: standing.name);
        final english = '${LiveRoomWords.title(open, false)} '
            '${LiveRoomWords.text(open, false)}';
        expect(english, contains('Your microphone is on'),
            reason: standing.name);
      }
      final listening = _notice(microphoneOpen: true);
      expect(
          LiveRoomWords.text(listening, true), 'المشاركون في الجلسة يسمعونك.');
    });

    test('a voice message replaces the text, except without a connection', () {
      const voice = 'الميكروفون مغلق أثناء الرسالة الصوتية.';
      for (final standing in LiveRoomStanding.values) {
        final text = LiveRoomWords.text(
            _notice(standing: standing, voiceMessage: true), true);
        final isOffline = standing == LiveRoomStanding.reconnecting ||
            standing == LiveRoomStanding.disconnected;
        expect(text == voice, !isOffline, reason: standing.name);
      }
    });
  });

  group('over the channels', () {
    late List<MethodCall> calls;
    late Object? Function(MethodCall) answer;

    setUp(() {
      calls = [];
      answer = (_) => true;
      messenger.setMockMethodCallHandler(_methods, (call) async {
        calls.add(call);
        return answer(call);
      });
      addTearDown(() => messenger.setMockMethodCallHandler(_methods, null));
    });

    test('says everything the phone needs, in the chosen language', () async {
      final service = PlatformLiveRoomService(isArabic: () => true);
      expect(await service.show(_notice(button: LiveRoomCommand.open)), isTrue);
      expect(calls.single.method, 'show');
      expect(calls.single.arguments, {
        'sessionId': 'session-1',
        'microphoneOpen': false,
        'channelName': 'الجلسة المباشرة',
        'title': 'أنت في الجلسة',
        'text': 'ميكروفونك مغلق، والاستماع مستمر.',
        'button': 'open',
        'buttonLabel': 'فتح الميكروفون',
      });
    });

    test('a phone that refuses keeps nothing', () async {
      final service = PlatformLiveRoomService(isArabic: () => true);
      answer = (_) => throw PlatformException(code: 'refused');
      expect(await service.show(_notice()), isFalse);
      messenger.setMockMethodCallHandler(_methods, null);
      expect(await service.show(_notice()), isFalse);
    });

    test('a new language says the same again, only while it is shown',
        () async {
      final container = ProviderContainer(overrides: [
        platformLocaleProvider.overrideWithValue(const Locale('ar')),
      ]);
      addTearDown(container.dispose);
      final service = container.read(liveRoomServiceProvider);
      final locale = container.read(appLocaleControllerProvider.notifier);

      locale.selectLanguage('en');
      await pumpEventQueue();
      expect(calls, isEmpty);

      await service.show(_notice(standing: LiveRoomStanding.next));
      locale.selectLanguage('ar');
      await pumpEventQueue();
      expect(calls.map((call) => call.method), ['show', 'update']);
      expect((calls.first.arguments as Map)['title'], 'You are next');
      expect((calls.last.arguments as Map)['title'], 'أنت التالي');

      await service.stop();
      locale.selectLanguage('en');
      await pumpEventQueue();
      expect(calls.last.method, 'stop');
    });

    test('reads presses and ignores anything else', () async {
      messenger.setMockStreamHandler(_presses,
          MockStreamHandler.inline(onListen: (_, events) {
        events
          ..success({'command': 'open', 'sessionId': 'session-1'})
          ..success({'command': 'mute', 'sessionId': 'session-1'})
          ..success({'command': 'close'})
          ..success('open')
          ..success({'command': 'show', 'sessionId': 'session-1'})
          ..endOfStream();
      }));
      addTearDown(() => messenger.setMockStreamHandler(_presses, null));
      final presses =
          await PlatformLiveRoomService(isArabic: () => true).presses.toList();
      expect(presses, [
        (command: LiveRoomCommand.open, sessionId: 'session-1'),
        (command: LiveRoomCommand.show, sessionId: 'session-1'),
      ]);
    });
  });
}

LiveRoomNotice _notice({
  LiveRoomStanding standing = LiveRoomStanding.listening,
  bool microphoneOpen = false,
  bool voiceMessage = false,
  LiveRoomCommand? button,
}) =>
    LiveRoomNotice(
      sessionId: 'session-1',
      standing: standing,
      microphoneOpen: microphoneOpen,
      voiceMessage: voiceMessage,
      button: button,
    );
