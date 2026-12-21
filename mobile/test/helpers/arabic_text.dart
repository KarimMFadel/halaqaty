import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final _arabic = RegExp('[\u0600-\u06FF]');

/// Fails when an English screen still shows or speaks Arabic.
void expectNoArabic(WidgetTester tester) {
  final texts = [
    for (final text in tester.widgetList<RichText>(find.byType(RichText)))
      text.text.toPlainText(),
    for (final tip in tester.widgetList<Tooltip>(find.byType(Tooltip)))
      tip.message ?? '',
  ];
  expect(texts, isNotEmpty);
  expect(texts.where(_arabic.hasMatch), isEmpty);
}
