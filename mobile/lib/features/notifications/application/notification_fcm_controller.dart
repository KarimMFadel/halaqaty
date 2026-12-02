import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';

/// How the user arrived from a notification tap.
enum NotificationOpenIntentKind { coldStart, inAppTap }

/// A recorded notification-open event.
///
/// Records the notification ID and type hint, not the push source reference.
/// Push data may contain a typed source reference; authorized content and
/// routing decisions are resolved from recipient history through REST.
class NotificationOpenIntent {
  const NotificationOpenIntent({
    required this.kind,
    required this.receivedAt,
    this.notificationType,
    this.notificationId,
  });

  final NotificationOpenIntentKind kind;
  final DateTime receivedAt;

  /// Non-authoritative type hint; routing uses the authenticated history item.
  final String? notificationType;
  final String? notificationId;
}

/// App-facet state of FCM message arrival (T026).
///
/// `lastForegroundMessage` drives the in-app alert. Every foreground arrival
/// separately reconciles history and unread state regardless of preferences.
class NotificationFcmState {
  const NotificationFcmState({this.lastForegroundMessage, this.pendingOpen});

  final RemoteMessage? lastForegroundMessage;

  /// Latest notification-open event; the app routes its decision point in
  /// main.dart (T027 seam: a future notification-center route replaces the
  /// `/home` landing).
  final NotificationOpenIntent? pendingOpen;

  NotificationFcmState copyWith({
    RemoteMessage? lastForegroundMessage,
    NotificationOpenIntent? pendingOpen,
  }) {
    return NotificationFcmState(
      lastForegroundMessage:
          lastForegroundMessage ?? this.lastForegroundMessage,
      pendingOpen: pendingOpen ?? this.pendingOpen,
    );
  }
}

/// Subscribes the app to the injected FCM streams (foreground messages,
/// open taps, cold-start resolution). Streams are injected because
/// `FirebaseMessaging.onMessage` / `onMessageOpenedApp` are static streams.
class NotificationFcmController extends StateNotifier<NotificationFcmState> {
  NotificationFcmController({
    required Stream<RemoteMessage> foregroundMessages,
    required Stream<RemoteMessage> openTaps,
    required Future<RemoteMessage?> Function() initialMessage,
    void Function()? onForeground,
  }) : super(const NotificationFcmState()) {
    _foregroundSubscription = foregroundMessages.listen(
      (message) {
        state = state.copyWith(lastForegroundMessage: message);
        onForeground?.call();
      },
    );
    _openTapSubscription = openTaps.listen(
      (message) => _recordOpen(
        NotificationOpenIntentKind.inAppTap,
        notificationType: _notificationType(message),
        notificationId: _notificationId(message),
      ),
    );
    unawaited(_resolveColdStart(initialMessage));
  }

  StreamSubscription<RemoteMessage>? _foregroundSubscription;
  StreamSubscription<RemoteMessage>? _openTapSubscription;

  Future<void> _resolveColdStart(
    Future<RemoteMessage?> Function() initialMessage,
  ) async {
    try {
      final message = await initialMessage();
      if (mounted && message != null) {
        await _recordOpen(
          NotificationOpenIntentKind.coldStart,
          notificationType: _notificationType(message),
          notificationId: _notificationId(message),
        );
      }
    } on FirebaseException {
      // Cold-start resolution is unavailable; the user still lands on the
      // sanctioned shell and the next open recording reconciles.
    }
  }

  void consumeOpen() {
    state = NotificationFcmState(
        lastForegroundMessage: state.lastForegroundMessage);
  }

  String? _notificationType(RemoteMessage message) {
    final type = message.data['type'];
    return type is String ? type : null;
  }

  String? _notificationId(RemoteMessage message) {
    final id = message.data['notification_id'];
    return id is String &&
            RegExp(r'^[0-9a-fA-F]{8}-(?:[0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$')
                .hasMatch(id)
        ? id
        : null;
  }

  Future<void> _recordOpen(
    NotificationOpenIntentKind kind, {
    String? notificationType,
    String? notificationId,
  }) {
    state = state.copyWith(
      pendingOpen: NotificationOpenIntent(
        kind: kind,
        receivedAt: DateTime.now().toUtc(),
        notificationType: notificationType,
        notificationId: notificationId,
      ),
    );
    return Future.value();
  }

  @override
  void dispose() {
    unawaited(_foregroundSubscription?.cancel());
    unawaited(_openTapSubscription?.cancel());
    super.dispose();
  }
}

/// Top-level handler for messages arriving while the app is terminated
/// (required by the FCM plugin; registered from `main.dart`).
///
/// The server persists history/unread before dispatch, so this handler performs
/// no work. Cold-start/open routing resolves the notification from recipient
/// history; authenticated screens fetch source state through REST.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {}

final notificationFcmControllerProvider =
    StateNotifierProvider<NotificationFcmController, NotificationFcmState>(
        (ref) {
  return NotificationFcmController(
    foregroundMessages: FirebaseMessaging.onMessage,
    openTaps: FirebaseMessaging.onMessageOpenedApp,
    initialMessage: () => FirebaseMessaging.instance.getInitialMessage(),
    onForeground: () => unawaited(
        ref.read(notificationHistoryControllerProvider.notifier).load()),
  );
});
