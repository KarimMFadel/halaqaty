import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_copy.dart';

class NotificationPreferencesScreen extends ConsumerStatefulWidget {
  const NotificationPreferencesScreen({super.key});

  @override
  ConsumerState<NotificationPreferencesScreen> createState() =>
      _NotificationPreferencesScreenState();
}

class _NotificationPreferencesScreenState
    extends ConsumerState<NotificationPreferencesScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(notificationPreferencesControllerProvider.notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<String?>(
      authControllerProvider.select((state) => state.sessionId),
      (_, sessionId) {
        if (sessionId != null) {
          unawaited(
            ref.read(notificationPreferencesControllerProvider.notifier).load(),
          );
        }
      },
    );
    final state = ref.watch(notificationPreferencesControllerProvider);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final preferences = state.preferences;
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: () => context.pop()),
        title: Text(rtl ? 'إعدادات الإشعارات' : 'Notification settings'),
      ),
      body: preferences == null && !state.hasError
          ? const Center(child: CircularProgressIndicator())
          : preferences == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Semantics(
                          liveRegion: true,
                          child: Text(
                            rtl
                                ? 'تعذّر تحميل إعدادات الإشعارات.'
                                : 'Could not load notification settings.',
                            textAlign: TextAlign.center,
                          ),
                        ),
                        TextButton(
                          onPressed: () => ref
                              .read(notificationPreferencesControllerProvider
                                  .notifier)
                              .load(),
                          child: Text(rtl ? 'إعادة المحاولة' : 'Retry'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView(
                  children: [
                    if (state.hasError)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text(rtl
                            ? 'تعذّر حفظ الإعدادات. حاول مجدداً.'
                            : 'Could not save settings. Please retry.'),
                      ),
                    for (final type in preferences.types)
                      SwitchListTile(
                        key: Key('notificationPreference-${type.type}'),
                        title: Text(resolveNotificationCopy(
                          type: type.type,
                          sourceRefType: '',
                          fallbackTitle: type.type,
                          fallbackBody: '',
                          isArabic: rtl,
                        ).title),
                        value: type.enabled,
                        onChanged: !type.configurable || state.isSaving
                            ? null
                            : (enabled) => ref
                                .read(notificationPreferencesControllerProvider
                                    .notifier)
                                .setTypeEnabled(type.type, enabled),
                      ),
                    const Divider(),
                    SwitchListTile(
                      key: const Key('quietHoursEnabled'),
                      title: Text(rtl ? 'ساعات الهدوء' : 'Quiet hours'),
                      value: preferences.quietHours.enabled,
                      onChanged: state.isSaving
                          ? null
                          : (enabled) => _saveQuietHours(
                                preferences.quietHours,
                                preferences.quietHours.startLocal,
                                preferences.quietHours.endLocal,
                                enabled,
                              ),
                    ),
                    ListTile(
                      key: const Key('quietHoursStart'),
                      title: Text(rtl ? 'البداية' : 'Start'),
                      trailing: Text(preferences.quietHours.startLocal),
                      onTap: state.isSaving
                          ? null
                          : () => _chooseTime(
                                preferences.quietHours,
                                isStart: true,
                              ),
                    ),
                    ListTile(
                      key: const Key('quietHoursEnd'),
                      title: Text(rtl ? 'النهاية' : 'End'),
                      trailing: Text(preferences.quietHours.endLocal),
                      onTap: state.isSaving
                          ? null
                          : () => _chooseTime(
                                preferences.quietHours,
                                isStart: false,
                              ),
                    ),
                    ListTile(
                      title: Text(rtl ? 'المنطقة الزمنية' : 'Time zone'),
                      subtitle: Text(preferences.quietHours.timezone),
                    ),
                  ],
                ),
    );
  }

  Future<void> _chooseTime(
    NotificationQuietHours quietHours, {
    required bool isStart,
  }) async {
    final parts =
        (isStart ? quietHours.startLocal : quietHours.endLocal).split(':');
    final selected = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: int.parse(parts[0]),
        minute: int.parse(parts[1]),
      ),
    );
    if (selected == null || !mounted) return;
    final value =
        '${selected.hour.toString().padLeft(2, '0')}:${selected.minute.toString().padLeft(2, '0')}';
    await _saveQuietHours(
      quietHours,
      isStart ? value : quietHours.startLocal,
      isStart ? quietHours.endLocal : value,
      quietHours.enabled,
    );
  }

  Future<void> _saveQuietHours(
    NotificationQuietHours current,
    String start,
    String end,
    bool enabled,
  ) =>
      ref
          .read(notificationPreferencesControllerProvider.notifier)
          .setQuietHours(
            NotificationQuietHours(
              enabled: enabled,
              startLocal: start,
              endLocal: end,
              timezone: current.timezone,
            ),
          );
}
