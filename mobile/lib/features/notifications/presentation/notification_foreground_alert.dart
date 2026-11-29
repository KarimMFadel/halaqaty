import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_fcm_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_copy.dart';

class NotificationForegroundAlert extends ConsumerWidget {
  const NotificationForegroundAlert({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<RemoteMessage?>(
      notificationFcmControllerProvider
          .select((state) => state.lastForegroundMessage),
      (_, message) {
        if (message != null) unawaited(_showAlert(context, ref, message));
      },
    );
    return const SizedBox.shrink();
  }
}

Future<void> _showAlert(
  BuildContext context,
  WidgetRef ref,
  RemoteMessage message,
) async {
  final type = message.data['type'];
  if (type is! String) return;

  final preferenceState = await _loadPreferencesForAlert(context, ref);
  if (preferenceState == null || !context.mounted) return;
  if (preferenceState.hasError ||
      preferenceState.preferences?.types.any(
              (preference) => preference.type == type && preference.enabled) !=
          true) {
    return;
  }

  final copy = resolveNotificationCopy(
    type: type,
    sourceRefType: message.data['source_ref_type'] is String
        ? message.data['source_ref_type'] as String
        : '',
    fallbackTitle: '',
    fallbackBody: '',
    isArabic: ref.read(appLocaleControllerProvider).languageCode == 'ar',
  );
  if (copy.title.isEmpty) return;
  _showSnackBar(context, copy.title);
}

Future<NotificationPreferencesState?> _loadPreferencesForAlert(
  BuildContext context,
  WidgetRef ref,
) async {
  final preferenceState = ref.read(notificationPreferencesControllerProvider);
  if (preferenceState.preferences == null || preferenceState.hasError) {
    await ref.read(notificationPreferencesControllerProvider.notifier).load();
    if (!context.mounted) return null;
    return ref.read(notificationPreferencesControllerProvider);
  }
  return preferenceState;
}

void _showSnackBar(BuildContext context, String message) {
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(
    SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(seconds: 3),
      content: Text(message),
    ),
  );
}
