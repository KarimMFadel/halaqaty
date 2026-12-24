import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/chats_screen.dart';
import 'package:halaqaty_mobile/app/home_screen.dart';
import 'package:halaqaty_mobile/app/welcome_screen.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_routes.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/account_return_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/auth_screens.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_text_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/password_reset_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/terms_of_use_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/warning_opener.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_history_screen.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_preferences_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closed_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_routes.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/profile_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/calendar_screen.dart';

final _homeNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'homeNavigator');

/// Builds the app router from the current [AuthStatus].
///
/// The router is rebuilt when the auth status changes (status only), which
/// resets navigation on login/logout — matching the previous root watcher's
/// behavior of clearing the protected stack. While [isAccountClosed], every
/// location leads to the result of the closure. While [isReturning], a
/// sign-in reached an account waiting for erasure or closed by app staff, and
/// every location leads to the screen that says so. While [needsProfileCompletion], a signed-in person
/// has not given the date of birth yet: every location leads to the profile
/// completion screen, except closing the account (OQ-069, ADR-040). Before
/// that, while [needsTermsAcceptance], every location leads to the terms of
/// use, except closing the account (OQ-078). The two legal texts open while
/// signed out and in both gates (FR-070).
GoRouter buildHalaqatyRouter(
  AuthStatus status, {
  bool Function()? isAccountClosed,
  bool isReturning = false,
  bool needsTermsAcceptance = false,
  bool needsProfileCompletion = false,
}) {
  return GoRouter(
    initialLocation: '/home',
    redirect: (context, state) {
      final location = state.matchedLocation;
      if (isAccountClosed?.call() ?? false) {
        return location == accountClosedPath ? null : accountClosedPath;
      }
      if (isReturning) {
        return location == accountReturnPath ? null : accountReturnPath;
      }
      if (location.startsWith(legalPathPrefix)) return null;
      switch (status) {
        case AuthStatus.unknown:
          return location == '/splash' ? null : '/splash';
        case AuthStatus.unauthenticated:
          return location == '/welcome' ||
                  location == '/login' ||
                  location == '/register' ||
                  location == passwordResetPath
              ? null
              : '/welcome';
        case AuthStatus.authenticated when needsTermsAcceptance:
          return location == termsOfUsePath ||
                  location.startsWith(accountClosurePath)
              ? null
              : termsOfUsePath;
        case AuthStatus.authenticated when needsProfileCompletion:
          return location == profileCompletionPath ||
                  location.startsWith(accountClosurePath)
              ? null
              : profileCompletionPath;
        case AuthStatus.authenticated:
          return location == '/splash' ||
                  location == '/welcome' ||
                  location == '/login' ||
                  location == '/register' ||
                  location == passwordResetPath ||
                  location == accountClosedPath ||
                  location == termsOfUsePath ||
                  location == profileCompletionPath
              ? '/home'
              : null;
      }
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const HalaqatySplash(),
      ),
      GoRoute(
        path: '/welcome',
        builder: (context, state) => const WelcomeScreen(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: passwordResetPath,
        // The email travels outside the address, so it is not in any route log.
        builder: (context, state) =>
            PasswordResetScreen(initialEmail: state.extra as String? ?? ''),
      ),
      GoRoute(
        path: accountReturnPath,
        builder: (context, state) => const AccountReturnScreen(),
      ),
      GoRoute(
        path: accountClosedPath,
        builder: (context, state) => const AccountClosedScreen(),
      ),
      GoRoute(
        path: termsOfUsePath,
        builder: (context, state) => const TermsOfUseScreen(),
      ),
      ...legalTextRoutes(),
      GoRoute(
        path: profileCompletionPath,
        builder: (context, state) => const ProfileScreen(isCompletion: true),
      ),
      accountClosureRoute(),
      // Pushes over the shell (full-screen center with its own app bar).
      GoRoute(
        path: '/notifications',
        builder: (context, state) => const NotificationHistoryScreen(),
      ),
      GoRoute(
        path: '/notification-settings',
        builder: (context, state) => const NotificationPreferencesScreen(),
      ),
      GoRoute(
        path: '/my-invitations',
        builder: (context, state) => const CircleInvitationInboxScreen(),
      ),
      ownershipRequestRoute(),
      joinRequestsRoute(),
      circleDetailRoute(),
      // A notification opens a recitation or an excuse over whatever is on
      // screen, so Back returns there.
      progressRoute(notificationProgressPath),
      ...excuseRoutes(),
      ...moderationRoutes(),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => WarningOpener(
            child: HalaqatyShell(navigationShell: navigationShell)),
        branches: [
          StatefulShellBranch(
            navigatorKey: _homeNavigatorKey,
            routes: [
              GoRoute(
                path: '/home',
                builder: (context, state) => const HomeScreen(),
              ),
              GoRoute(
                path: '/calendar',
                builder: (context, state) => const CalendarScreen(),
              ),
              progressRoute(homeProgressPath),
            ],
          ),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/circles',
              builder: (context, state) => const CircleDiscoveryScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/chats',
              builder: (context, state) => const ChatsScreen(),
            ),
          ]),
          StatefulShellBranch(routes: [
            GoRoute(
              path: '/profile',
              builder: (context, state) => const ProfileScreen(),
            ),
            progressRoute(profileProgressPath),
          ]),
        ],
      ),
    ],
  );
}

/// App shell with the bottom navigation bar (Home, Circles, Chats, Profile).
class HalaqatyShell extends StatelessWidget {
  const HalaqatyShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      body: navigationShell,
      bottomNavigationBar: NavigationBar(
        key: const Key('appNavigationBar'),
        selectedIndex: navigationShell.currentIndex,
        onDestinationSelected: (index) {
          // Home is the app's landing surface. Return to its route root
          // instead of restoring a pushed circle-detail screen.
          if (index == 0) {
            _homeNavigatorKey.currentState?.popUntil((route) => route.isFirst);
            navigationShell.goBranch(0);
            return;
          }
          navigationShell.goBranch(
            index,
            initialLocation: index == navigationShell.currentIndex,
          );
        },
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: const Icon(Icons.home),
            label: isRtl ? 'الرئيسية' : 'Home',
          ),
          NavigationDestination(
            icon: const Icon(Icons.groups_outlined),
            selectedIcon: const Icon(Icons.groups),
            label: isRtl ? 'الحلقات' : 'Circles',
          ),
          NavigationDestination(
            icon: const Icon(Icons.forum_outlined),
            selectedIcon: const Icon(Icons.forum),
            label: isRtl ? 'المحادثات' : 'Chats',
          ),
          NavigationDestination(
            icon: const Icon(Icons.person_outline),
            selectedIcon: const Icon(Icons.person),
            label: isRtl ? 'حسابي' : 'Profile',
          ),
        ],
      ),
    );
  }
}

/// Branded splash shown while authentication initializes.
class HalaqatySplash extends StatelessWidget {
  const HalaqatySplash({super.key});

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final reduceMotion = MediaQuery.disableAnimationsOf(context) ||
        MediaQuery.accessibleNavigationOf(context);
    const logo = HalaqatyLogo(size: 128);
    return Scaffold(
      body: Center(
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (reduceMotion)
              logo
            else
              TweenAnimationBuilder<double>(
                tween: Tween(begin: 0.98, end: 1),
                duration: const Duration(milliseconds: 400),
                curve: Curves.easeOut,
                child: logo,
                builder: (context, scale, child) =>
                    Transform.scale(scale: scale, child: child),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 228),
              child: SizedBox(
                width: 36,
                height: 36,
                child: reduceMotion
                    ? Semantics(
                        key: const Key('authInitializing'),
                        label: isRtl
                            ? 'جارٍ التحقق من جلستك'
                            : 'Checking your session',
                        child: const Icon(Icons.hourglass_empty),
                      )
                    : CircularProgressIndicator(
                        key: const Key('authInitializing'),
                        semanticsLabel: isRtl
                            ? 'جارٍ التحقق من جلستك'
                            : 'Checking your session',
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
