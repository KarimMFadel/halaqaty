import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase;
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/logo_pen.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/app/chats_screen.dart';
import 'package:halaqaty_mobile/app/home_screen.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/app/welcome_screen.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/create_circle_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_text_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/terms_of_use_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/former_circles_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/my_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/recitation_detail_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/main.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/staff_closure_screen.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_fcm_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_history_screen.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_preferences_screen.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';

import 'helpers/account_closure_fakes.dart';
import 'helpers/birth_date.dart';
import 'helpers/fake_password_reset_auth.dart';
import 'helpers/fake_session_media.dart';
import 'helpers/fake_session_room.dart';
import 'helpers/floating_menu.dart';

class _TestNotificationHistory extends StateNotifier<NotificationHistoryState>
    implements NotificationHistoryController {
  _TestNotificationHistory() : super(const NotificationHistoryState());
  var barrier = Completer<bool>();
  final calls = <String>[];
  NotificationItem? lookupItem;

  @override
  Future<NotificationItem?> findNotification(String id) async =>
      lookupItem ??
      NotificationItem(
          id: id,
          type: 'session_started',
          title: '',
          body: '',
          source: const NotificationSourceRef(type: 'session', id: 'session-1'),
          createdAt: DateTime.utc(2026),
          isRead: false);

  @override
  Future<bool> markRead(String notificationId) {
    calls.add(notificationId);
    return barrier.future;
  }

  @override
  Future<void> load() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _TestNotificationPreferences
    extends StateNotifier<NotificationPreferencesState>
    implements NotificationPreferencesController {
  _TestNotificationPreferences()
      : super(const NotificationPreferencesState(hasError: true));

  @override
  Future<void> load() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedInFirebaseAuth extends Fake implements firebase.FirebaseAuth {
  @override
  final firebase.User currentUser = _SignedInUser();
}

class _SignedInUser extends Fake implements firebase.User {
  @override
  Future<String?> getIdToken([bool forceRefresh = false]) async => 'token';
}

/// An account without a zone; records each zone it is given.
class _RecordingProfileApi extends Fake implements ProfileApiClient {
  _RecordingProfileApi(this.zones);

  final List<String?> zones;

  @override
  Future<ProfileUser> getMe({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      _profile('UTC');

  ProfileUser _profile(String zone) => ProfileUser(
        id: 'user-1',
        firebaseUid: 'firebase-1',
        fullName: 'Ali Mahmoud',
        displayName: 'Ali',
        bio: null,
        country: 'EG',
        preferredLanguage: 'en',
        timezone: zone,
        phone: null,
        createdAt: DateTime.utc(2026),
      );

  @override
  Future<ProfileUser> updateMe({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateProfileRequest request,
  }) async {
    zones.add(request.timezone);
    return _profile(request.timezone!);
  }
}

class _TestAuthController extends StateNotifier<AuthState>
    implements AuthController {
  _TestAuthController(super.initialState);

  void blockLogout() {
    state = state.copyWith(errorMessage: authLogoutCleanupError);
  }

  void failLocalCleanup() {
    state = const AuthState(
        status: AuthStatus.unauthenticated,
        errorMessage: authLocalCleanupError);
  }

  int signInCalls = 0;
  int registerCalls = 0;
  String? lastPreferredLanguage;

  int acceptTermsCalls = 0;
  TermsAcceptance acceptTermsResult = TermsAcceptance.accepted;

  @override
  Future<TermsAcceptance> acceptTerms() async {
    acceptTermsCalls++;
    final user = state.user;
    if (acceptTermsResult != TermsAcceptance.accepted || user == null) {
      return acceptTermsResult;
    }
    state = state.copyWith(
      user: BackendUser(
        termsVersion: currentTermsVersion,
        id: user.id,
        firebaseUid: user.firebaseUid,
        displayName: user.displayName,
        preferredLanguage: user.preferredLanguage,
        birthYear: user.birthYear,
        createdAt: user.createdAt,
      ),
    );
    return TermsAcceptance.accepted;
  }

  @override
  void applySavedProfile({required String timezone, int? birthYear}) {}

  /// What a saved profile with a date of birth does to the signed-in user.
  void applySavedProfileForTest({required int birthYear}) {
    final user = state.user!;
    state = state.copyWith(
      user: BackendUser(
        termsVersion: currentTermsVersion,
        id: user.id,
        firebaseUid: user.firebaseUid,
        displayName: user.displayName,
        preferredLanguage: user.preferredLanguage,
        birthYear: birthYear,
        createdAt: user.createdAt,
      ),
    );
  }

  @override
  Future<void> restoreAccount() async {}

  @override
  Future<void> finishAccountReturn() async {}

  @override
  Future<void> leaveAccountReturn() async {}

  @override
  Future<void> loadMissingUser({required bool Function() canApply}) async {}

  @override
  Future<void> requestClosedAccountDeletion() async {}

  @override
  Future<void> logout() async {
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  @override
  Future<void> clearClosedAccountSession(String sessionId) async {
    if (state.sessionId == sessionId) await logout();
  }

  @override
  Future<void> registerCurrentFcmToken([String? firebaseIdToken]) async {}

  void becomeUnauthenticated() {
    state = const AuthState(status: AuthStatus.unauthenticated);
  }

  void becomeAuthenticated(String sessionId) {
    state = AuthState(
      status: AuthStatus.authenticated,
      sessionId: sessionId,
    );
  }

  @override
  Future<void> register({
    required String email,
    required String password,
    required String displayName,
    required String preferredLanguage,
  }) async {
    registerCalls++;
    lastPreferredLanguage = preferredLanguage;
  }

  @override
  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    signInCalls++;
  }
}

class _TestProfileController extends StateNotifier<ProfileState>
    implements ProfileController {
  _TestProfileController() : super(const ProfileState());

  bool isDisposed = false;
  ProfileUser? profileToLoad;
  bool updateResult = false;

  @override
  void dispose() {
    isDisposed = true;
    super.dispose();
  }

  @override
  Future<void> loadProfile() async {
    final profile = profileToLoad;
    if (profile != null) {
      state = ProfileState(profile: profile);
    }
  }

  @override
  Future<bool> updateProfile({required UpdateProfileRequest request}) async {
    final profile = state.profile;
    if (updateResult && profile != null) {
      state = ProfileState(
        profile: ProfileUser(
          id: profile.id,
          firebaseUid: profile.firebaseUid,
          fullName: profile.fullName,
          displayName: profile.displayName,
          bio: profile.bio,
          country: profile.country,
          preferredLanguage:
              request.preferredLanguage ?? profile.preferredLanguage,
          phone: profile.phone,
          createdAt: profile.createdAt,
        ),
      );
    }
    return updateResult;
  }
}

class _TestCircleApiClient extends CircleApiClient {
  _TestCircleApiClient() : super(Dio());

  List<CircleSummary> circles = const [];
  DioException? listCirclesError;
  int listCirclesCalls = 0;
  Completer<List<CircleSummary>>? listCirclesCompleter;

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      _listCircles();

  Future<List<CircleSummary>> _listCircles() async {
    listCirclesCalls++;
    if (listCirclesError case final error?) {
      listCirclesError = null;
      throw error;
    }
    final pending = listCirclesCompleter;
    if (pending != null) {
      return pending.future;
    }
    return circles;
  }

  @override
  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async =>
      const CircleDiscoveryPage(circles: []);
}

class _TestCalendarController extends CalendarController {
  _TestCalendarController({this.items = const []})
      : super(
          CalendarApiClient(Dio()),
          () async => (token: 'token', sessionId: 'session'),
          timezone: 'Africa/Cairo',
        );

  final List<CalendarItem> items;
  bool failNext = false;
  int loadCalls = 0;

  @override
  Future<void> load() async {
    loadCalls++;
    if (failNext) {
      failNext = false;
      state = state.copyWith(
          status: CalendarStatus.error, error: CalendarFailure.network);
      return;
    }
    state = CalendarState(
      status: CalendarStatus.ready,
      month: DateTime(DateTime.now().year, DateTime.now().month),
      items: items,
    );
  }
}

Future<void> _pumpApp(
  WidgetTester tester,
  _TestAuthController controller, {
  List<_TestProfileController>? profileControllers,
  _TestCircleApiClient? circleApiClient,
  _TestCalendarController? calendarController,
  String? firebaseToken,
  ProfileUser? profileToLoad,
  bool profileUpdateResult = false,
  Locale platformLocale = const Locale('en'),
  NotificationFcmController? notificationFcm,
  _TestNotificationHistory? notificationHistory,
  bool reducedMotion = false,
  List<Override> overrides = const [],
}) {
  final apiClient = circleApiClient ?? _TestCircleApiClient();
  return tester.pumpWidget(
    ProviderScope(
      overrides: [
        if (notificationFcm != null)
          notificationFcmControllerProvider
              .overrideWith((_) => notificationFcm),
        if (notificationHistory != null)
          notificationHistoryControllerProvider
              .overrideWith((_) => notificationHistory),
        platformLocaleProvider.overrideWithValue(platformLocale),
        authControllerProvider.overrideWith((_) => controller),
        profileControllerProvider.overrideWith((_) {
          final profileController = _TestProfileController()
            ..profileToLoad = profileToLoad
            ..updateResult = profileUpdateResult;
          profileControllers?.add(profileController);
          return profileController;
        }),
        circleDiscoveryControllerProvider.overrideWith(
          (_) => CircleDiscoveryController(
            apiClient: apiClient,
            loadFirebaseIdToken: () async => firebaseToken,
            readAuthState: () => controller.state,
            logout: controller.logout,
          ),
        ),
        createCircleControllerProvider.overrideWith(
          (_) => CreateCircleController(
            apiClient: apiClient,
            loadFirebaseIdToken: () async => firebaseToken,
            readAuthState: () => controller.state,
            logout: controller.logout,
          ),
        ),
        calendarControllerProvider.overrideWith(
          (_) => calendarController ?? _TestCalendarController(),
        ),
        ...overrides,
      ],
      child: reducedMotion
          ? const MediaQuery(
              data: MediaQueryData(disableAnimations: true), child: MyApp())
          : const MyApp(),
    ),
  );
}

void main() {
  testWidgets('a sign-in to an account closed by staff opens its page',
      (tester) async {
    final auth = _TestAuthController(
        const AuthState(status: AuthStatus.unauthenticated));
    await _pumpApp(tester, auth, platformLocale: const Locale('ar'));
    await tester.pumpAndSettle();
    auth.state = auth.state.copyWith(
        staffClosure: StaffClosure(
            reason: 'threats',
            explanation: 'x',
            closedAt: DateTime.utc(2026, 12, 24),
            preferredLanguage: 'en'));
    await tester.pumpAndSettle();
    // In the language the person chose, not the phone's.
    expect(find.byType(StaffClosureScreen), findsOneWidget);
    expect(find.text('App staff closed this account'), findsOneWidget);

    auth.state = const AuthState(status: AuthStatus.unauthenticated);
    await tester.pumpAndSettle();
    expect(find.byType(StaffClosureScreen), findsNothing);
    expect(Directionality.of(tester.element(find.byType(WelcomeScreen))),
        TextDirection.rtl);
  });

  testWidgets('a sign-in to an account waiting for erasure opens Restore',
      (tester) async {
    final auth = _TestAuthController(
        const AuthState(status: AuthStatus.unauthenticated));
    await _pumpApp(tester, auth, platformLocale: const Locale('ar'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsNothing);

    auth.state = auth.state.copyWith(
        accountReturn: AccountReturn(eraseAfter: DateTime.utc(2027, 1, 19)));
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsOneWidget);

    auth.state = auth.state.copyWith(
        status: AuthStatus.authenticated,
        sessionId: 'restored',
        clearAccountReturn: true);
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsNothing);
  });

  testWidgets('signing out of Restore returns to Welcome', (tester) async {
    final auth = _TestAuthController(AuthState(
        status: AuthStatus.unauthenticated,
        accountReturn: AccountReturn(eraseAfter: DateTime.utc(2027, 1, 19))));
    await _pumpApp(tester, auth, platformLocale: const Locale('ar'));
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsOneWidget);

    auth.becomeUnauthenticated();
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsNothing);
    expect(find.byType(WelcomeScreen), findsOneWidget);
  });

  testWidgets('automatic logout cleanup failure shows actionable Arabic retry',
      (tester) async {
    final auth = _TestAuthController(const AuthState(
        status: AuthStatus.authenticated, sessionId: 'session-1'));
    await _pumpApp(tester, auth, platformLocale: const Locale('ar'));
    await tester.pump();
    auth.blockLogout();
    await tester.pump();
    expect(find.text('تعذّر تسجيل الخروج بأمان. يرجى المحاولة مجدداً.'),
        findsOneWidget);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byType(SnackBarAction));
    await tester.pump();
    expect(auth.state.status, AuthStatus.unauthenticated);
  });

  testWidgets(
      'local cleanup failure after logout shows localized retry on welcome screen',
      (tester) async {
    final auth = _TestAuthController(const AuthState(
        status: AuthStatus.authenticated, sessionId: 'session-1'));
    await _pumpApp(tester, auth, platformLocale: const Locale('ar'));
    await tester.pump();
    auth.failLocalCleanup();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(
        find.text(
            'تعذّر إكمال تسجيل الخروج من هذا الجهاز. يرجى المحاولة مجدداً.'),
        findsOneWidget);
    await tester.tap(find.byType(SnackBarAction));
    await tester.pump();
    expect(auth.state.errorMessage, isNull);
  });

  testWidgets('old notification dismiss cannot consume a newer open',
      (tester) async {
    final taps = StreamController<RemoteMessage>.broadcast();
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: taps.stream,
      initialMessage: () async => null,
    );
    final auth = _TestAuthController(const AuthState(
        status: AuthStatus.authenticated, sessionId: 'account-a'));
    final history = _TestNotificationHistory();
    await _pumpApp(tester, auth,
        notificationFcm: fcm, notificationHistory: history);
    await tester.pump();
    taps.add(const RemoteMessage(
        data: {'notification_id': '11111111-1111-1111-1111-111111111111'}));
    await tester.pump();
    await tester.pump();
    history.barrier.complete(false);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    final oldDismiss = tester
        .widget<TextButton>(find.widgetWithText(TextButton, 'Dismiss'))
        .onPressed!;
    history.barrier = Completer<bool>();
    taps.add(const RemoteMessage(
        data: {'notification_id': '22222222-2222-2222-2222-222222222222'}));
    await tester.pump();
    await tester.pump();
    oldDismiss();
    expect(fcm.state.pendingOpen?.notificationId,
        '22222222-2222-2222-2222-222222222222');
    await taps.close();
  });
  testWidgets('cold-start invitation routes using authorized history lookup',
      (tester) async {
    const id = '11111111-1111-1111-1111-111111111111';
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: const Stream.empty(),
      initialMessage: () async => const RemoteMessage(data: {
        'notification_id': id,
        'type': 'grade_posted',
      }),
    );
    final auth =
        _TestAuthController(const AuthState(status: AuthStatus.unknown));
    final history = _TestNotificationHistory()
      ..lookupItem = NotificationItem(
          id: id,
          type: 'circle_invitation',
          title: '',
          body: '',
          source: const NotificationSourceRef(type: 'circle', id: 'circle-1'),
          createdAt: DateTime.utc(2026),
          isRead: false)
      ..barrier.complete(true);
    await _pumpApp(tester, auth,
        notificationFcm: fcm, notificationHistory: history);
    await tester.pump();
    auth.becomeAuthenticated('account-a');
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(CircleInvitationInboxScreen), findsOneWidget);
  });
  testWidgets('a grade push opens its recitation, and Back returns Home',
      (tester) async {
    const id = '11111111-1111-1111-1111-111111111111';
    final taps = StreamController<RemoteMessage>.broadcast();
    addTearDown(taps.close);
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: taps.stream,
      initialMessage: () async => null,
    );
    final history = _TestNotificationHistory()
      ..lookupItem = NotificationItem(
          id: id,
          type: 'grade_posted',
          title: '',
          body: '',
          source: const NotificationSourceRef(
              type: 'recitation_log', id: 'recitation-9'),
          createdAt: DateTime.utc(2026),
          isRead: false)
      ..barrier.complete(true);
    await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'account-a')),
        notificationFcm: fcm,
        notificationHistory: history);
    await tester.pumpAndSettle();
    taps.add(const RemoteMessage(data: {'notification_id': id}));
    await tester.pumpAndSettle();

    expect(
        tester
            .widget<RecitationDetailScreen>(find.byType(RecitationDetailScreen))
            .recitationId,
        'recitation-9');
    expect(fcm.state.pendingOpen, isNull);

    await tester.tap(find.byKey(const Key('progressBack')));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  for (final (type, screen) in [
    ('excuse_decided', StudentExcuseScreen),
    ('excuse_requested', ExcuseReviewScreen),
  ]) {
    testWidgets('an $type push opens the request, and Back returns Home',
        (tester) async {
      const id = '11111111-1111-1111-1111-111111111111';
      final taps = StreamController<RemoteMessage>.broadcast();
      addTearDown(taps.close);
      final fcm = NotificationFcmController(
        foregroundMessages: const Stream.empty(),
        openTaps: taps.stream,
        initialMessage: () async => null,
      );
      final history = _TestNotificationHistory()
        ..lookupItem = NotificationItem(
            id: id,
            type: type,
            title: '',
            body: '',
            source: const NotificationSourceRef(
                type: 'excuse_request', id: 'request-9'),
            createdAt: DateTime.utc(2026),
            isRead: false)
        ..barrier.complete(true);
      await _pumpApp(
          tester,
          _TestAuthController(const AuthState(
              status: AuthStatus.authenticated, sessionId: 'account-a')),
          notificationFcm: fcm,
          notificationHistory: history);
      await tester.pumpAndSettle();
      taps.add(const RemoteMessage(data: {'notification_id': id}));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);

      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  }

  for (final (type, screen) in [
    ('ownership_transfer_requested', OwnershipRequestScreen),
    ('ownership_transfer_decided', AccountClosureScreen),
  ]) {
    testWidgets('an $type push opens its screen, and Back returns Home',
        (tester) async {
      const id = '11111111-1111-1111-1111-111111111111';
      final taps = StreamController<RemoteMessage>.broadcast();
      addTearDown(taps.close);
      final fcm = NotificationFcmController(
        foregroundMessages: const Stream.empty(),
        openTaps: taps.stream,
        initialMessage: () async => null,
      );
      final history = _TestNotificationHistory()
        ..lookupItem = NotificationItem(
            id: id,
            type: type,
            title: '',
            body: '',
            source: const NotificationSourceRef(
                type: 'ownership_transfer', id: 'request-9'),
            createdAt: DateTime.utc(2026),
            isRead: false)
        ..barrier.complete(true);
      await _pumpApp(
          tester,
          _TestAuthController(const AuthState(
              status: AuthStatus.authenticated, sessionId: 'account-a')),
          notificationFcm: fcm,
          notificationHistory: history,
          overrides: [
            myOwnershipTransfersProvider.overrideWith((_) async => const []),
            accountClosureStatusProvider.overrideWith((_) async =>
                const AccountClosureStatus(
                    isAvailable: true,
                    isInLiveSession: false,
                    askKeepName: false)),
          ]);
      await tester.pumpAndSettle();
      taps.add(const RemoteMessage(data: {'notification_id': id}));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });
  }

  testWidgets('a grade push in a live room asks first, and opens once left',
      (tester) async {
    const id = '11111111-1111-1111-1111-111111111111';
    final taps = StreamController<RemoteMessage>.broadcast();
    addTearDown(taps.close);
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: taps.stream,
      initialMessage: () async => null,
    );
    final history = _TestNotificationHistory()
      ..lookupItem = NotificationItem(
          id: id,
          type: 'grade_posted',
          title: '',
          body: '',
          source: const NotificationSourceRef(
              type: 'recitation_log', id: 'recitation-9'),
          createdAt: DateTime.utc(2026),
          isRead: false)
      ..barrier.complete(true);
    final media = FakeMicrophoneMedia();
    final realtime = FakeRoomRealtime();
    await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'account-a')),
        notificationFcm: fcm,
        notificationHistory: history,
        overrides: [
          sessionRoomControllerProvider(roomSessionId).overrideWith((_) =>
              fakeRoomController(
                  api: FakeRoomApi(),
                  media: media,
                  permission: FakeMicrophonePermission(),
                  realtime: realtime)),
        ]);
    await tester.pumpAndSettle();
    unawaited(openSessionRoom(tester.element(find.byType(HomeScreen)),
        const SessionRoomScreen(sessionId: roomSessionId)));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar).hitTestable(), findsNothing,
        reason: 'the room covers the main bar');
    await tester.tap(find.byKey(const Key('sessionRoomPrimaryAction')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sessionRoomMicrophone')));
    await tester.pumpAndSettle();

    taps.add(const RemoteMessage(data: {'notification_id': id}));
    await tester.pumpAndSettle();
    expect(history.calls, [id], reason: 'the notice is marked read first');
    await tester.tap(find.byKey(const Key('leaveQuestionStay')));
    await tester.pumpAndSettle();
    expect(fcm.state.pendingOpen, isNull);
    expect(find.byType(RecitationDetailScreen), findsNothing);
    expect(media.microphoneEnabled.value, isTrue,
        reason: 'the room was never covered');
    realtime.emit(speakRequest('event-1'));
    await tester.pump();
    expect(find.byKey(const Key('speakRequestBanner')).hitTestable(), findsOne);

    taps.add(const RemoteMessage(data: {'notification_id': id}));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('leaveQuestionLeave')));
    await tester.pumpAndSettle();
    expect(media.isConnected, isFalse);
    expect(find.byType(SessionRoomScreen), findsNothing);
    expect(find.byType(RecitationDetailScreen), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget,
        reason: 'no closed room is left underneath');
  });

  testWidgets('progress screens open from Home and Profile, and Back returns',
      (tester) async {
    await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'account-a')),
        profileToLoad: ProfileUser(
            id: 'user-1',
            firebaseUid: 'firebase-1',
            displayName: 'Ali',
            preferredLanguage: 'en',
            createdAt: DateTime.utc(2026)));
    await tester.pumpAndSettle();
    Future<void> openAndReturn(String entry, Type origin,
        {Type screen = MyProgressScreen}) async {
      await tester.ensureVisible(find.byKey(Key(entry)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(Key(entry)));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsOneWidget);
      expect(find.byKey(const Key('appNavigationBar')).hitTestable(),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('progressBack')));
      await tester.pumpAndSettle();
      expect(find.byType(screen), findsNothing);
      expect(find.byType(origin), findsOneWidget);
    }

    await openAndReturn('homeQuickProgress', HomeScreen);
    await tester.tap(find.byKey(const Key('homeProfileAction')));
    await tester.pumpAndSettle();
    await openAndReturn('profileProgressEntry', ProfileScreen);
    await openAndReturn('profileFormerCirclesEntry', ProfileScreen,
        screen: FormerCirclesScreen);

    final sources = find.byKey(const Key('profileDataSourcesEntry'));
    await tester.ensureVisible(sources);
    await tester.pumpAndSettle();
    await tester.tap(sources);
    await tester.pumpAndSettle();
    // The licence requires the credit and the note of the change.
    expect(find.textContaining('https://tanzil.net'), findsOneWidget);
    expect(find.textContaining('creativecommons.org/licenses/by/3.0'),
        findsOneWidget);
    expect(find.textContaining("Rub' 106 was corrected"), findsOneWidget);
  });

  testWidgets(
      'an invitation hint without an ID opens only notification history',
      (tester) async {
    final taps = StreamController<RemoteMessage>.broadcast();
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: taps.stream,
      initialMessage: () async => null,
    );
    final auth = _TestAuthController(const AuthState(
        status: AuthStatus.authenticated, sessionId: 'account-a'));
    final history = _TestNotificationHistory();
    await _pumpApp(tester, auth,
        notificationFcm: fcm, notificationHistory: history);
    await tester.pump();
    taps.add(const RemoteMessage(data: {'type': 'circle_invitation'}));
    await tester.pump();
    await tester.pumpAndSettle();
    expect(find.byType(NotificationHistoryScreen), findsOneWidget);
    expect(history.calls, isEmpty);
    await taps.close();
  });
  testWidgets('account switch discards an in-flight notification open',
      (tester) async {
    final taps = StreamController<RemoteMessage>.broadcast();
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: taps.stream,
      initialMessage: () async => null,
    );
    final auth = _TestAuthController(const AuthState(
        status: AuthStatus.authenticated, sessionId: 'account-a'));
    final history = _TestNotificationHistory();
    await _pumpApp(tester, auth,
        notificationFcm: fcm, notificationHistory: history);
    await tester.pump();
    taps.add(const RemoteMessage(data: {
      'notification_id': '11111111-1111-1111-1111-111111111111',
      'type': 'circle_invitation',
    }));
    await tester.pump();
    await tester.pump();
    expect(history.calls, hasLength(1));
    auth.becomeAuthenticated('account-b');
    await tester.pump();
    history.barrier.complete(false);
    await tester.pump();
    expect(fcm.state.pendingOpen, isNull);
    expect(auth.state.sessionId, 'account-b');
    expect(find.text('Could not open notification. Try again.'), findsNothing);
    await taps.close();
  });

  testWidgets(
      'cold-start notification waits for authentication and retries failure',
      (tester) async {
    final fcm = NotificationFcmController(
      foregroundMessages: const Stream.empty(),
      openTaps: const Stream.empty(),
      initialMessage: () async => const RemoteMessage(data: {
        'notification_id': '11111111-1111-1111-1111-111111111111',
        'type': 'circle_invitation',
      }),
    );
    final auth =
        _TestAuthController(const AuthState(status: AuthStatus.unknown));
    final history = _TestNotificationHistory();
    await _pumpApp(tester, auth,
        notificationFcm: fcm, notificationHistory: history);
    await tester.pump();
    expect(fcm.state.pendingOpen, isNotNull);
    auth.becomeAuthenticated('account-a');
    await tester.pump();
    await tester.pump();
    expect(history.calls, hasLength(1));
    history.barrier.complete(false);
    await tester.pump();
    expect(fcm.state.pendingOpen, isNotNull);
    expect(
        find.text('Could not open notification. Try again.'), findsOneWidget);
    history.barrier = Completer<bool>();
    await tester.pump(const Duration(seconds: 30));
    expect(
        find.text('Could not open notification. Try again.'), findsOneWidget);
    await tester.tap(find.descendant(
        of: find.byType(MaterialBanner), matching: find.text('Retry')));
    await tester.pump();
    await tester.pump();
    expect(history.calls, hasLength(2));
    history.barrier.complete(true);
    await tester.pump();
    expect(fcm.state.pendingOpen, isNull);
  });

  testWidgets('shows branded splash while authentication initializes',
      (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.unknown)),
    );

    expect(find.byKey(const Key('authInitializing')), findsOneWidget);
    expect(find.byType(HalaqatySplash), findsOneWidget);
  });

  for (final delay in [Duration.zero, const Duration(seconds: 2)]) {
    testWidgets(
        'authentication resolution leaves splash without animation delay ($delay)',
        (tester) async {
      final auth =
          _TestAuthController(const AuthState(status: AuthStatus.unknown));
      await _pumpApp(tester, auth);
      expect(find.byType(HalaqatySplash), findsOneWidget);
      if (delay != Duration.zero) await tester.pump(delay);
      auth.becomeUnauthenticated();
      await tester.pump();
      await tester.pump();
      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(find.byType(HalaqatySplash), findsNothing);
    });
  }

  testWidgets('reduced motion still routes immediately after authentication',
      (tester) async {
    final auth =
        _TestAuthController(const AuthState(status: AuthStatus.unknown));
    await _pumpApp(tester, auth, reducedMotion: true);
    expect(find.byType(TweenAnimationBuilder<double>), findsNothing);
    auth.becomeUnauthenticated();
    await tester.pump();
    await tester.pump();
    expect(find.byType(WelcomeScreen), findsOneWidget);
  });

  testWidgets('disposing startup while authentication is pending is safe',
      (tester) async {
    final auth =
        _TestAuthController(const AuthState(status: AuthStatus.unknown));
    await _pumpApp(tester, auth);
    expect(find.byType(HalaqatySplash), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows welcome actions when unauthenticated',
      (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.unauthenticated)),
    );

    expect(find.byType(WelcomeScreen), findsOneWidget);
    expect(find.byKey(const Key('openLogin')), findsOneWidget);
    expect(find.byKey(const Key('openRegister')), findsOneWidget);
  });

  testWidgets('opens the login form', (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.unauthenticated)),
    );

    await tester.tap(find.byKey(const Key('openLogin')));
    await tester.pumpAndSettle();

    expect(find.byType(LoginScreen), findsOneWidget);
  });

  testWidgets('after a password reset, a closed account still reaches Restore',
      (WidgetTester tester) async {
    final auth = _TestAuthController(
        const AuthState(status: AuthStatus.unauthenticated));
    await _pumpApp(tester, auth, overrides: [
      firebaseAuthProvider.overrideWithValue(FakePasswordResetAuth()),
    ]);
    await tester.tap(find.byKey(const Key('openLogin')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
    await tester.tap(find.byKey(const Key('forgotPasswordLink')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('passwordResetSendButton')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('passwordResetBackToLogin')));
    await tester.pumpAndSettle();
    expect(find.byType(LoginScreen), findsOneWidget);

    // What signing in with the new password answers for a closed account.
    auth.state = auth.state.copyWith(
        accountReturn: AccountReturn(eraseAfter: DateTime.utc(2027, 1, 19)));
    await tester.pumpAndSettle();
    expect(find.byType(AccountReturnScreen), findsOneWidget);
  });

  testWidgets('opens the registration form', (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.unauthenticated)),
    );

    await tester.tap(find.byKey(const Key('openRegister')));
    await tester.pumpAndSettle();

    expect(find.byType(RegisterScreen), findsOneWidget);
  });

  testWidgets('the running app saves the phone zone of an account without one',
      (tester) async {
    final wanted = <String?>[];
    await _pumpApp(
      tester,
      _TestAuthController(AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
        user: BackendUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          displayName: 'Ali',
          preferredLanguage: 'en',
          birthYear: 1990,
          termsVersion: currentTermsVersion,
          createdAt: DateTime.utc(2026),
        ),
      )),
      overrides: [
        phoneTimeZoneProvider.overrideWith((_) async => 'Africa/Cairo'),
        firebaseAuthProvider.overrideWithValue(_SignedInFirebaseAuth()),
        profileApiClientProvider
            .overrideWithValue(_RecordingProfileApi(wanted)),
      ],
    );
    await tester.pumpAndSettle();

    expect(wanted, ['Africa/Cairo']);
  });

  testWidgets('shows the four-tab shell when authenticated',
      (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(
          status: AuthStatus.authenticated, sessionId: 'session-1')),
      firebaseToken: 'firebase-token',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('appNavigationBar')), findsOneWidget);
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.byKey(const Key('homeNoCircles')), findsOneWidget);
    expect(find.text('Circles'), findsOneWidget);
    expect(find.text('Chats'), findsOneWidget);
    expect(find.text('Profile'), findsOneWidget);

    final theme = Theme.of(tester.element(find.byKey(
      const Key('appNavigationBar'),
    )));
    expect(
      theme.navigationBarTheme.indicatorColor,
      theme.colorScheme.secondaryContainer,
    );
  });

  testWidgets('shows a retryable offline state when Home cannot load circles',
      (WidgetTester tester) async {
    final apiClient = _TestCircleApiClient()
      ..listCirclesError = DioException(
        requestOptions: RequestOptions(path: '/circles'),
        type: DioExceptionType.connectionError,
      );
    await _pumpApp(
      tester,
      _TestAuthController(
        const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        ),
      ),
      circleApiClient: apiClient,
      firebaseToken: 'firebase-token',
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
    expect(find.text('We cannot reach the server right now'), findsOneWidget);

    await tester.tap(find.byKey(const Key('circleLoadRetry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('circleLoadError')), findsNothing);
    expect(apiClient.listCirclesCalls, 2);
  });

  testWidgets('shows the next scheduled session from the current calendar',
      (WidgetTester tester) async {
    final start = DateTime.now().toUtc().add(const Duration(hours: 1));
    final calendar = _TestCalendarController(items: [
      CalendarItem(
        occurrenceKey: 'schedule-1:${start.toIso8601String()}',
        circleId: 'circle-1',
        circleName: 'Tajweed Circle',
        title: 'Review session',
        startsAt: start,
        endsAt: start.add(const Duration(hours: 1)),
        planningTimezone: 'Africa/Cairo',
        state: 'scheduled',
      ),
    ]);
    await _pumpApp(
      tester,
      _TestAuthController(
        const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        ),
      ),
      calendarController: calendar,
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
    expect(find.text('Tajweed Circle'), findsOneWidget);
    expect(find.text('Review session'), findsOneWidget);
  });

  testWidgets('home retains the next session on calendar failure and retries',
      (tester) async {
    final start = DateTime.now().toUtc().add(const Duration(hours: 1));
    final calendar = _TestCalendarController(items: [
      CalendarItem(
        occurrenceKey: 'session-1',
        circleId: 'circle-1',
        circleName: 'Tajweed Circle',
        title: 'Review session',
        startsAt: start,
        endsAt: start.add(const Duration(hours: 1)),
        planningTimezone: 'Africa/Cairo',
        state: 'scheduled',
      ),
    ]);
    final circles = _TestCircleApiClient();
    await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        )),
        calendarController: calendar,
        circleApiClient: circles,
        firebaseToken: 'token');
    await tester.pumpAndSettle();
    calendar.failNext = true;
    await calendar.load();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('homeCalendarError')), findsOneWidget);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
    expect(calendar.loadCalls, 2);
    await tester.tap(find.descendant(
        of: find.byKey(const Key('homeCalendarError')),
        matching: find.text('Retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('homeCalendarError')), findsNothing);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
  });

  testWidgets(
      'home offers localized calendar retry when no session is available',
      (tester) async {
    final calendar = _TestCalendarController()..failNext = true;
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
      )),
      calendarController: calendar,
      platformLocale: const Locale('ar'),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('تعذّر تحميل التقويم. حاول مرة أخرى لمعرفة جلساتك القادمة.'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('homeNextSession')), findsNothing);
    await tester.tap(find.descendant(
      of: find.byKey(const Key('homeCalendarError')),
      matching: find.text('إعادة المحاولة'),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('homeCalendarError')), findsNothing);
  });

  testWidgets('home follows the design with a named greeting and quick actions',
      (WidgetTester tester) async {
    final start = DateTime.now().toUtc().add(const Duration(days: 1));
    final circleApi = _TestCircleApiClient()
      ..circles = [
        CircleSummary(
          id: 'circle-1',
          name: 'حلقة الإتقان',
          description: 'المراجعة: الجزء الخامس',
          maxCapacity: 20,
          genderRestriction: 'mixed',
          language: 'ar',
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      ];
    await _pumpApp(
      tester,
      _TestAuthController(
        AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
          user: BackendUser(
            termsVersion: currentTermsVersion,
            id: 'user-1',
            firebaseUid: 'firebase-1',
            displayName: 'كريم',
            preferredLanguage: 'ar',
            birthYear: 1990,
            createdAt: DateTime.utc(2026, 1, 1),
          ),
        ),
      ),
      circleApiClient: circleApi,
      calendarController: _TestCalendarController(items: [
        CalendarItem(
          occurrenceKey: 'schedule-1:${start.toIso8601String()}',
          circleId: 'circle-1',
          circleName: 'حلقة الإتقان',
          title: 'مراجعة سورة البقرة',
          startsAt: start,
          endsAt: start.add(const Duration(hours: 1)),
          planningTimezone: 'Africa/Cairo',
          state: 'scheduled',
        ),
      ]),
      firebaseToken: 'firebase-token',
      platformLocale: const Locale('ar'),
    );
    await tester.pumpAndSettle();

    expect(find.byType(Banner), findsNothing);
    expect(find.text('حِلْقَتي'), findsOneWidget);
    expect(find.byKey(const Key('homeProfileAction')), findsOneWidget);
    expect(
      tester.widget<Text>(find.byKey(const Key('homeGreeting'))).data,
      'أهلاً، كريم',
    );
    expect(find.byKey(const Key('homeQuickDiscover')), findsOneWidget);
    expect(find.byKey(const Key('homeQuickInvite')), findsOneWidget);
    expect(find.byKey(const Key('homeNextSession')), findsOneWidget);
    final nextSession = tester.widget<Card>(
      find.byKey(const Key('homeNextSession')),
    );
    final scheme = Theme.of(
      tester.element(find.byKey(const Key('homeNextSession'))),
    ).colorScheme;
    expect(
      nextSession.color,
      scheme.brightness == Brightness.light ? scheme.primary : scheme.surface,
    );
    await tester.scrollUntilVisible(
      find.byKey(const Key('homeCircle-circle-1')),
      300,
    );
    expect(find.byKey(const Key('homeCircle-circle-1')), findsOneWidget);
    expect(find.byKey(const Key('homeCircleInitial-circle-1')), findsOneWidget);

    await tester.scrollUntilVisible(
      find.byKey(const Key('homeQuickDiscover')),
      -300,
    );
    await tester.tap(find.byKey(const Key('homeQuickDiscover')));
    await tester.pumpAndSettle();
    expect(find.byType(CircleDiscoveryScreen), findsOneWidget);
  });

  testWidgets('dark home uses green quick actions and circle initials',
      (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final circleApi = _TestCircleApiClient()
      ..circles = [
        CircleSummary(
          id: 'circle-1',
          name: 'Circle',
          description: '',
          maxCapacity: 20,
          genderRestriction: 'mixed',
          language: 'ar',
          createdAt: DateTime.utc(2026),
        ),
      ];
    await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'session-1')),
        circleApiClient: circleApi,
        firebaseToken: 'token');
    await tester.pumpAndSettle();
    final quick = find.descendant(
      of: find.byKey(const Key('homeQuickDiscover')),
      matching: find.byIcon(Icons.search),
    );
    final scheme = Theme.of(tester.element(quick)).colorScheme;
    expect(tester.widget<Icon>(quick).color, scheme.primary);
    await tester.scrollUntilVisible(
        find.byKey(const Key('homeCircleInitial-circle-1')), 300);
    expect(
        tester
            .widget<Text>(find.byKey(const Key('homeCircleInitial-circle-1')))
            .style!
            .color,
        scheme.primary);
  });

  testWidgets('home invite quick action opens the invite form',
      (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(
        const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        ),
      ),
      firebaseToken: 'firebase-token',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('homeQuickInvite')));
    await tester.pumpAndSettle();
    expect(find.byType(CircleJoinScreen), findsOneWidget);
  });

  testWidgets('switches to the chats tab', (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(
        const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        ),
      ),
      firebaseToken: 'firebase-token',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Chats'));
    await tester.pumpAndSettle();

    expect(find.byType(ChatsScreen), findsOneWidget);
    expect(find.byKey(const Key('chatsEmpty')), findsOneWidget);
  });

  testWidgets('switches to the circles tab', (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.authenticated)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Circles'));
    await tester.pumpAndSettle();

    expect(find.byType(CircleDiscoveryScreen), findsOneWidget);
    expect(
      tester
          .getSemantics(find.text('Circles'))
          .flagsCollection
          .isSelected
          .toString(),
      endsWith('isTrue'),
    );
  });

  testWidgets('switching back to Home resets a pushed detail screen',
      (WidgetTester tester) async {
    final apiClient = _TestCircleApiClient()
      ..circles = [
        CircleSummary(
          id: 'circle-1',
          name: 'Circle',
          description: null,
          maxCapacity: 10,
          genderRestriction: 'unspecified',
          language: 'en',
          createdAt: DateTime.utc(2026, 8, 1),
        ),
      ];
    await _pumpApp(
      tester,
      _TestAuthController(
        const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        ),
      ),
      circleApiClient: apiClient,
      firebaseToken: 'firebase-token',
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('homeCircle-circle-1')));
    await tester.pumpAndSettle();
    expect(find.text('Circle details'), findsOneWidget);

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();

    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.text('Circle details'), findsNothing);
  });

  testWidgets('switches to the profile tab and logs out',
      (WidgetTester tester) async {
    // Tall viewport keeps the logout button on-screen without scrolling —
    // deterministic across Flutter versions and the IndexedStack branches.
    tester.view.physicalSize = const Size(800, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.authenticated)),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(ProfileScreen), findsOneWidget);

    await tester.tap(find.byKey(const Key('logoutButton')));
    await tester.pump();

    expect(find.byKey(const Key('openLogin')), findsOneWidget);
    expect(find.byType(ProfileScreen), findsNothing);
  });

  group('closing the account', () {
    Future<_TestAuthController> close(
        WidgetTester tester, FakeClosureApi api) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final auth = _TestAuthController(const AuthState(
          status: AuthStatus.authenticated, sessionId: 'session-1'));
      await _pumpApp(
        tester,
        auth,
        // The phone is English and the person reads Arabic.
        platformLocale: const Locale('en'),
        profileToLoad: ProfileUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          displayName: 'Ali',
          preferredLanguage: 'ar',
          createdAt: DateTime.utc(2026),
        ),
        overrides: [
          firebaseAuthProvider
              .overrideWithValue(FakeFirebaseAuth(FakePasswordUser())),
          profileApiClientProvider.overrideWithValue(api),
        ],
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      for (final key in ['deleteAccountTile', 'closureChoice_deactivation']) {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }
      await tester.enterText(
          find.byKey(const Key('closurePasswordField')), 'secret');
      await tester.tap(find.byKey(const Key('closureConfirmButton')));
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('shows the result in their language, then the welcome screen',
        (tester) async {
      await close(tester, FakeClosureApi());
      expect(find.byType(ProfileScreen), findsNothing);
      expect(find.text('حسابك متوقف مؤقتًا'), findsOneWidget);

      await tester.tap(find.byKey(const Key('accountClosedDone')));
      await tester.pumpAndSettle();
      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(Directionality.of(tester.element(find.byType(WelcomeScreen))),
          TextDirection.ltr);
    });

    testWidgets('a session that ends after a lost answer says to check',
        (tester) async {
      final auth = await close(
          tester,
          FakeClosureApi()
            ..answers.add(connectionFailure(DioExceptionType.receiveTimeout)));
      auth.becomeUnauthenticated();
      await tester.pumpAndSettle();
      expect(find.text('تحقق من حسابك'), findsOneWidget);
    });
  });

  testWidgets('auth loss clears the protected route stack',
      (WidgetTester tester) async {
    final controller = _TestAuthController(
      const AuthState(status: AuthStatus.authenticated),
    );
    await _pumpApp(tester, controller);
    await tester.pumpAndSettle();

    controller.becomeUnauthenticated();
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('openLogin')), findsOneWidget);
    expect(find.byKey(const Key('appNavigationBar')), findsNothing);
  });

  testWidgets('auth transition resets profile state for the next session',
      (WidgetTester tester) async {
    final profileControllers = <_TestProfileController>[];
    final controller = _TestAuthController(
      const AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-a',
      ),
    );
    await _pumpApp(
      tester,
      controller,
      profileControllers: profileControllers,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();
    final profileControllerForSessionA = profileControllers.single;

    controller.becomeUnauthenticated();
    await tester.pumpAndSettle();

    expect(profileControllerForSessionA.isDisposed, isTrue);

    controller.becomeAuthenticated('session-b');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Profile'));
    await tester.pumpAndSettle();

    expect(profileControllers, hasLength(2));
    expect(profileControllers.last, isNot(same(profileControllerForSessionA)));
  });

  testWidgets('welcome screen uses Arabic labels in RTL',
      (WidgetTester tester) async {
    await tester.pumpWidget(
      const ProviderScope(
        child: MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: WelcomeScreen(),
          ),
        ),
      ),
    );

    expect(find.text('حلقاتي'), findsOneWidget);
    expect(find.text('تسجيل الدخول'), findsOneWidget);
    expect(find.text('إنشاء حساب'), findsOneWidget);
  });

  testWidgets('router builds with halaqaty light theme by default',
      (WidgetTester tester) async {
    await _pumpApp(
      tester,
      _TestAuthController(const AuthState(status: AuthStatus.unauthenticated)),
    );

    final materialApp = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(materialApp.theme?.colorScheme.primary, const Color(0xFF1B7E3C));
  });

  group('wave 4 auth tap budgets (US5)', () {
    testWidgets('complete sign-in from welcome within the 2-action budget',
        (WidgetTester tester) async {
      final controller = _TestAuthController(
        const AuthState(status: AuthStatus.unauthenticated),
      );
      await _pumpApp(tester, controller);

      // Action 1 of 2: open the login form.
      await tester.tap(find.byKey(const Key('openLogin')));
      await tester.pumpAndSettle();
      expect(find.byType(LoginScreen), findsOneWidget);

      // Typing does not count against the budget; submission is action 2.
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(find.byKey(const Key('passwordField')), 'secret1');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(controller.signInCalls, 1);
    });

    testWidgets(
        'complete registration from welcome within the 2-action '
        'budget', (WidgetTester tester) async {
      final controller = _TestAuthController(
        const AuthState(status: AuthStatus.unauthenticated),
      );
      await _pumpApp(tester, controller);

      // Action 1 of 2: open the registration form.
      await tester.tap(find.byKey(const Key('openRegister')));
      await tester.pumpAndSettle();
      expect(find.byType(RegisterScreen), findsOneWidget);

      await tester.enterText(
          find.byKey(const Key('displayNameField')), 'Ahmad');
      await tester.enterText(find.byKey(const Key('emailField')), 'a@b.com');
      await tester.enterText(
          find.byKey(const Key('passwordField')), 'password123');
      await tester.tap(find.byKey(const Key('submitButton')));
      await tester.pump();

      expect(controller.registerCalls, 1);
      expect(controller.lastPreferredLanguage, 'en');
    });
  });

  group('app locale and direction (US1)', () {
    Locale appLocaleOf(WidgetTester tester) => ProviderScope.containerOf(
          tester.element(find.byType(MaterialApp)),
        ).read(appLocaleControllerProvider);

    TextDirection directionOf(WidgetTester tester, Finder finder) =>
        Directionality.of(tester.element(finder));

    // T075 (audit G-28): Flutter's own date and time pickers, used by the
    // schedule editor and notification preferences, follow the app language.
    for (final (language, cancel, selectDate, selectTime) in [
      ('ar', 'الإلغاء', 'اختيار التاريخ', 'اختيار الوقت'),
      ('en', 'Cancel', 'Select date', 'Select time'),
    ]) {
      testWidgets('date and time pickers speak the app language ($language)',
          (WidgetTester tester) async {
        await _pumpApp(
          tester,
          _TestAuthController(
            const AuthState(status: AuthStatus.unauthenticated),
          ),
          platformLocale: Locale(language),
        );
        final context = tester.element(find.byType(WelcomeScreen));
        expect(Localizations.localeOf(context).languageCode, language);

        unawaited(showDatePicker(
          context: context,
          initialDate: DateTime(2026, 10, 6),
          firstDate: DateTime(2026),
          lastDate: DateTime(2027),
        ));
        await tester.pumpAndSettle();
        expect(find.text(selectDate), findsOneWidget);
        expect(find.text(cancel), findsOneWidget);
        await tester.tap(find.text(cancel));
        await tester.pumpAndSettle();

        unawaited(showTimePicker(
          context: context,
          initialTime: const TimeOfDay(hour: 9, minute: 30),
        ));
        await tester.pumpAndSettle();
        expect(find.text(selectTime), findsOneWidget);
        expect(find.text(cancel), findsOneWidget);
        await tester.tap(find.text(cancel));
        await tester.pumpAndSettle();
      });
    }

    testWidgets('unsupported platform locale falls back to Arabic RTL',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
        platformLocale: const Locale('fr'),
      );

      expect(appLocaleOf(tester), const Locale('ar'));
      expect(
        directionOf(tester, find.byType(WelcomeScreen)),
        TextDirection.rtl,
      );
      expect(find.text('حلقاتي'), findsOneWidget);
    });

    testWidgets('Arabic platform locale selects Arabic RTL',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
        platformLocale: const Locale('ar'),
      );

      expect(appLocaleOf(tester), const Locale('ar'));
      expect(
        directionOf(tester, find.byType(WelcomeScreen)),
        TextDirection.rtl,
      );
    });

    testWidgets('English platform locale selects English LTR',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
      );

      expect(appLocaleOf(tester), const Locale('en'));
      expect(
        directionOf(tester, find.byType(WelcomeScreen)),
        TextDirection.ltr,
      );
      expect(find.text('Halaqaty'), findsOneWidget);
    });

    testWidgets('registration language selection updates locale immediately',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
        platformLocale: const Locale('ar'),
      );
      await tester.tap(find.byKey(const Key('openRegister')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('languageDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('الإنجليزية').last);
      await tester.pumpAndSettle();

      expect(appLocaleOf(tester), const Locale('en'));
      expect(
        directionOf(tester, find.byType(RegisterScreen)),
        TextDirection.ltr,
      );
    });

    testWidgets('the account language applies before the profile opens',
        (WidgetTester tester) async {
      final auth = _TestAuthController(const AuthState());
      await _pumpApp(tester, auth, platformLocale: const Locale('ar'));

      auth.state = AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
        user: BackendUser(
          termsVersion: currentTermsVersion,
          id: 'user-1',
          firebaseUid: 'firebase-1',
          preferredLanguage: 'en',
          birthYear: 1990,
          createdAt: DateTime.utc(2026),
        ),
      );
      await tester.pumpAndSettle();

      expect(appLocaleOf(tester), const Locale('en'));
      expect(directionOf(tester, find.byType(HomeScreen)), TextDirection.ltr);
    });

    testWidgets('Profile opens the notification settings',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'session-1')),
        overrides: [
          notificationPreferencesControllerProvider
              .overrideWith((_) => _TestNotificationPreferences()),
        ],
        profileToLoad: ProfileUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          displayName: 'Karim',
          preferredLanguage: 'en',
          createdAt: DateTime.utc(2026),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();

      final entry = find.byKey(const Key('profileNotificationsEntry'));
      await tester.ensureVisible(entry);
      await tester.tap(entry);
      await tester.pumpAndSettle();

      expect(find.byType(NotificationPreferencesScreen), findsOneWidget);
    });

    testWidgets('successful profile load applies preferred language',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        platformLocale: const Locale('ar'),
        profileToLoad: ProfileUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          fullName: 'Karim Fadel',
          displayName: 'Karim',
          bio: null,
          country: 'EG',
          preferredLanguage: 'en',
          phone: null,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('حسابي'));
      await tester.pumpAndSettle();

      expect(appLocaleOf(tester), const Locale('en'));
      expect(
        directionOf(tester, find.byType(ProfileScreen)),
        TextDirection.ltr,
      );
    });

    testWidgets(
        'changing the language updates locale and rebuilds the app router',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        platformLocale: const Locale('ar'),
        profileToLoad: ProfileUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          fullName: 'Karim Fadel',
          displayName: 'Karim',
          bio: null,
          country: 'EG',
          preferredLanguage: 'ar',
          phone: null,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
        profileUpdateResult: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('حسابي'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('profileLanguageDropdown')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('English'));
      await tester.pumpAndSettle();

      expect(appLocaleOf(tester), const Locale('en'));
      expect(
        directionOf(tester, find.byType(ProfileScreen)),
        TextDirection.ltr,
      );
    });

    testWidgets('logout restores the platform locale fallback',
        (WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        platformLocale: const Locale('en'),
        profileToLoad: ProfileUser(
          id: 'user-1',
          firebaseUid: 'firebase-1',
          fullName: 'Karim Fadel',
          displayName: 'Karim',
          bio: null,
          country: 'EG',
          preferredLanguage: 'ar',
          phone: null,
          createdAt: DateTime.utc(2026, 1, 1),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Profile'));
      await tester.pumpAndSettle();
      expect(appLocaleOf(tester), const Locale('ar'));

      await tester.ensureVisible(find.byKey(const Key('logoutButton')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('logoutButton')));
      await tester.pumpAndSettle();

      expect(appLocaleOf(tester), const Locale('en'));
      expect(
        directionOf(tester, find.byType(WelcomeScreen)),
        TextDirection.ltr,
      );
    });

    testWidgets('protected redirect keeps unauthenticated users off the shell',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
      );
      await tester.pumpAndSettle();

      final router = tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .routerConfig! as GoRouter;
      router.go('/home');
      await tester.pumpAndSettle();

      expect(find.byType(WelcomeScreen), findsOneWidget);
      expect(find.byKey(const Key('appNavigationBar')), findsNothing);
    });
  });

  group('shell quality gates (US1)', () {
    testWidgets('navigation destinations and welcome actions meet 48dp',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.authenticated),
        ),
      );
      await tester.pumpAndSettle();

      for (final label in ['Home', 'Circles', 'Chats', 'Profile']) {
        expect(
          find.descendant(
            of: find.byKey(const Key('appNavigationBar')),
            matching: find.text(label),
          ),
          findsOneWidget,
        );
      }
      final destinations = find.descendant(
        of: find.byKey(const Key('appNavigationBar')),
        matching: find.byType(NavigationDestination),
      );
      expect(destinations, findsNWidgets(4));
      for (var i = 0; i < 4; i++) {
        expect(
          tester.getSize(destinations.at(i)).height,
          greaterThanOrEqualTo(48),
        );
      }
    });

    testWidgets('welcome actions meet 48dp targets',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('openLogin')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('openLogin'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(find.byKey(const Key('openRegister')), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const Key('openRegister'))).height,
        greaterThanOrEqualTo(48),
      );
    });

    testWidgets('splash loading is branded and semantically labelled',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(const AuthState(status: AuthStatus.unknown)),
      );

      expect(find.byType(LogoPen), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 600));
      final semantics = tester.getSemantics(
        find.byKey(const Key('authInitializing')),
      );
      expect(semantics.label, isNotEmpty);
    });

    testWidgets('selected tab changes icon shape, not color alone',
        (WidgetTester tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(status: AuthStatus.authenticated),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.home), findsOneWidget);
      expect(find.byIcon(Icons.groups_outlined), findsOneWidget);

      await tester.tap(find.text('Circles'));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.home_outlined), findsOneWidget);
      expect(find.byIcon(Icons.groups), findsOneWidget);
    });

    testWidgets('dark theme keeps selected-state meaning and font mapping',
        (WidgetTester tester) async {
      final dark = halaqatyDarkTheme();
      expect(dark.scaffoldBackgroundColor, const Color(0xFF191B1E));
      expect(dark.colorScheme.surface, const Color(0xFF2A2F35));
      expect(
        dark.colorScheme.surfaceContainerHighest,
        const Color(0xFF383F47),
      );
      expect(dark.colorScheme.primary, const Color(0xFF75CE8D));
      expect(dark.colorScheme.secondary, const Color(0xFFD6C08A));
      expect(dark.colorScheme.onSurface, const Color(0xFFF4F5F6));
      expect(
        dark.navigationBarTheme.indicatorColor,
        dark.colorScheme.primary,
      );
      final labelStyle =
          dark.navigationBarTheme.labelTextStyle?.resolve(const {});
      expect(labelStyle?.fontWeight, FontWeight.w600);

      // Frozen bundled-font mapping: title/label/button request 600 (Poppins
      // SemiBold / Cairo Bold fallback); display/headline/body request 400.
      expect(dark.textTheme.titleLarge?.fontWeight, FontWeight.w600);
      expect(dark.textTheme.titleMedium?.fontWeight, FontWeight.w600);
      expect(dark.textTheme.labelLarge?.fontWeight, FontWeight.w600);
      expect(dark.textTheme.bodyLarge?.fontWeight, FontWeight.w400);
      expect(dark.textTheme.headlineSmall?.fontWeight, FontWeight.w400);
      // Arabic/Quranic lines keep height at least 1.5 in both themes.
      expect(dark.textTheme.bodyLarge?.height, greaterThanOrEqualTo(1.5));

      final light = halaqatyLightTheme();
      expect(light.textTheme.titleLarge?.fontWeight, FontWeight.w600);
      expect(light.textTheme.bodyLarge?.fontWeight, FontWeight.w400);
      expect(light.textTheme.bodyLarge?.height, greaterThanOrEqualTo(1.5));
    });
  });

  group('home and chats states (US1)', () {
    for (final locale in [const Locale('ar'), const Locale('en')]) {
      testWidgets(
          'home quick actions remain readable at 200% in ${locale.languageCode}',
          (tester) async {
        await tester.binding.setSurfaceSize(const Size(320, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await _pumpApp(
            tester,
            _TestAuthController(const AuthState(
                status: AuthStatus.authenticated, sessionId: 'session-1')),
            circleApiClient: _TestCircleApiClient(),
            firebaseToken: 'token',
            platformLocale: locale);
        await tester.pumpAndSettle();
        for (final entry in [
          (
            const Key('homeQuickDiscover'),
            locale.languageCode == 'ar' ? 'اكتشاف حلقة' : 'Discover a circle'
          ),
          (
            const Key('homeQuickInvite'),
            locale.languageCode == 'ar' ? 'رابط الدعوة' : 'Invite link'
          ),
          (
            const Key('homeQuickProgress'),
            locale.languageCode == 'ar' ? 'تقدمي' : 'My progress'
          ),
        ]) {
          final action = find.byKey(entry.$1);
          await tester.ensureVisible(action);
          await tester.pumpAndSettle();
          expect(
              tester
                  .renderObject<RenderParagraph>(find.text(entry.$2))
                  .didExceedMaxLines,
              isFalse);
          expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
          expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
          expect(action.hitTestable(), findsOneWidget);
        }
      });
    }
    testWidgets('home circle name remains readable at large text',
        (tester) async {
      const name = 'حلقة طويلة لتعليم تلاوة القرآن الكريم ومراجعته';
      const description = 'مراجعة وحفظ آيات القرآن الكريم مع شرح معانيها';
      final api = _TestCircleApiClient()
        ..circles = [
          CircleSummary(
            id: 'long-name',
            name: name,
            description: description,
            maxCapacity: 20,
            genderRestriction: 'unspecified',
            language: 'ar',
            createdAt: DateTime.utc(2026),
          )
        ];
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pumpApp(
          tester,
          _TestAuthController(const AuthState(
              status: AuthStatus.authenticated, sessionId: 'session-1')),
          circleApiClient: api,
          firebaseToken: 'token',
          platformLocale: const Locale('ar'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text(name), 200);
      final paragraph = tester.renderObject<RenderParagraph>(find.text(name));
      expect(paragraph.didExceedMaxLines, isFalse);
      final descriptionParagraph =
          tester.renderObject<RenderParagraph>(find.text(description));
      expect(descriptionParagraph.didExceedMaxLines, isFalse);
      final tile = find.byKey(const Key('homeCircle-long-name'));
      expect(
          tester
              .getRect(tile)
              .contains(tester.getBottomLeft(find.text(description))),
          isTrue);
      await tester.ensureVisible(tile);
      await tester.pumpAndSettle();
      expect(tile.hitTestable(), findsOneWidget);
    });
    CircleSummary circle(String id) => CircleSummary(
          id: id,
          name: 'Circle $id',
          description: null,
          maxCapacity: 10,
          genderRestriction: 'unspecified',
          language: 'en',
          createdAt: DateTime.utc(2026, 8, 1),
        );

    DioException connectionError() => DioException(
          requestOptions: RequestOptions(path: '/circles'),
          type: DioExceptionType.connectionError,
        );

    testWidgets('home shows branded loading while circles load',
        (WidgetTester tester) async {
      final apiClient = _TestCircleApiClient()
        ..listCirclesCompleter = Completer<List<CircleSummary>>();
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        circleApiClient: apiClient,
        firebaseToken: 'firebase-token',
      );
      await tester.pump();

      expect(find.byKey(const Key('homeLoading')), findsOneWidget);
      expect(find.byType(HalaqatyLogo), findsWidgets);

      apiClient.listCirclesCompleter!.complete(const []);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('homeNoCircles')), findsOneWidget);
    });

    testWidgets(
        'home shows an error instead of an empty state on initial failure',
        (WidgetTester tester) async {
      final apiClient = _TestCircleApiClient()
        ..listCirclesError = connectionError();
      await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
          status: AuthStatus.authenticated,
          sessionId: 'session-1',
        )),
        circleApiClient: apiClient,
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
      await tester.drag(find.byType(ListView).first, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('homeNoCircles')), findsNothing);
    });

    testWidgets(
        'home keeps circles visible with a stale notice when refresh '
        'fails', (WidgetTester tester) async {
      final apiClient = _TestCircleApiClient()..circles = [circle('circle-1')];
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        circleApiClient: apiClient,
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();
      final homeCircle = find.byKey(const Key('homeCircle-circle-1'));
      await tester.scrollUntilVisible(homeCircle, 250);
      expect(find.byKey(const Key('homeCircle-circle-1')), findsOneWidget);

      apiClient.listCirclesError = connectionError();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(HomeScreen)),
      );
      await container
          .read(circleDiscoveryControllerProvider.notifier)
          .loadMyCircles();
      await tester.pump();

      expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
      await tester.scrollUntilVisible(homeCircle, 250);
      expect(find.byKey(const Key('homeCircle-circle-1')), findsOneWidget);

      await tester.scrollUntilVisible(
        find.byKey(const Key('circleLoadRetry')),
        -250,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('circleLoadRetry')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('circleLoadError')), findsNothing);
      await tester.scrollUntilVisible(homeCircle, 250);
      expect(find.byKey(const Key('homeCircle-circle-1')), findsOneWidget);
    });

    testWidgets(
        'chats shows a retryable error instead of empty when load '
        'fails', (WidgetTester tester) async {
      // The error is armed after Home's initial load so it hits the Chats
      // tab's own load (the fake consumes each armed error once).
      final apiClient = _TestCircleApiClient();
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        circleApiClient: apiClient,
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();

      apiClient.listCirclesError = connectionError();
      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
      expect(find.byKey(const Key('chatsEmpty')), findsNothing);
    });

    testWidgets(
        'chats keeps conversations visible with a stale notice when '
        'refresh fails', (WidgetTester tester) async {
      final apiClient = _TestCircleApiClient()..circles = [circle('circle-1')];
      await _pumpApp(
        tester,
        _TestAuthController(
          const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        ),
        circleApiClient: apiClient,
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Chats'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chatCircle-circle-1')), findsOneWidget);

      apiClient.listCirclesError = connectionError();
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ChatsScreen)),
      );
      await container
          .read(circleDiscoveryControllerProvider.notifier)
          .loadMyCircles();
      await tester.pump();

      expect(find.byKey(const Key('chatCircle-circle-1')), findsOneWidget);
      expect(find.byKey(const Key('circleLoadError')), findsOneWidget);
    });
  });

  group('profile completion gate (OQ-069, ADR-040)', () {
    BackendUser user({int? birthYear}) => BackendUser(
          termsVersion: currentTermsVersion,
          id: 'user-1',
          firebaseUid: 'firebase-1',
          displayName: 'Ali',
          preferredLanguage: 'ar',
          birthYear: birthYear,
          createdAt: DateTime.utc(2026),
        );

    final incompleteProfile = ProfileUser(
      id: 'user-1',
      firebaseUid: 'firebase-1',
      displayName: 'Ali',
      preferredLanguage: 'ar',
      createdAt: DateTime.utc(2026),
    );

    Future<_TestAuthController> pumpIncomplete(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final auth = _TestAuthController(AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
        user: user(),
      ));
      await _pumpApp(
        tester,
        auth,
        platformLocale: const Locale('ar'),
        profileToLoad: incompleteProfile,
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();
      return auth;
    }

    void expectCompletionScreen(WidgetTester tester) {
      expect(find.byKey(const Key('profileCompletionIntro')), findsOneWidget);
      expect(find.text('أكمل ملفك الشخصي'), findsOneWidget);
      expect(find.byType(HomeScreen), findsNothing);
      expect(find.byKey(const Key('appNavigationBar')), findsNothing);
    }

    testWidgets('a person without a date of birth sees only the Arabic form',
        (tester) async {
      await pumpIncomplete(tester);

      expectCompletionScreen(tester);
      final screen = find.byType(ProfileScreen);
      expect(Directionality.of(tester.element(screen)), TextDirection.rtl);
      expect(find.byType(BackButton), findsNothing);
      expect(find.byKey(const Key('profileProgressEntry')), findsNothing);
      expect(find.byKey(const Key('profileNotificationsEntry')), findsNothing);
      expect(find.byKey(const Key('profileBirthYearField')), findsOneWidget);
      expect(find.text('متابعة'), findsOneWidget);
    });

    testWidgets('every other place leads back to the form', (tester) async {
      await pumpIncomplete(tester);
      final router = GoRouter.of(tester.element(find.byType(ProfileScreen)));

      for (final location in [
        '/home',
        '/circles',
        '/chats',
        '/profile',
        '/notifications',
        '/my-invitations',
      ]) {
        router.go(location);
        await tester.pumpAndSettle();
        expect(router.state.matchedLocation, profileCompletionPath,
            reason: location);
        expectCompletionScreen(tester);
      }
    });

    testWidgets('the form still signs out', (tester) async {
      await pumpIncomplete(tester);

      await tester.ensureVisible(find.byKey(const Key('logoutButton')));
      await tester.tap(find.byKey(const Key('logoutButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('openLogin')), findsOneWidget);
      expect(find.byType(ProfileScreen), findsNothing);
    });

    testWidgets('the form still opens closing the account', (tester) async {
      await pumpIncomplete(tester);

      await tester.ensureVisible(find.byKey(const Key('deleteAccountTile')));
      await tester.tap(find.byKey(const Key('deleteAccountTile')));
      await tester.pumpAndSettle();

      expect(find.byType(AccountClosureScreen), findsOneWidget);
    });

    testWidgets('an age under 13 keeps the person on the form', (tester) async {
      await pumpIncomplete(tester);
      final now = DateTime.now().toUtc();

      await tester.enterText(
          find.byKey(const Key('profileFullNameField')), 'علي محمود');
      await searchInMenu(tester, 'الدولة', 'مصر', 'مصر');
      await chooseBirthDate(tester, now.day, now.month, now.year - 12);
      await tester.ensureVisible(find.byKey(const Key('profileSaveButton')));
      await tester.tap(find.byKey(const Key('profileSaveButton')));
      await tester.pumpAndSettle();

      expect(find.text('حلقاتي حاليًا لمن عمره 13 سنة فأكثر'), findsOneWidget);
      expectCompletionScreen(tester);
    });

    testWidgets('a saved date of birth opens home', (tester) async {
      final auth = await pumpIncomplete(tester);

      auth.applySavedProfileForTest(birthYear: 1995);
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
      expect(find.byKey(const Key('appNavigationBar')), findsOneWidget);
      expect(find.byKey(const Key('profileCompletionIntro')), findsNothing);
    });

    testWidgets('an unread profile does not hold a signed-in person back',
        (tester) async {
      await _pumpApp(
        tester,
        _TestAuthController(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'session-1')),
        firebaseToken: 'firebase-token',
      );
      await tester.pumpAndSettle();

      expect(find.byType(HomeScreen), findsOneWidget);
    });
  });

  group('terms of use gate (OQ-078)', () {
    BackendUser user({String? termsVersion, int? birthYear = 1990}) =>
        BackendUser(
          termsVersion: termsVersion,
          id: 'user-1',
          firebaseUid: 'firebase-1',
          displayName: 'Ali',
          preferredLanguage: 'ar',
          birthYear: birthYear,
          createdAt: DateTime.utc(2026),
        );

    Future<_TestAuthController> pumpWithoutTerms(WidgetTester tester,
        {Locale locale = const Locale('ar'), int? birthYear = 1990}) async {
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final auth = _TestAuthController(AuthState(
        status: AuthStatus.authenticated,
        sessionId: 'session-1',
        user: user(birthYear: birthYear),
      ));
      await _pumpApp(tester, auth,
          platformLocale: locale, firebaseToken: 'firebase-token');
      await tester.pumpAndSettle();
      return auth;
    }

    testWidgets('an account without the terms sees only the Arabic terms',
        (tester) async {
      await pumpWithoutTerms(tester);

      final screen = find.byType(TermsOfUseScreen);
      expect(screen, findsOneWidget);
      expect(Directionality.of(tester.element(screen)), TextDirection.rtl);
      expect(find.text('قبل أن تبدأ'), findsOneWidget);
      expect(find.text('الشروط الكاملة'), findsOneWidget);
      expect(find.text('سياسة الخصوصية'), findsOneWidget);
      expect(find.text('أوافق على الشروط'), findsOneWidget);
      expect(find.byKey(const Key('appNavigationBar')), findsNothing);
      expect(find.byType(BackButton), findsNothing);

      final router = GoRouter.of(tester.element(screen));
      for (final location in ['/home', '/circles', '/chats', '/profile']) {
        router.go(location);
        await tester.pumpAndSettle();
        expect(router.state.matchedLocation, termsOfUsePath, reason: location);
      }
    });

    testWidgets('the terms read in English too', (tester) async {
      await pumpWithoutTerms(tester, locale: const Locale('en'));

      expect(find.text('Before you start'), findsOneWidget);
      expect(find.text('I agree to the terms'), findsOneWidget);
      expect(find.textContaining('48 hours'), findsOneWidget);
    });

    // Apple 1.2 asks the terms to say that abuse is not tolerated.
    for (final (locale, text) in [
      (const Locale('ar'), 'لا تسامح'),
      (const Locale('en'), 'no tolerance for it'),
    ]) {
      testWidgets('the terms say abuse is not tolerated ($locale)',
          (tester) async {
        await pumpWithoutTerms(tester, locale: locale);
        expect(find.textContaining(text), findsOneWidget);
      });
    }

    testWidgets('the terms screen still opens closing the account',
        (tester) async {
      await pumpWithoutTerms(tester);

      await tester.ensureVisible(find.byKey(const Key('termsCloseAccount')));
      await tester.tap(find.byKey(const Key('termsCloseAccount')));
      await tester.pumpAndSettle();

      expect(find.byType(AccountClosureScreen), findsOneWidget);
    });

    testWidgets('agreeing opens home', (tester) async {
      final auth = await pumpWithoutTerms(tester);

      await tester.tap(find.byKey(const Key('termsDataConsent')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('termsAcceptButton')));
      await tester.pumpAndSettle();

      expect(auth.acceptTermsCalls, 1);
      expect(find.byType(TermsOfUseScreen), findsNothing);
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('at sign-up the terms come before the profile form',
        (tester) async {
      await pumpWithoutTerms(tester, birthYear: null);
      expect(find.byType(TermsOfUseScreen), findsOneWidget);
      expect(find.byType(ProfileScreen), findsNothing);
    });

    testWidgets('a failed save keeps the terms and says so', (tester) async {
      final auth = await pumpWithoutTerms(tester);
      auth.acceptTermsResult = TermsAcceptance.failed;

      await tester.tap(find.byKey(const Key('termsDataConsent')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('termsAcceptButton')));
      await tester.pumpAndSettle();

      expect(find.byType(TermsOfUseScreen), findsOneWidget);
      expect(find.text('تعذر حفظ موافقتك، حاول مرة أخرى'), findsOneWidget);
    });

    testWidgets('without the data tick nothing is sent, and it says why',
        (tester) async {
      final auth = await pumpWithoutTerms(tester);
      const reason = 'ضع علامة على الموافقة أولًا لتتمكن من المتابعة.';
      final consent = find.byKey(const Key('termsDataConsent'));
      expect(tester.widget<CheckboxListTile>(consent).value, isFalse);

      await tester.tap(find.byKey(const Key('termsAcceptButton')));
      await tester.pumpAndSettle();
      expect(auth.acceptTermsCalls, 0);
      expect(find.text(reason), findsOneWidget);

      await tester.tap(consent);
      await tester.pumpAndSettle();
      expect(find.text(reason), findsNothing);
    });

    testWidgets('an outdated app is told to update, not that a save failed',
        (tester) async {
      final auth = await pumpWithoutTerms(tester);
      auth.acceptTermsResult = TermsAcceptance.outdatedApp;

      await tester.tap(find.byKey(const Key('termsDataConsent')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('termsAcceptButton')));
      await tester.pumpAndSettle();

      expect(find.text('حدّث التطبيق للمتابعة'), findsOneWidget);
      expect(find.text('تعذر حفظ موافقتك، حاول مرة أخرى'), findsNothing);
      expect(find.byKey(const Key('termsCloseAccount')), findsOneWidget);
      expect(find.byKey(const Key('termsSignOutButton')), findsOneWidget);

      // Losing the connection on a retry does not bring the old text back.
      auth.acceptTermsResult = TermsAcceptance.failed;
      await tester.tap(find.text('حاول مرة أخرى'));
      await tester.pumpAndSettle();
      expect(find.text('حدّث التطبيق للمتابعة'), findsOneWidget);
      expect(find.text('تعذر حفظ موافقتك، حاول مرة أخرى'), findsNothing);
      expect(find.textContaining('تعذر الاتصال'), findsOneWidget);

      auth.acceptTermsResult = TermsAcceptance.accepted;
      await tester.tap(find.text('حاول مرة أخرى'));
      await tester.pumpAndSettle();
      expect(find.byType(HomeScreen), findsOneWidget);
    });

    testWidgets('both texts open from the gate, and Back keeps the tick',
        (tester) async {
      await pumpWithoutTerms(tester);
      final consent = find.byKey(const Key('termsDataConsent'));
      await tester.tap(consent);
      await tester.pump();

      for (final (tile, heading) in [
        ('legalTile-terms', '1. الموافقة على الشروط'),
        ('legalTile-privacy', '1. من المسؤول عن بياناتك'),
      ]) {
        await tester.tap(find.byKey(Key(tile)));
        await tester.pumpAndSettle();
        expect(find.text(heading), findsOneWidget, reason: tile);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
      }

      expect(tester.widget<CheckboxListTile>(consent).value, isTrue);
    });

    testWidgets('both texts open before sign-up', (tester) async {
      final auth = _TestAuthController(
          const AuthState(status: AuthStatus.unauthenticated));
      await _pumpApp(tester, auth, platformLocale: const Locale('en'));
      await tester.pumpAndSettle();
      GoRouter.of(tester.element(find.byKey(const Key('openLogin'))))
          .go('/register');
      await tester.pumpAndSettle();

      for (final name in ['terms', 'privacy']) {
        final link = find.byKey(Key('registerLegal-$name'));
        await tester.ensureVisible(link);
        await tester.tap(link);
        await tester.pumpAndSettle();
        expect(find.byType(LegalTextScreen), findsOneWidget, reason: name);
        await tester.tap(find.byType(BackButton));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('registerEmailNotice')), findsOneWidget);
      }
    });

    testWidgets('the terms screen still signs out', (tester) async {
      await pumpWithoutTerms(tester);

      await tester.tap(find.byKey(const Key('termsSignOutButton')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('openLogin')), findsOneWidget);
    });
  });
}
