import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/home_examples.dart';
import '../test/helpers/home_server.dart';
import '../test/helpers/home_test_app.dart';

/// Pictures of every state of the approved Home sample on a device, in both
/// languages and themes (F-024).
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  for (final rtl in [true, false]) {
    for (final brightness in Brightness.values) {
      final look = '${rtl ? 'ar' : 'en'}_${brightness.name}';

      testWidgets('home in $look', (tester) async {
        await binding.convertFlutterSurfaceToImage();

        Future<void> capture(String name) async {
          await tester.pumpAndSettle();
          await binding.takeScreenshot('home_${name}_$look');
        }

        for (final name in homeExamples.keys) {
          await HomeTestApp(HomeServer(homeExample(name)),
                  rtl: rtl, brightness: brightness)
              .pump(tester);
          if (find.byKey(const Key('homeSide-learning')).evaluate().isEmpty) {
            await capture(name);
          } else {
            for (final side in ['circles', 'learning']) {
              await tester.tap(find.byKey(Key('homeSide-$side')));
              await capture('${name}_$side');
            }
          }
          await tester.pumpWidget(const SizedBox());
        }

        final server = HomeServer(null)..hold();
        await tester.pumpWidget(
            HomeTestApp(server, rtl: rtl, brightness: brightness).widget());
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byKey(const Key('homeLoading')), findsOneWidget);
        await binding.takeScreenshot('home_loading_$look');

        server.release();
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('homeLoadError')), findsOneWidget);
        await capture('error');
        await tester.pumpWidget(const SizedBox());
      });
    }
  }
}
