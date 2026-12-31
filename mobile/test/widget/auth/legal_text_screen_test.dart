import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_hub_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_text_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/terms_of_use_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/update_app_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';

import '../../helpers/stub_auth_notifier.dart';

class _OutdatedAuth extends StubAuthNotifier {
  _OutdatedAuth({super.initialState});

  @override
  Future<TermsAcceptance> acceptTerms() async => TermsAcceptance.outdatedApp;
}

class _Permission extends MicrophonePermission {
  _Permission({this.fails = false});

  final bool fails;
  int opened = 0;

  @override
  Future<void> openSettings() async {
    opened++;
    if (fails) throw PlatformException(code: 'unavailable');
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget home, {
  required bool rtl,
  Brightness brightness = Brightness.light,
  double textScale = 1,
  Size size = const Size(390, 800),
  _Permission? permission,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(routes: [
    GoRoute(path: '/', builder: (_, __) => home),
    ...legalTextRoutes(),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      authControllerProvider.overrideWith((_) => _OutdatedAuth(
            initialState: AuthState(
              status: AuthStatus.authenticated,
              sessionId: 's',
              user: BackendUser(
                id: 'u',
                firebaseUid: 'f',
                preferredLanguage: rtl ? 'ar' : 'en',
                termsVersion: currentTermsVersion,
                createdAt: DateTime.utc(2026),
              ),
            ),
          )),
      microphonePermissionProvider
          .overrideWithValue(permission ?? _Permission()),
    ],
    child: MaterialApp.router(
      theme: brightness == Brightness.light
          ? halaqatyLightTheme()
          : halaqatyDarkTheme(),
      routerConfig: router,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: Directionality(
          textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
          child: child!,
        ),
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  for (final text in LegalText.values) {
    for (final rtl in [true, false]) {
      testWidgets(
          '${text.name} (${rtl ? 'ar' : 'en'}) shows every line, with no '
          'Markdown signs, at 320 dp and 200% text', (tester) async {
        await _pump(tester, LegalTextScreen(text: text),
            rtl: rtl,
            size: const Size(320, 640),
            textScale: 2,
            brightness: rtl ? Brightness.dark : Brightness.light);
        expect(tester.takeException(), isNull);

        final shown = tester
            .widgetList<RichText>(find.descendant(
                of: find.byKey(const Key('legalTextBody')),
                matching: find.byType(RichText)))
            .map((w) => w.text.toPlainText())
            .join('\n');
        for (final sign in ['**', '](', '|', '## ']) {
          expect(shown, isNot(contains(sign)));
        }

        String plain(String line) => line
            .replaceAll('**', '')
            .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m[1]!)
            .replaceFirst(RegExp(r'^(## |- )'), '')
            .trim();
        final source =
            await rootBundle.loadString(text.asset(rtl: rtl), cache: false);
        for (final raw in source.split('\n')) {
          final line = raw.trim();
          if (line.isEmpty || line.startsWith('# ')) continue;
          if (!line.startsWith('|')) {
            expect(shown, contains(plain(line)));
          } else if (!line.startsWith('|---')) {
            // The column names of a two-column table are not repeated.
            final cells = line.substring(1, line.length - 1).split('|');
            final isHeader = source.contains('$raw\n|---') ||
                source.contains('$line\r\n|---');
            if (isHeader) continue;
            for (final cell in cells) {
              expect(shown, contains(plain(cell)));
            }
          }
        }
      });
    }
  }

  for (final rtl in [true, false]) {
    for (final brightness in Brightness.values) {
      testWidgets(
          'agreement, update and profile pages fit 320 dp at 200% text '
          '(${rtl ? 'ar' : 'en'}, ${brightness.name})', (tester) async {
        Future<void> pump(Widget home) => _pump(tester, home,
            rtl: rtl,
            brightness: brightness,
            size: const Size(320, 640),
            textScale: 2);
        Future<void> tap(String key) async {
          await tester.ensureVisible(find.byKey(Key(key)));
          await tester.pump();
          // Large text makes the consent taller than the screen, so its
          // centre can be out of view.
          await tester.tapAt(
              tester.getTopLeft(find.byKey(Key(key))) + const Offset(24, 24));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: key);
        }

        await pump(const TermsOfUseScreen());
        await tap('termsAcceptButton');
        await tap('termsDataConsent');
        await tap('termsAcceptButton');
        final heading = find.text(UpdateAppText(rtl).title);
        expect(heading, findsOneWidget);
        expect(
          tester
              .renderObject<RenderParagraph>(
                  find.descendant(of: heading, matching: find.byType(RichText)))
              .didExceedMaxLines,
          isFalse,
        );
        await tester.ensureVisible(find.byKey(const Key('termsCloseAccount')));

        await tester.pumpWidget(const SizedBox());
        await pump(const UpdateAppScreen());
        await tester.ensureVisible(find.byKey(const Key('termsCloseAccount')));
        expect(tester.takeException(), isNull);

        await tester.pumpWidget(const SizedBox());
        await pump(const LegalHubScreen());
        expect(tester.takeException(), isNull);
      });
    }
  }

  // The server refuses any version but its own, so a change on one side alone
  // would tell everyone to update (ADR-043).
  test('the app and the server name the same terms version', () {
    final server =
        File('../backend/internal/profile/terms.go').readAsStringSync();
    expect(
        server, contains('const CurrentTermsVersion = "$currentTermsVersion"'));
  });

  testWidgets('a line of the contents jumps to its section', (tester) async {
    await _pump(tester, const LegalTextScreen(text: LegalText.terms),
        rtl: true);
    await tester.tap(find.byKey(const Key('legalTextContents')));
    await tester.pumpAndSettle();
    final link = find.descendant(
      of: find.byKey(const Key('legalTextContents')),
      matching: find.textContaining('10. '),
    );
    final heading = tester.widget<Text>(link).data!;
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();

    final top = tester.getTopLeft(find.text(heading).last).dy;
    expect(top, inInclusiveRange(0, 200));
  });

  testWidgets('the terms link to the privacy policy', (tester) async {
    await _pump(tester, const LegalTextScreen(text: LegalText.terms),
        rtl: false);
    await tester.drag(
        find.byKey(const Key('legalTextBody')), const Offset(0, -300));
    await tester.pumpAndSettle();
    await tester.tapOnText(find.textRange.ofSubstring('privacy policy').first);
    await tester.pumpAndSettle();
    expect(find.text('Privacy policy'), findsOneWidget);
  });

  for (final rtl in [true, false]) {
    testWidgets(
        'the profile page shows the version and opens both texts ($rtl)',
        (tester) async {
      final permission = _Permission();
      await _pump(tester, const LegalHubScreen(),
          rtl: rtl, permission: permission);
      expect(find.textContaining(currentTermsVersion), findsOneWidget);

      for (final text in LegalText.values) {
        await tester.tap(find.byKey(Key('legalTile-${text.name}')));
        await tester.pumpAndSettle();
        expect(find.byType(LegalTextScreen), findsOneWidget);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }

      await tester.tap(find.byKey(const Key('phonePermissionsTile')));
      await tester.pumpAndSettle();
      expect(permission.opened, 1);
      expect(find.byType(SnackBar), findsNothing);
    });
  }

  testWidgets('phone settings that do not open are reported', (tester) async {
    await _pump(tester, const LegalHubScreen(),
        rtl: false, permission: _Permission(fails: true));
    await tester.tap(find.byKey(const Key('phonePermissionsTile')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open the phone settings'),
        findsOneWidget);
  });
}
