import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/home/application/home_provider.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

import 'account_closure_fakes.dart';
import 'halaqaty_test_app.dart';
import 'home_server.dart';
import 'stub_auth_notifier.dart';

/// The moment of the shared examples: Thursday 6:00 PM in Cairo.
final homeExampleTime = DateTime.utc(2027, 1, 7, 16);

/// The app's own tabs with Home open, served by [server].
class HomeTestApp {
  HomeTestApp(
    this.server, {
    this.rtl = true,
    this.brightness = Brightness.light,
    this.textScale = 1,
    this.unreadCount = 0,
    String name = 'أحمد',
    this.overrides = const [],
  }) : auth = StubAuthNotifier(
          initialState: AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
            user: BackendUser(
              id: 'user-1',
              firebaseUid: 'firebase-1',
              displayName: name,
              preferredLanguage: rtl ? 'ar' : 'en',
              timezone: 'Africa/Cairo',
              createdAt: DateTime.utc(2026),
            ),
          ),
        );

  final HomeServer server;
  final bool rtl;
  final Brightness brightness;
  final double textScale;
  final int unreadCount;
  final List<Override> overrides;
  final StubAuthNotifier auth;
  final GoRouter router = buildHalaqatyRouter(AuthStatus.authenticated);

  /// The app, with Home's time from [elapsed]. Without it no time passes.
  Widget widget([Duration Function()? elapsed]) => ProviderScope(
        overrides: [
          authControllerProvider.overrideWith((_) => auth),
          dioProvider.overrideWithValue(server.dio),
          firebaseAuthProvider
              .overrideWithValue(FakeFirebaseAuth(FakePasswordUser())),
          progressCredentialsProvider.overrideWithValue(
              () async => (token: 'token', sessionId: 'session-1')),
          notificationHistoryControllerProvider
              .overrideWith((_) => _QuietBell(unreadCount)),
          homeStopwatchProvider
              .overrideWithValue(elapsed ?? () => Duration.zero),
          ...overrides,
        ],
        child: HalaqatyTestApp.router(
          routerConfig: router,
          brightness: brightness,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!,
            ),
          ),
        ),
      );

  /// Shows Home. It stays at [homeExampleTime] until it has settled, then moves
  /// with [tester].
  Future<void> pump(WidgetTester tester) async {
    DateTime? start;
    await tester.pumpWidget(widget(() => switch (start) {
          null => Duration.zero,
          final start => tester.binding.clock.now().difference(start),
        }));
    await tester.pumpAndSettle();
    start = tester.binding.clock.now();
  }
}

/// A bell that has its number and no connection.
class _QuietBell extends StateNotifier<NotificationHistoryState>
    implements NotificationHistoryController {
  _QuietBell(int unreadCount)
      : super(NotificationHistoryState(unreadCount: unreadCount));

  @override
  Future<void> load() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// A phone of [size] with a status bar and gesture navigation, and the app's
/// own fonts must be loaded already.
void useHomePhone(WidgetTester tester, Size size) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = const FakeViewPadding(top: 28, bottom: 24);
  tester.view.viewPadding = const FakeViewPadding(top: 28, bottom: 24);
  addTearDown(tester.view.reset);
}

/// Tells the app that a notice arrived.
void sendHomeNotice(WidgetTester tester) => ProviderScope.containerOf(
        tester.element(find.byKey(const Key('homeList'), skipOffstage: false)))
    .read(notificationEventsProvider)
    .add(const NotificationRealtimeEvent(unreadCount: 1));
