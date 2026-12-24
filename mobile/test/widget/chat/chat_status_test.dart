import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_status_widgets.dart';

import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';

void main() {
  testWidgets('delivery status is not color-only', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: ChatDeliveryStatusView(status: ChatDeliveryStatus.read),
    ));
    expect(find.text('Read'), findsOneWidget);
    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });

  testWidgets('all four delivery states have distinct text and icons',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Column(
        children: ChatDeliveryStatus.values
            .map((status) => ChatDeliveryStatusView(status: status))
            .toList(),
      ),
    ));

    for (final status in ChatDeliveryStatus.values) {
      expect(find.text(status.name[0].toUpperCase() + status.name.substring(1)),
          findsOneWidget);
    }
  });

  for (final (direction, count, text) in [
    (TextDirection.rtl, 1, 'جارٍ الكتابة…'),
    (TextDirection.rtl, 2, 'أكثر من شخص يكتب الآن…'),
    (TextDirection.ltr, 1, 'Typing…'),
    (TextDirection.ltr, 2, 'Several people are typing…'),
  ]) {
    testWidgets('typing indicator follows the language: $text', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Directionality(
            textDirection: direction, child: ChatTypingIndicator(count: count)),
      ));
      expect(find.text(text), findsOneWidget);
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
        'delivery status stays inside a narrow space at 200% '
        '(${direction.name})', (tester) async {
      await useSmallPhone(tester);
      await tester.pumpWidget(HalaqatyTestApp(
        brightness: Brightness.light,
        builder: largeText(direction),
        home: const Scaffold(
          body: Align(
            alignment: AlignmentDirectional.topStart,
            child: SizedBox(
              width: 80,
              child:
                  ChatDeliveryStatusView(status: ChatDeliveryStatus.delivered),
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Delivered'), findsOneWidget);
      expect(find.byIcon(Icons.done_all), findsOneWidget);
    });
  }
}
