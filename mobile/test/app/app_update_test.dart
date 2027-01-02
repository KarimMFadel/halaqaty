import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/app/app_update.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_screen.dart';
import 'package:halaqaty_mobile/app/welcome_screen.dart';
import 'package:halaqaty_mobile/core/app_store.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/auth/presentation/update_app_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:yaml/yaml.dart';

import '../helpers/fake_app_server.dart';
import '../helpers/fake_session_media.dart';

const _tooNew = '${currentAppBuild + 1}';
final _updatePage = find.byType(UpdateAppScreen);
final _tryAgain = find.byKey(const Key('updateAppTryAgain'));

void main() {
  // The server names a build number, so the app must know its own.
  test('the app names the build number of its own release', () {
    final pubspec =
        loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;
    expect((pubspec['version'] as String).split('+').last, '$currentAppBuild');
  });

  for (final answer in [null, '0', '$currentAppBuild', '', 'soon', '-1']) {
    testWidgets('the app opens as usual when the server names "$answer"',
        (tester) async {
      await startApp(tester, FakeAppServer()..minAppBuild = answer);

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(_updatePage, findsNothing);
    });
  }

  testWidgets('a version the server names as too old gets the update page',
      (tester) async {
    await startApp(tester, FakeAppServer()..minAppBuild = _tooNew);

    expect(_updatePage, findsOneWidget);
    expect(find.text('Update the app to continue'), findsOneWidget);
    expect(find.byType(HomeScreen), findsNothing);
  });

  // An old app may not understand any answer, also not the first one.
  testWidgets('an answer that is an error names it too', (tester) async {
    await startApp(
        tester,
        FakeAppServer()
          ..minAppBuild = _tooNew
          ..accountStatus = 503);

    expect(_updatePage, findsOneWidget);
  });

  // The app hides this answer from its screens as a lost one.
  test("the server's own timeout answer names it too", () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final dio = container.read(dioProvider)
      ..httpClientAdapter = _TimedOutServer();
    expect(container.read(appOutdatedProvider), isFalse);

    await expectLater(
        dio.get<Object?>('/auth/me'), throwsA(isA<DioException>()));
    expect(container.read(appOutdatedProvider), isTrue);
  });

  testWidgets('signing out and closing the account stay possible',
      (tester) async {
    await startApp(tester, FakeAppServer()..minAppBuild = _tooNew);

    await tester.tap(find.byKey(const Key('termsCloseAccount')));
    await tester.pumpAndSettle();
    expect(find.byType(AccountClosureScreen), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_updatePage, findsOneWidget);

    await tester.tap(find.byKey(const Key('termsSignOutButton')));
    await tester.pumpAndSettle();
    // Signing in would fail too, so the page stays, without the account.
    expect(_updatePage, findsOneWidget);
    expect(find.byKey(const Key('termsSignOutButton')), findsNothing);
    expect(find.byKey(const Key('termsCloseAccount')), findsNothing);
  });

  testWidgets('trying again opens the app once the server accepts the version',
      (tester) async {
    final server = FakeAppServer()..minAppBuild = _tooNew;
    await startApp(tester, server);

    await tester.tap(_tryAgain);
    await tester.pumpAndSettle();
    expect(_updatePage, findsOneWidget);
    expect(find.text('This version still needs the update.'), findsOneWidget);

    server.isOffline = true;
    await tester.tap(_tryAgain);
    await tester.pumpAndSettle();
    expect(_updatePage, findsOneWidget);
    expect(find.textContaining('Could not connect'), findsOneWidget);

    server
      ..isOffline = false
      ..minAppBuild = '0';
    await tester.tap(_tryAgain);
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a signed-out person can try again too', (tester) async {
    final server = FakeAppServer()..minAppBuild = _tooNew;
    await startApp(tester, server);
    await tester.tap(find.byKey(const Key('termsSignOutButton')));
    await tester.pumpAndSettle();

    server.minAppBuild = '0';
    await tester.tap(_tryAgain);
    await tester.pumpAndSettle();

    expect(find.byType(WelcomeScreen), findsOneWidget);
  });

  for (final isJoined in [false, true]) {
    testWidgets(
        'a ${isJoined ? 'joined' : 'waiting'} room is not interrupted, and '
        'the page comes when it closes', (tester) async {
      final server = FakeAppServer();
      final media = FakeMicrophoneMedia();
      await startApp(tester, server, overrides: [roomOverride(media)]);
      await openRoom(tester);
      if (isJoined) await joinRoom(tester);

      server.minAppBuild = _tooNew;
      await sendWorkingRequest(tester, server);
      expect(find.byType(SessionRoomScreen), findsOneWidget);
      expect(media.isConnected, isJoined);

      await leaveRoom(tester, isJoined: isJoined);
      expect(_updatePage, findsOneWidget);
    });
  }

  group('the store button', () {
    const channel = MethodChannel('halaqaty/app_store');
    const link = 'https://store.example/halaqaty';

    void answer(WidgetTester tester, Future<Object?> Function(MethodCall) on) {
      tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, on);
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));
    }

    testWidgets('is missing while the app has no store link', (tester) async {
      await startApp(tester, FakeAppServer()..minAppBuild = _tooNew);

      expect(find.byKey(const Key('updateAppStore')), findsNothing);
      expect(find.textContaining('the same place you got it'), findsOneWidget);
    });

    testWidgets('opens the store link of the release', (tester) async {
      final opened = <Object?>[];
      answer(tester, (call) async => opened.add(call.arguments));
      await startApp(tester, FakeAppServer()..minAppBuild = _tooNew,
          overrides: [storeUrlProvider.overrideWithValue(link)]);

      await tester.tap(find.byKey(const Key('updateAppStore')));
      await tester.pumpAndSettle();

      expect(opened, [link]);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('says so when the store does not open', (tester) async {
      answer(tester,
          (_) async => throw PlatformException(code: 'store_unavailable'));
      await startApp(tester, FakeAppServer()..minAppBuild = _tooNew,
          overrides: [storeUrlProvider.overrideWithValue(link)]);

      await tester.tap(find.byKey(const Key('updateAppStore')));
      await tester.pumpAndSettle();

      expect(find.textContaining('Could not open the store'), findsOneWidget);
    });
  });
}

class _TimedOutServer implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(
        '{"error":{"code":"ERR_REQUEST_TIMEOUT","message":"late"}}',
        503,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
          minAppBuildHeader: [_tooNew],
        },
      );

  @override
  void close({bool force = false}) {}
}
