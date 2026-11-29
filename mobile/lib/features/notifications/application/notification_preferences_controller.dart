import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';

class NotificationPreferencesState {
  const NotificationPreferencesState({
    this.preferences,
    this.isLoading = false,
    this.isSaving = false,
    this.hasError = false,
  });

  final NotificationPreferences? preferences;
  final bool isLoading;
  final bool isSaving;
  final bool hasError;
}

class NotificationPreferencesController
    extends StateNotifier<NotificationPreferencesState> {
  NotificationPreferencesController({
    required this.repository,
    required this.credentials,
  }) : super(const NotificationPreferencesState());

  final NotificationRepository repository;
  final NotificationCredentialsSource credentials;

  Future<void> load() async {
    if (!mounted) return;
    state = NotificationPreferencesState(
      preferences: state.preferences,
      isLoading: true,
    );
    try {
      final auth = await credentials.load();
      if (!mounted) return;
      final preferences = await repository.getPreferences(
        firebaseIdToken: auth.firebaseIdToken,
        sessionId: auth.sessionId,
      );
      if (!mounted) return;
      state = NotificationPreferencesState(preferences: preferences);
    } catch (_) {
      if (!mounted) return;
      state = NotificationPreferencesState(
        preferences: state.preferences,
        hasError: true,
      );
    }
  }

  Future<void> setTypeEnabled(String type, bool enabled) => _save(
        UpdateNotificationPreferencesRequest(
          types: [(type: type, enabled: enabled)],
        ),
      );

  Future<void> setQuietHours(NotificationQuietHours quietHours) => _save(
        UpdateNotificationPreferencesRequest(quietHours: quietHours),
      );

  Future<void> _save(UpdateNotificationPreferencesRequest request) async {
    if (!mounted) return;
    final current = state.preferences;
    if (current == null || state.isSaving) return;
    state = NotificationPreferencesState(
      preferences: current,
      isSaving: true,
    );
    try {
      final auth = await credentials.load();
      if (!mounted) return;
      final updated = await repository.updatePreferences(
        firebaseIdToken: auth.firebaseIdToken,
        sessionId: auth.sessionId,
        request: request,
      );
      if (!mounted) return;
      state = NotificationPreferencesState(preferences: updated);
    } catch (_) {
      if (!mounted) return;
      state = NotificationPreferencesState(
        preferences: current,
        hasError: true,
      );
    }
  }
}

final notificationPreferencesControllerProvider = StateNotifierProvider<
    NotificationPreferencesController, NotificationPreferencesState>((ref) {
  ref.watch(authControllerProvider.select((state) => state.sessionId));
  return NotificationPreferencesController(
    repository: ref.watch(notificationRepositoryProvider),
    credentials: ref.watch(notificationCredentialsProvider),
  );
});
