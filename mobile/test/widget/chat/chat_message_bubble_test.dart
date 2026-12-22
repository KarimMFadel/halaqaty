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
}
