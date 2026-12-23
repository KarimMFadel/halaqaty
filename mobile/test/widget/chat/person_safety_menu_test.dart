import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';

const _personId = 'other-1';

Future<({String token, String sessionId, String userId})>
    _credentials() async =>
        (token: 'token', sessionId: 'session', userId: 'me-1');

class _Api extends ChatApiClient {
  _Api() : super(Dio());

  final reports = <String>[];
  final blockCalls = <String>[];
  final unblockCalls = <String>[];
  var blocked = <ChatBlockedPerson>[];

  @override
  Future<void> reportPerson(
      {required String token,
      required String sessionId,
      required String userId,
      required ChatReportReason reason,
      String note = ''}) async {
    reports.add('person:$userId:${reason.wire}:$note');
  }

  @override
  Future<List<ChatBlockedPerson>> listBlocks(
          {required String token, required String sessionId}) async =>
      blocked;

  @override
  Future<void> blockUser(
      {required String token,
      required String sessionId,
      required String userId}) async {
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

Future<void> _pump(
    WidgetTester tester, _Api api, TextDirection direction) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [
      chatSafetyControllerProvider
          .overrideWith((_) => ChatSafetyController(api, _credentials)),
    ],
    child: MaterialApp(
      builder: (context, child) =>
          Directionality(textDirection: direction, child: child!),
      home: const Scaffold(
        body: Center(
          child:
              ChatPersonSafetyMenu(personId: _personId, personName: 'Maryam'),
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final rtl in [true, false]) {
    final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
    final labels = ChatSafetyLabels(rtl);
    final name = rtl ? 'Arabic' : 'English';

    testWidgets('T104: the person menu reports the person ($name)',
        (tester) async {
      final api = _Api();
      await _pump(tester, api, direction);

      await tester.tap(find.byKey(const Key('personSafetyMenu-$_personId')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.reportPerson));
      await tester.pumpAndSettle();

      expect(find.text(labels.reportPersonTitle('Maryam')), findsOneWidget);
      await tester.tap(find.text(labels.reason(ChatReportReason.harassment)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.sendReport));
      await tester.pumpAndSettle();

      expect(api.reports, ['person:$_personId:harassment:']);
      expect(find.text(labels.reportSent), findsOneWidget);
    });

    testWidgets('T104: the person menu blocks, then offers unblock ($name)',
        (tester) async {
      final api = _Api();
      await _pump(tester, api, direction);

      await tester.tap(find.byKey(const Key('personSafetyMenu-$_personId')));
      await tester.pumpAndSettle();
      expect(find.text(labels.unblock), findsNothing);
      await tester.tap(find.text(labels.block('Maryam')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(labels.confirmBlock));
      await tester.pumpAndSettle();
      expect(api.blockCalls, [_personId]);
      expect(find.text(labels.blocked), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('personSafetyMenu-$_personId')));
      await tester.pumpAndSettle();
      expect(find.text(labels.block('Maryam')), findsNothing);
      await tester.tap(find.text(labels.unblock));
      await tester.pumpAndSettle();
      expect(api.unblockCalls, [_personId]);
      expect(find.text(labels.unblocked), findsOneWidget);
    });
  }
}
