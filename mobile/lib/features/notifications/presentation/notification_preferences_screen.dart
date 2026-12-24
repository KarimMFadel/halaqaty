import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_preferences_controller.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_copy.dart';
import 'package:halaqaty_mobile/features/scheduling/presentation/time_zone_field.dart';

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
          ? const HalaqatyLoading(
              words: (ar: 'جارٍ تحميل الإعدادات...', en: 'Loading settings...'))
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
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Above the list, so it is seen from any row.
                    if (state.hasError)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            rtl
                                ? 'تعذّر حفظ الإعدادات. حاول مجدداً.'
                                : 'Could not save settings. Please retry.',
                            style: TextStyle(
                                color: Theme.of(context).colorScheme.error),
                          ),
                        ),
                      ),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.only(bottom: 24),
                        children: [
                          ..._quietHours(
                              preferences.quietHours, state.isSaving, rtl),
                          ..._types(preferences.types, state.isSaving, rtl),
                        ],
                      ),
                    ),
                  ],
                ),
    );
  }

  Widget _header(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
        child: Semantics(header: true, child: SectionHeader(title: title)),
      );

  List<Widget> _quietHours(
          NotificationQuietHours quietHours, bool isSaving, bool rtl) =>
      [
        _header(rtl ? 'ساعات الهدوء' : 'Quiet hours'),
        SwitchListTile(
          key: const Key('quietHoursEnabled'),
          title: Text(rtl ? 'إيقاف تنبيهات الهاتف' : 'Silence phone alerts'),
          subtitle: Text(rtl
              ? 'لا تصلك تنبيهات على الهاتف في هذه الساعات، وتبقى في قائمة الإشعارات.'
              : 'No phone alerts during these hours. They stay in your notification list.'),
          value: quietHours.enabled,
          onChanged: isSaving
              ? null
              : (enabled) => _saveQuietHours(quietHours, quietHours.startLocal,
                  quietHours.endLocal, enabled),
        ),
        ListTile(
          key: const Key('quietHoursStart'),
          title: Text(rtl ? 'البداية' : 'Start'),
          trailing: Text(quietHours.startLocal),
          onTap: isSaving ? null : () => _chooseTime(quietHours, isStart: true),
        ),
        ListTile(
          key: const Key('quietHoursEnd'),
          title: Text(rtl ? 'النهاية' : 'End'),
          trailing: Text(quietHours.endLocal),
          onTap:
              isSaving ? null : () => _chooseTime(quietHours, isStart: false),
        ),
        ListTile(
          title: Text(rtl ? 'المنطقة الزمنية' : 'Time zone'),
          subtitle: Text(timeZoneLabel(quietHours.timezone, rtl)),
        ),
      ];

  List<Widget> _types(
      List<NotificationTypePreference> types, bool isSaving, bool rtl) {
    final byType = {
      for (final type in types)
        if (!staffNotificationTypes.contains(type.type)) type.type: type,
    };
    String text(NotificationLabel label) => rtl ? label.$1 : label.$2;
    final rows = <Widget>[];
    for (final (title, labels) in notificationSettingGroups) {
      final group = [
        for (final MapEntry(key: type, value: label) in labels.entries)
          if (byType.remove(type) case final preference?)
            _type(preference, text(label), isSaving, rtl),
      ];
      if (group.isNotEmpty) rows.addAll([_header(text(title)), ...group]);
    }
    // A newer server may send types that this version does not know.
    if (byType.isNotEmpty) {
      rows.addAll([
        _header(rtl ? 'أخرى' : 'Other'),
        for (final type in byType.values) _type(type, type.type, isSaving, rtl),
      ]);
    }
    return rows;
  }

  Widget _type(
      NotificationTypePreference type, String label, bool isSaving, bool rtl) {
    final key = Key('notificationPreference-${type.type}');
    if (!type.configurable) {
      return ListTile(
        key: key,
        title: Text(label),
        trailing: Text(rtl ? 'دائمًا' : 'Always on'),
      );
    }
    return SwitchListTile(
      key: key,
      title: Text(label),
      value: type.enabled,
      onChanged: isSaving
          ? null
          : (enabled) => ref
              .read(notificationPreferencesControllerProvider.notifier)
              .setTypeEnabled(type.type, enabled),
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
