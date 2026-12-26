import 'dart:async';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/direct_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/direct_chat_screen.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_screen.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';

import '../../helpers/stub_auth_notifier.dart';

const _circleId = 'circle-1';
const _meId = 'me-1';
const _otherId = 'other-1';

Future<({String token, String sessionId, String userId})>
    _credentials() async =>
        (token: 'token', sessionId: 'session', userId: _meId);

ChatMessage _message(String id, String content,
        {String senderId = _otherId,
        String senderName = 'Maryam',
        String? circleId = _circleId,
        String? dmPeerId}) =>
    ChatMessage(
      id: id,
      senderId: senderId,
      circleId: circleId,
      dmPeerId: dmPeerId,
      content: content,
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026, 12, 23, 9),
      deliveryStatus: ChatDeliveryStatus.delivered,
      senderName: senderName,
    );

StubAuthNotifier _auth() => StubAuthNotifier(
      initialState: AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session',
        user: BackendUser(
          termsVersion: currentTermsVersion,
          id: _meId,
          firebaseUid: 'fb-me',
          preferredLanguage: 'ar',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ),
    );

/// One fake for the thread and for report and block.
class _Api extends ChatApiClient {
  _Api(this.messages) : super(Dio());

  final List<ChatMessage> messages;
  final reports = <String>[];
  final blockCalls = <String>[];
  final unblockCalls = <String>[];
  var blocked = <ChatBlockedPerson>[];
  var listCalls = 0;
  var directCalls = 0;
  bool fail = false;
  bool failList = false;

  @override
  Future<ChatMessagePage> listMessages(
      {required String token,
      required String sessionId,
      required String circleId,
      int? limit,
      String? before}) async {
    listCalls++;
    return ChatMessagePage(messages: [
      for (final message in messages)
        if (!blocked.any((person) => person.userId == message.senderId)) message
    ], hasMore: false);
  }

  @override
  Future<ChatMessagePage> listDirectMessages(
      {required String token,
      required String sessionId,
      required String userId,
      int? limit,
      String? before}) async {
    directCalls++;
    return ChatMessagePage(messages: messages, hasMore: false);
  }

  @override
  Future<void> markMessagesRead(
      {required String token,
      required String sessionId,
      required String circleId,
      required List<String> messageIds,
      required String idempotencyKey}) async {}

  @override
  Future<void> markDirectMessagesRead(
      {required String token,
      required String sessionId,
      required String userId,
      required List<String> messageIds,
      required String idempotencyKey}) async {}

  @override
  Future<void> reportMessage(
      {required String token,
      required String sessionId,
      required String messageId,
      required ChatReportReason reason,
      String note = ''}) async {
    if (fail) throw StateError('offline');
    reports.add('message:$messageId:${reason.wire}:$note');
  }

  @override
  Future<void> reportPerson(
      {required String token,
      required String sessionId,
      required String userId,
      required ChatReportReason reason,
      String note = ''}) async {
    if (fail) throw StateError('offline');
    reports.add('person:$userId:${reason.wire}:$note');
  }

  @override
  Future<List<ChatBlockedPerson>> listBlocks(
      {required String token, required String sessionId}) async {
    if (failList) throw StateError('offline');
    return blocked;
  }

  @override
  Future<void> blockUser(
      {required String token,
      required String sessionId,
      required String userId}) async {
    if (fail) throw StateError('offline');
    blockCalls.add(userId);
    blocked = [ChatBlockedPerson(userId: userId, displayName: 'Maryam')];
  }

  @override
  Future<void> unblockUser(
      {required String token,
      required String sessionId,
      required String userId}) async {
    unblockCalls.add(userId);
    blocked = [];
  }
}

class _NoDiscovery extends Fake implements ChatDiscoveryApi {}

class _Realtime implements ChatRealtimeClient, ChatRealtimePresenceClient {
  @override
  Stream<ChatRealtimeEvent> circleChatEvents(String circleId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Stream<ChatRealtimeEvent> directChatEvents(String peerId,
          {required String token, required String backendSessionId}) =>
      const Stream.empty();

  @override
  Future<void> sendTyping(
      {String? circleId, String? dmPeerId, required bool isTyping}) async {}

  @override
  Future<void> dispose() async {}
}

/// Reopening a chat first cancels its realtime subscription, which finishes
/// outside the test's fake clock, so the reload gets a moment of real time.
Future<void> _settleReload(WidgetTester tester) async {
  await tester.pump();
  await tester
      .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  await tester.pumpAndSettle();
}

Future<void> _pumpGroup(
    WidgetTester tester, _Api api, TextDirection direction) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => _auth()),
      groupChatControllerProvider(_circleId).overrideWith(
          (_) => GroupChatController(api, _credentials, realtime: _Realtime())),
      chatSafetyControllerProvider
          .overrideWith((_) => ChatSafetyController(api, _credentials)),
    ],
    child: MaterialApp(
      // Sheets, dialogs and menus open above home, so the direction wraps
      // the whole app, as the app's locale does.
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: const GroupChatScreen(circleId: _circleId, circleName: 'حلقة'),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpDirect(
    WidgetTester tester, _Api api, TextDirection direction) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => _auth()),
      directChatControllerProvider(_otherId).overrideWith((_) =>
          DirectChatController(api, _credentials, realtime: _Realtime())),
      chatSafetyControllerProvider
          .overrideWith((_) => ChatSafetyController(api, _credentials)),
    ],
    child: MaterialApp(
      // Sheets, dialogs and menus open above home, so the direction wraps
      // the whole app, as the app's locale does.
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: const DirectChatScreen(peerId: _otherId),
    ),
  ));
  await tester.pumpAndSettle();
}

class _FirebaseAuth extends Fake implements firebase.FirebaseAuth {
  @override
  final firebase.User currentUser = _FirebaseUser();
}

class _FirebaseUser extends Fake implements firebase.User {
  @override
  String get uid => 'fb-me';

  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
}

void main() {
  for (final (name, chat) in [
    ('group', const GroupChatScreen(circleId: _circleId)),
    ('direct', const DirectChatScreen(peerId: _otherId)),
  ]) {
    testWidgets(
        'a $name chat opened after an offline start loads once the user is known',
        (tester) async {
      final auth = StubAuthNotifier()..becomeAuthenticated('session');
      final api = _Api([_message('m1', 'السلام عليكم')])
        ..blocked = [
          const ChatBlockedPerson(userId: 'blocked-1', displayName: 'Huda')
        ];
      FlutterSecureStorage.setMockInitialValues({});
      await tester.pumpWidget(ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => auth),
          firebaseAuthProvider.overrideWithValue(_FirebaseAuth()),
          chatApiClientProvider.overrideWithValue(api),
          chatRealtimeClientProvider.overrideWithValue(_Realtime()),
          circleMembersProvider(_circleId).overrideWith((_) async => []),
          chatDiscoveryControllerProvider.overrideWith(
              (_, __) => ChatDiscoveryController(_NoDiscovery(), _credentials)),
        ],
        child: MaterialApp(home: chat),
      ));
      await tester.pumpAndSettle();
      expect(find.text('السلام عليكم'), findsNothing);

      auth.learnUser(_auth().state.user!);
      await _settleReload(tester);

      expect(find.text('السلام عليكم'), findsOneWidget);
      final container = ProviderScope.containerOf(
          tester.element(find.byType(chat.runtimeType)));
      expect(
          container.read(chatSafetyControllerProvider).isBlocked('blocked-1'),
          isTrue);
    });
  }

  testWidgets('an open list of blocked people loads once the user is known',
      (tester) async {
    final auth = StubAuthNotifier()..becomeAuthenticated('session');
    final api = _Api([])
      ..blocked = [
        const ChatBlockedPerson(userId: 'blocked-1', displayName: 'Huda')
      ];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        authControllerProvider.overrideWith((_) => auth),
        firebaseAuthProvider.overrideWithValue(_FirebaseAuth()),
        chatApiClientProvider.overrideWithValue(api),
      ],
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showChatBlockedList(context),
            child: const Text('open'),
          ),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Huda'), findsNothing);

    auth.learnUser(_auth().state.user!);
    await tester.pumpAndSettle();

    expect(find.text('Huda'), findsOneWidget);
  });

  setUp(() {
    // The composer's voice recorder talks to its plugin; tests have none.
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('com.llfbandit.record/messages'),
            (_) async => null);
  });

  test('T102: the note limit counts code points, as the server does', () {
    const formatter = CodePointLimitFormatter(3);
    const before = TextEditingValue(text: 'بِسْ');
    // Four code points: two letters and two marks.
    expect('بِسْ'.runes.length, 4);
    expect(
        formatter
            .formatEditUpdate(const TextEditingValue(text: 'بِ'),
                const TextEditingValue(text: 'بِس'))
            .text,
        'بِس');
    expect(
        formatter
            .formatEditUpdate(const TextEditingValue(text: 'بِس'), before)
            .text,
        'بِس');
  });

  for (final rtl in [true, false]) {
    final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
    final name = direction.name;

    testWidgets(
        'T102: a long press on someone else\'s message reports it ($name)',
        (tester) async {
      final api = _Api([_message('m1', 'رسالة مسيئة')]);
      await _pumpGroup(tester, api, direction);

      await tester.longPress(find.text('رسالة مسيئة'));
      await tester.pumpAndSettle();
      for (final item in rtl
          ? ['رد', 'الإبلاغ عن الرسالة', 'الإبلاغ عن هذا الشخص', 'حظر Maryam']
          : ['Reply', 'Report message', 'Report this person', 'Block Maryam']) {
        expect(find.text(item), findsOneWidget, reason: item);
      }
      await tester
          .tap(find.text(rtl ? 'الإبلاغ عن الرسالة' : 'Report message'));
      await tester.pumpAndSettle();

      final send = find.widgetWithText(
          FilledButton, rtl ? 'إرسال البلاغ' : 'Send report');
      expect(tester.widget<FilledButton>(send).onPressed, isNull,
          reason: 'a reason must be chosen first');
      await tester
          .tap(find.text(rtl ? 'إساءة أو تحرش' : 'Abuse or harassment'));
      await tester.enterText(find.byType(TextField).last, ' يسب ');
      await tester.pumpAndSettle();
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(api.reports, ['message:m1:harassment: يسب ']);
      expect(
          find.text(
              rtl ? 'تم إرسال البلاغ، شكرًا لك' : 'Report sent. Thank you.'),
          findsOneWidget);
    });

    testWidgets(
        'T102: blocking asks first, then hides the person\'s messages ($name)',
        (tester) async {
      final api = _Api([
        _message('m1', 'من مريم'),
        _message('m2', 'من المعلم', senderId: 'teacher', senderName: 'Ahmad'),
      ]);
      await _pumpGroup(tester, api, direction);

      await tester.longPress(find.text('من مريم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'حظر Maryam' : 'Block Maryam'));
      await tester.pumpAndSettle();
      expect(
          find.textContaining(rtl ? 'لا يُخبَر بالحظر' : 'They are not told'),
          findsOneWidget);
      await tester
          .tap(find.widgetWithText(FilledButton, rtl ? 'حظر' : 'Block'));
      await tester.pumpAndSettle();

      expect(api.blockCalls, [_otherId]);
      expect(find.text('من مريم'), findsNothing);
      expect(find.text('من المعلم'), findsOneWidget);

      // The blocked list in the bar unblocks, and the thread reloads.
      final reloadsBefore = api.listCalls;
      await tester.tap(find.byTooltip(rtl ? 'المحظورون' : 'Blocked people'));
      await tester.pumpAndSettle();
      expect(find.text('Maryam'), findsOneWidget);
      await tester.tap(find.text(rtl ? 'إلغاء الحظر' : 'Unblock'));
      await _settleReload(tester);
      expect(api.unblockCalls, [_otherId]);
      expect(api.listCalls, greaterThan(reloadsBefore));
      expect(find.text(rtl ? 'لم تحظر أحدًا' : "You haven't blocked anyone"),
          findsOneWidget);
    });

    testWidgets('T102: a failed block says so and hides nothing ($name)',
        (tester) async {
      final api = _Api([_message('m1', 'من مريم')])..fail = true;
      await _pumpGroup(tester, api, direction);
      await tester.longPress(find.text('من مريم'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'حظر Maryam' : 'Block Maryam'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(FilledButton, rtl ? 'حظر' : 'Block'));
      await tester.pumpAndSettle();
      expect(find.text('من مريم'), findsOneWidget);
      expect(
          find.text(rtl
              ? 'تعذر تنفيذ الإجراء، حاول مرة أخرى'
              : 'That did not work. Try again.'),
          findsOneWidget);
    });

    testWidgets('T102: a long press on one\'s own message only replies ($name)',
        (tester) async {
      final api =
          _Api([_message('m1', 'رسالتي', senderId: _meId, senderName: 'Me')]);
      await _pumpGroup(tester, api, direction);
      await tester.longPress(find.text('رسالتي'));
      await tester.pumpAndSettle();
      expect(find.text(rtl ? 'الإبلاغ عن الرسالة' : 'Report message'),
          findsNothing);
      expect(
          find.byTooltip(rtl ? 'إلغاء الرد' : 'Cancel reply'), findsOneWidget);
    });

    testWidgets(
        'T102: direct chat reports and blocks the peer from the bar ($name)',
        (tester) async {
      final api = _Api([
        _message('d1', 'سلام', circleId: null, dmPeerId: _meId),
      ]);
      await _pumpDirect(tester, api, direction);

      await tester.tap(find.byTooltip(rtl ? 'خيارات' : 'More options'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.text(rtl ? 'الإبلاغ عن هذا الشخص' : 'Report this person'));
      await tester.pumpAndSettle();
      expect(find.text(rtl ? 'الإبلاغ عن Maryam' : 'Report Maryam'),
          findsOneWidget);
      await tester.tap(find.text(rtl ? 'رسائل مزعجة' : 'Spam'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'إرسال البلاغ' : 'Send report'));
      await tester.pumpAndSettle();
      expect(api.reports, ['person:$_otherId:spam:']);

      await tester.tap(find.byTooltip(rtl ? 'خيارات' : 'More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(rtl ? 'حظر Maryam' : 'Block Maryam'));
      await tester.pumpAndSettle();
      await tester
          .tap(find.widgetWithText(FilledButton, rtl ? 'حظر' : 'Block'));
      await tester.pumpAndSettle();
      expect(find.text('سلام'), findsNothing);
      expect(
          find.text(rtl
              ? 'حظرت هذا الشخص، فلا تصل الرسائل بينكما.'
              : 'You blocked this person, so no messages pass between you.'),
          findsOneWidget);

      final opensBefore = api.directCalls;
      await tester.tap(
          find.widgetWithText(OutlinedButton, rtl ? 'إلغاء الحظر' : 'Unblock'));
      await _settleReload(tester);
      expect(api.unblockCalls, [_otherId]);
      expect(api.directCalls, greaterThan(opensBefore));
      expect(find.text('سلام'), findsOneWidget);
    });
    testWidgets('T102: the blocked list says when it could not load ($name)',
        (tester) async {
      final api = _Api([_message('m1', 'من مريم')])..failList = true;
      await _pumpGroup(tester, api, direction);
      await tester.tap(find.byTooltip(rtl ? 'المحظورون' : 'Blocked people'));
      await tester.pumpAndSettle();
      expect(
          find.text(rtl
              ? 'تعذر تحميل قائمة المحظورين'
              : 'Could not load the blocked list.'),
          findsOneWidget);
      expect(find.text(rtl ? 'لم تحظر أحدًا' : "You haven't blocked anyone"),
          findsNothing);

      api
        ..failList = false
        ..blocked = [
          const ChatBlockedPerson(userId: _otherId, displayName: 'Maryam')
        ];
      await tester.tap(find.text(rtl ? 'إعادة المحاولة' : 'Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Maryam'), findsOneWidget);
    });
  }
}
