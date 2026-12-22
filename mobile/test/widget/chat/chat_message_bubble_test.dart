import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_widgets.dart';

ChatMessage _message({
  String? senderName,
  ChatReplyPreviewProjection? reply,
}) =>
    ChatMessage(
      id: 'm1',
      senderId: 'sender',
      circleId: 'c',
      content: 'رسالة',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026),
      deliveryStatus: ChatDeliveryStatus.delivered,
      senderName: senderName,
      replyToId: reply?.id,
      replyPreview: reply,
    );

Widget _host(TextDirection direction, Widget child) => MaterialApp(
      home: Directionality(
        textDirection: direction,
        child: Scaffold(body: child),
      ),
    );

void main() {
  for (final (direction, member) in [
    (TextDirection.rtl, 'عضو'),
    (TextDirection.ltr, 'Member'),
  ]) {
    group('T099 ${direction.name}', () {
      testWidgets('a named sender is shown by name', (tester) async {
        await tester.pumpWidget(_host(
            direction,
            ChatMessageBubble(
                message: _message(senderName: 'فاطمة'), isOwn: false)));
        expect(find.text('فاطمة'), findsOneWidget);
        expect(find.text(member), findsNothing);
      });

      testWidgets('an unnamed sender is a Member', (tester) async {
        await tester.pumpWidget(_host(
            direction, ChatMessageBubble(message: _message(), isOwn: false)));
        expect(find.text(member), findsOneWidget);
      });

      testWidgets('a reply quotes its target with the target sender name',
          (tester) async {
        await tester.pumpWidget(_host(
          direction,
          ChatMessageBubble(
            message: _message(
              senderName: 'فاطمة',
              reply: const ChatReplyPreviewProjection(
                id: 'target',
                senderName: 'أحمد',
                preview: 'السلام عليكم',
                deleted: false,
              ),
            ),
            isOwn: false,
          ),
        ));
        expect(find.text('أحمد'), findsOneWidget);
        expect(find.text('السلام عليكم'), findsOneWidget);
      });

      testWidgets('a reply to an unnamed person quotes a Member',
          (tester) async {
        await tester.pumpWidget(_host(
          direction,
          ChatMessageBubble(
            message: _message(
              senderName: 'فاطمة',
              reply: const ChatReplyPreviewProjection(
                id: 'target',
                senderName: '',
                preview: 'نص',
                deleted: false,
              ),
            ),
            isOwn: true,
          ),
        ));
        expect(find.text(member), findsOneWidget);
      });
    });
  }

  for (final (direction, readBy) in [
    (TextDirection.rtl, 'قرأها'),
    (TextDirection.ltr, 'Read by'),
  ]) {
    group('T101 ${direction.name}', () {
      final readers = [
        ChatReader(name: 'فاطمة', readAt: DateTime.utc(2026, 9, 3, 9, 5)),
        ChatReader(name: 'أحمد', readAt: DateTime.utc(2026, 9, 3, 9, 7)),
      ];

      testWidgets('the sender opens a small list of who read it and when',
          (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(_host(
            direction,
            ChatMessageBubble(
                message: _message(), isOwn: true, readers: readers)));
        final button = find.bySemanticsLabel(readBy);
        expect(button, findsOneWidget);
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
        expect(find.textContaining('فاطمة'), findsNothing);

        await tester.tap(button);
        await tester.pumpAndSettle();
        expect(find.textContaining('فاطمة · '), findsOneWidget);
        expect(find.textContaining('أحمد · '), findsOneWidget);
        expect(
          tester.getTopLeft(find.textContaining('فاطمة · ')).dy,
          lessThan(tester.getTopLeft(find.textContaining('أحمد · ')).dy),
        );

        // A tap anywhere else closes the list.
        await tester.tapAt(const Offset(5, 5));
        await tester.pumpAndSettle();
        expect(find.textContaining('فاطمة · '), findsNothing);
        semantics.dispose();
      });

      testWidgets('nobody else sees who read a message', (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(_host(
            direction,
            ChatMessageBubble(
                message: _message(), isOwn: false, readers: readers)));
        expect(find.bySemanticsLabel(readBy), findsNothing);
        semantics.dispose();
      });
    });
  }
}
