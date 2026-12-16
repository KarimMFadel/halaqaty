import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_widgets.dart';

void main() {
  for (final theme in [halaqatyLightTheme(), halaqatyDarkTheme()]) {
    for (final isOwn in [true, false]) {
      testWidgets(
          'pin icon has sufficient contrast on ${theme.brightness} '
          '${isOwn ? 'own' : 'other'} message', (tester) async {
        final message = ChatMessage(
          id: 'm1',
          senderId: 'me',
          circleId: 'c',
          content: 'Message',
          type: ChatMessageType.text,
          sentAt: DateTime.utc(2026),
          deliveryStatus: ChatDeliveryStatus.delivered,
        );
        await tester.pumpWidget(MaterialApp(
          theme: theme,
          home: Scaffold(
              body: ChatMessageBubble(
            message: message,
            isOwn: isOwn,
            onTogglePin: () {},
          )),
        ));
        final icon = find.byIcon(Icons.push_pin_outlined);
        final foreground = IconTheme.of(tester.element(icon)).color!;
        final background = isOwn
            ? theme.colorScheme.primaryContainer
            : theme.colorScheme.surfaceContainerHighest;
        final luminances = [
          foreground.computeLuminance(),
          background.computeLuminance()
        ]..sort();
        expect((luminances.last + 0.05) / (luminances.first + 0.05),
            greaterThanOrEqualTo(3.0));
      });
    }
  }

  testWidgets('delete action is localized, accessible, and at least 44dp',
      (tester) async {
    final message = ChatMessage(
      id: 'm1',
      senderId: 'me',
      circleId: 'c',
      content: 'رسالة',
      type: ChatMessageType.text,
      sentAt: DateTime.utc(2026),
      deliveryStatus: ChatDeliveryStatus.delivered,
    );
    await tester.pumpWidget(MaterialApp(
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: ChatMessageBubble(
            message: message, isOwn: true, canDelete: true, onDelete: () {}),
      ),
    ));

    final action = find.bySemanticsLabel('حذف الرسالة');
    expect(action, findsOneWidget);
    expect(tester.getSize(action).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(action).height, greaterThanOrEqualTo(44));
  });
}
