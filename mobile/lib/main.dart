import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/app/app_update.dart';
import 'package:halaqaty_mobile/app/missing_user_loader.dart';
import 'package:halaqaty_mobile/app/router.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_fcm_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_badge.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_permission_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_destination.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_foreground_alert.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/phone_time_zone_saver.dart';
import 'package:halaqaty_mobile/features/progress/data/report_sharer.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';

import 'firebase_options.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  if (defaultTargetPlatform == TargetPlatform.iOS) {
    await FirebaseMessaging.instance
        .setForegroundNotificationPresentationOptions(
      alert: false,
      badge: false,
      sound: false,
    );
  }
  // F-008 T026: top-level background handler. The server persists history
  // and the authoritative unread count and the payload is positional, so
  // the handler performs no work (see
  // features/notifications/application/notification_fcm_controller.dart).
  FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  runApp(const ProviderScope(child: MyApp()));
}

class MyApp extends ConsumerStatefulWidget {
  const MyApp({super.key});

  @override
  ConsumerState<MyApp> createState() => _MyAppState();
}

class _MyAppState extends ConsumerState<MyApp> {
  GoRouter? _router;
  AuthStatus? _routerStatus;
  bool _routerReturning = false;
  bool _routerNeedsProfile = false;
  bool _routerNeedsTerms = false;
  bool _routerAppOutdated = false;
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    // First, so that it sees the answer to the first request.
    ref.read(appOutdatedProvider);
    // Subscribes foreground messages and open taps once for the app
    // lifetime; F-008 T026 routing + presentation consume its state below.
    ref.read(notificationFcmControllerProvider.notifier);
    ref.read(phoneTimeZoneSaverProvider);
    ref.read(reportSharerProvider);
    ref.read(missingUserLoaderProvider);
  }

  Future<void> _openPendingNotification() async {
    final intent = ref.read(notificationFcmControllerProvider).pendingOpen;
    final auth = ref.read(authControllerProvider);
    final sessionId = auth.sessionId;
    if (auth.status != AuthStatus.authenticated ||
        sessionId == null ||
        intent == null ||
        ref.read(appOutdatedProvider)) {
      return;
    }
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted ||
        ref.read(authControllerProvider).status != AuthStatus.authenticated ||
        ref.read(authControllerProvider).sessionId != sessionId ||
        ref.read(notificationFcmControllerProvider).pendingOpen != intent) {
      return;
    }
    final notificationId = intent.notificationId;
    NotificationItem? notification;
    if (notificationId != null) {
      final markedRead = await ref
          .read(notificationHistoryControllerProvider.notifier)
          .markRead(notificationId);
      if (!mounted ||
          ref.read(authControllerProvider).sessionId != sessionId ||
          ref.read(notificationFcmControllerProvider).pendingOpen != intent) {
        return;
      }
      notification = markedRead
          ? await ref
              .read(notificationHistoryControllerProvider.notifier)
              .findNotification(notificationId)
          : null;
      if (!mounted ||
          ref.read(authControllerProvider).status != AuthStatus.authenticated ||
          ref.read(authControllerProvider).sessionId != sessionId ||
          ref.read(notificationFcmControllerProvider).pendingOpen != intent) {
        return;
      }
      if (notification == null) {
        final isArabic =
            ref.read(appLocaleControllerProvider).languageCode == 'ar';
        _messengerKey.currentState?.showMaterialBanner(MaterialBanner(
          content: Text(isArabic
              ? 'تعذّر فتح الإشعار. حاول مجدداً.'
              : 'Could not open notification. Try again.'),
          actions: [
            TextButton(
              onPressed: () {
                if (ref.read(notificationFcmControllerProvider).pendingOpen !=
                    intent) {
                  return;
                }
                _messengerKey.currentState?.hideCurrentMaterialBanner();
                unawaited(_openPendingNotification());
              },
              child: Text(isArabic ? 'إعادة المحاولة' : 'Retry'),
            ),
            TextButton(
              onPressed: () {
                if (ref.read(notificationFcmControllerProvider).pendingOpen !=
                    intent) {
                  return;
                }
                ref
                    .read(notificationFcmControllerProvider.notifier)
                    .consumeOpen();
                _messengerKey.currentState?.hideCurrentMaterialBanner();
              },
              child: Text(isArabic ? 'إغلاق' : 'Dismiss'),
            ),
          ],
        ));
        return;
      }
    }
    final mayOpen = await leaveLiveRoomForNotice(
        ref.read(leaveLiveRoomProvider), notification);
    // A newer notice, or signing out, can replace this one during the question.
    if (!mounted ||
        ref.read(authControllerProvider).status != AuthStatus.authenticated ||
        ref.read(authControllerProvider).sessionId != sessionId ||
        ref.read(notificationFcmControllerProvider).pendingOpen != intent) {
      return;
    }
    final router = _router;
    if (mayOpen &&
        router != null &&
        (notification == null ||
            !openNotificationDestination(router, notification,
                invalidate: ref.invalidate))) {
      router.push('/notifications');
    }
    ref.read(notificationFcmControllerProvider.notifier).consumeOpen();
  }

  Future<void> _syncNativeBadge(int count) async {
    if (defaultTargetPlatform != TargetPlatform.iOS) return;
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      await synchronizeNativeNotificationBadge(
        count,
        badgeEnabled: settings.badge == AppleNotificationSetting.enabled,
      );
    } on PlatformException catch (error) {
      debugPrint('Notification badge sync failed: ${error.code}');
    } on FirebaseException catch (error) {
      debugPrint('Notification badge settings unavailable: ${error.code}');
    } on MissingPluginException {
      // Unsupported platform builds keep the exact in-app count.
    }
  }

  @override
  Widget build(BuildContext context) {
    final authStatus =
        ref.watch(authControllerProvider.select((s) => s.status));
    final isReturning =
        ref.watch(authControllerProvider.select((s) => s.isHeldAtSignIn));
    // Until the date of birth is given, only the profile completion screen
    // opens; completing it rebuilds the router onto home (ADR-040).
    final needsProfile = ref
        .watch(authControllerProvider.select((s) => s.needsProfileCompletion));
    // The terms of use come first, at sign-up and once for older accounts
    // (OQ-078).
    final needsTerms =
        ref.watch(authControllerProvider.select((s) => s.needsTermsAcceptance));
    // It waits for the sign-in state, or the opening animation would start twice.
    final isAppOutdated =
        ref.watch(appOutdatedProvider) && authStatus != AuthStatus.unknown;
    final locale = ref.watch(appLocaleControllerProvider);
    final isArabic = locale.languageCode == 'ar';
    ref.listen<AuthState>(authControllerProvider, (previous, next) {
      if (previous?.status == AuthStatus.authenticated &&
          (next.status != AuthStatus.authenticated ||
              next.sessionId != previous?.sessionId)) {
        final unanswered = ref.read(unansweredClosureProvider);
        if (unanswered != null && unanswered.sessionId == previous?.sessionId) {
          ref.read(closedAccountProvider.notifier).state =
              ClosedAccount(unanswered.kind, isCertain: false);
          ref.read(unansweredClosureProvider.notifier).state = null;
        }
      }
      // A notification of the session that ended, also when a start ended it,
      // is not for the next person.
      if ((previous?.sessionId != null &&
              next.sessionId != previous?.sessionId) ||
          (previous?.status == AuthStatus.unknown &&
              next.status == AuthStatus.unauthenticated)) {
        final hadPendingOpen =
            ref.read(notificationFcmControllerProvider).pendingOpen != null;
        ref.read(notificationFcmControllerProvider.notifier).consumeOpen();
        if (hadPendingOpen) {
          _messengerKey.currentState?.hideCurrentMaterialBanner();
        }
      }
    });
    ref.listen<String?>(authControllerProvider.select((s) => s.errorMessage),
        (previous, error) {
      if ((previous == authLogoutCleanupError ||
              previous == authLocalCleanupError) &&
          error != previous) {
        _messengerKey.currentState?.hideCurrentSnackBar();
      }
      if ((error != authLogoutCleanupError && error != authLocalCleanupError) ||
          previous == error) {
        return;
      }
      _messengerKey.currentState?.showSnackBar(SnackBar(
        duration: const Duration(days: 1),
        content: Text(error == authLocalCleanupError
            ? (isArabic
                ? 'تعذّر إكمال تسجيل الخروج من هذا الجهاز. يرجى المحاولة مجدداً.'
                : authLocalCleanupError)
            : (isArabic
                ? 'تعذّر تسجيل الخروج بأمان. يرجى المحاولة مجدداً.'
                : authLogoutCleanupError)),
        action: SnackBarAction(
          label: isArabic ? 'إعادة المحاولة' : 'Retry',
          onPressed: () =>
              unawaited(ref.read(authControllerProvider.notifier).logout()),
        ),
      ));
    });
    ref.listen<NotificationHistoryState>(
      notificationHistoryControllerProvider,
      (_, state) => unawaited(_syncNativeBadge(state.unreadCount ?? 0)),
    );
    // The account's language applies as soon as the account is known (FR-029).
    ref.listen(authControllerProvider.select((s) => s.user?.preferredLanguage),
        (_, language) {
      if (language != null) {
        ref
            .read(appLocaleControllerProvider.notifier)
            .applyProfileLanguage(language);
      }
    });
    // Signing out drops the locale back to the platform fallback. A person who
    // is told why they were signed out reads it in their own language.
    ref.listen(authControllerProvider.select((s) => s.status), (_, next) {
      if (next == AuthStatus.unauthenticated &&
          ref.read(authControllerProvider).errorMessage !=
              sessionMissingErrorKey &&
          ref.read(closedAccountProvider) == null) {
        ref
            .read(appLocaleControllerProvider.notifier)
            .restorePlatformFallback();
      }
      if (next == AuthStatus.authenticated) {
        unawaited(_openPendingNotification());
        // F-008 T026: the authenticated session is the first relevant push
        // moment — evaluate/request permission before token registration
        // matters (login sign-in and restored sessions both fire this).
        ref
            .read(
              notificationPermissionControllerProvider.notifier,
            )
            .ensurePermissionRequested();
      }
    });
    // The result of a closure stays in the person's language until they leave.
    ref.listen(closedAccountProvider, (_, closed) {
      if (closed == null) {
        ref.read(authControllerProvider.notifier).forgetEndedSignIn();
        ref
            .read(appLocaleControllerProvider.notifier)
            .restorePlatformFallback();
      }
    });
    // So does the page of an account that app staff closed (F-022).
    ref.listen(
        authControllerProvider.select((s) => s.staffClosure?.preferredLanguage),
        (_, language) {
      final locale = ref.read(appLocaleControllerProvider.notifier);
      if (language == null) {
        locale.restorePlatformFallback();
      } else {
        locale.applyProfileLanguage(language);
      }
    });
    // Rebuild the router only on a changed gate, such as the auth status
    // (login/logout clears the protected stack); locale changes must not reset
    // navigation.
    if (_router == null ||
        _routerStatus != authStatus ||
        _routerReturning != isReturning ||
        _routerNeedsProfile != needsProfile ||
        _routerNeedsTerms != needsTerms ||
        _routerAppOutdated != isAppOutdated) {
      _routerStatus = authStatus;
      _routerReturning = isReturning;
      _routerNeedsProfile = needsProfile;
      _routerNeedsTerms = needsTerms;
      _routerAppOutdated = isAppOutdated;
      _router = buildHalaqatyRouter(
        authStatus,
        isAccountClosed: () => ref.read(closedAccountProvider) != null,
        isReturning: isReturning,
        isAppOutdated: isAppOutdated,
        needsTermsAcceptance: needsTerms,
        needsProfileCompletion: needsProfile,
      );
    }
    // F-008 T027 notification-center routing: cold starts and in-app taps
    // open the notice's own screen, or the notification center when it has
    // none, based on the recipient's authorized history.
    ref.listen<NotificationOpenIntent?>(
      notificationFcmControllerProvider.select((state) => state.pendingOpen),
      (previous, open) {
        if (previous != open) {
          _messengerKey.currentState?.hideCurrentMaterialBanner();
        }
        if (open != null) unawaited(_openPendingNotification());
      },
    );
    // F-008 T026: single gentle denied-permission hint (FR-017). The
    // controller gates once-per-install timing and the retry action; this
    // is only the non-blocking display surface (Arabic-first copy).
    ref.listen<bool>(
      notificationPermissionControllerProvider
          .select((state) => state.gentlePromptVisible),
      (_, visible) {
        if (!visible) return;
        // This context is above the app's own messenger.
        final messenger = _messengerKey.currentState;
        if (messenger == null) return;
        final handle = messenger.showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          // It is shown once per install, so it stays longer than an error.
          duration: const Duration(seconds: 10),
          persist: MediaQuery.accessibleNavigationOf(messenger.context),
          content: Text(isArabic
              ? 'فعّل الإشعارات لتعرف متى تبدأ الجلسات.'
              : 'Enable notifications to know when sessions start.'),
          action: SnackBarAction(
            label: isArabic ? 'تفعيل' : 'Enable',
            onPressed: () => ref
                .read(notificationPermissionControllerProvider.notifier)
                .acknowledgePrompt(retry: true),
          ),
        ));
        handle.closed.then((_) {
          if (ref
              .read(notificationPermissionControllerProvider)
              .gentlePromptVisible) {
            ref
                .read(notificationPermissionControllerProvider.notifier)
                .acknowledgePrompt(retry: false);
          }
        });
      },
    );
    return MaterialApp.router(
      scaffoldMessengerKey: _messengerKey,
      title: isArabic ? 'حلقتي' : 'Halaqaty',
      debugShowCheckedModeBanner: false,
      theme: halaqatyLightTheme(),
      darkTheme: halaqatyDarkTheme(),
      // Flutter's own widgets, such as the date and time pickers, follow the
      // app language. The app's own text stays in its label classes.
      locale: locale,
      supportedLocales: appSupportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      // Explicit root Directionality, kept so the direction never depends on
      // locale resolution.
      builder: (context, child) => Directionality(
        textDirection: isArabic ? TextDirection.rtl : TextDirection.ltr,
        child: Stack(
          children: [
            child!,
            const NotificationForegroundAlert(),
          ],
        ),
      ),
      routerConfig: _router!,
    );
  }
}
