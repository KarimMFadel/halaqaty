import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_history_controller.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_copy.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_destination.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

/// Notification center: newest-first 30-day history with the exact server
/// unread count. Entry, pull-to-refresh, resume, and reconnect reconcile
/// through the controller's `load()` (realtime contract); a failing refresh
/// keeps loaded rows visible (controller-side rule).
class NotificationHistoryScreen extends ConsumerStatefulWidget {
  const NotificationHistoryScreen({super.key});

  @override
  ConsumerState<NotificationHistoryScreen> createState() =>
      _NotificationHistoryScreenState();
}

class _NotificationHistoryScreenState
    extends ConsumerState<NotificationHistoryScreen> {
  final _pendingReads = <String>{};
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        ref.read(notificationHistoryControllerProvider.notifier).load(),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(notificationHistoryControllerProvider);
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    // Empty-state/error copy is Arabic-first screen copy (item rows use
    // the type-keyed resolver below).
    final emptyTitle = isRtl ? 'لا توجد إشعارات بعد' : 'No notifications yet';
    final emptyHint = isRtl
        ? 'ستظهر الإشعارات هنا عند نشاط حلقاتك.'
        : 'Notifications will appear here as your circles act.';
    final retryLabel = isRtl ? 'إعادة المحاولة' : 'Retry';
    final errorHint = isRtl
        ? 'تعذّر تحميل الإشعارات؛ تحقق من الاتصال وحاول مجدداً.'
        : 'Could not load notifications; check your connection and retry.';

    final Widget body;
    if (state.items.isNotEmpty) {
      body = Column(
        children: [
          if (state.failure != null)
            MaterialBanner(
              content: Text(isRtl
                  ? 'حدث خطأ في الإشعارات. حدّث القائمة للتحقق من حالتها.'
                  : 'Something went wrong with notifications. Refresh the list to check its current state.'),
              actions: [
                TextButton(
                  onPressed: () => ref
                      .read(notificationHistoryControllerProvider.notifier)
                      .load(),
                  child: Text(isRtl ? 'تحديث القائمة' : 'Refresh list'),
                ),
              ],
            ),
          Expanded(child: _historyList(state, isRtl)),
        ],
      );
    } else {
      switch (state.status) {
        case NotificationHistoryStatus.loading:
          body = const HalaqatyLoading(key: Key('notificationHistoryLoading'));
        case NotificationHistoryStatus.error:
          body = ListView(
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Column(
                  children: [
                    EmptyStateCard(
                      key: const Key('notificationHistoryRetry'),
                      title: isRtl
                          ? 'تعذّر تحميل الإشعارات'
                          : 'Could not load notifications',
                      hint: errorHint,
                    ),
                    TextButton(
                      onPressed: () => ref
                          .read(notificationHistoryControllerProvider.notifier)
                          .load(),
                      child: Text(retryLabel),
                    ),
                  ],
                ),
              ),
            ],
          );
        case NotificationHistoryStatus.ready:
          body = EmptyStateCard(
            key: const Key('notificationHistoryEmpty'),
            title: emptyTitle,
            hint: emptyHint,
          );
        case NotificationHistoryStatus.unavailable:
          body = ListView(
            children: [
              Semantics(
                liveRegion: true,
                child: EmptyStateCard(
                  key: const Key('notificationHistoryUnavailable'),
                  title: isRtl
                      ? 'الإشعارات غير متاحة حالياً'
                      : 'Notifications are unavailable',
                  hint: isRtl
                      ? 'حاول مجدداً بعد استعادة الجلسة.'
                      : 'Try again when your session is available.',
                ),
              ),
              Center(
                child: TextButton(
                  key: const Key('notificationHistoryUnavailableRetry'),
                  onPressed: () => ref
                      .read(notificationHistoryControllerProvider.notifier)
                      .load(),
                  child: Text(retryLabel),
                ),
              ),
            ],
          );
      }
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(isRtl ? 'الإشعارات' : 'Notifications'),
        actions: [
          IconButton(
            key: const Key('notificationSettingsButton'),
            tooltip: isRtl ? 'إعدادات الإشعارات' : 'Notification settings',
            onPressed: () => context.push('/notification-settings'),
            icon: const Icon(Icons.settings_outlined),
          ),
          TextButton(
            key: const Key('notificationMarkAllRead'),
            onPressed: (state.unreadCount ?? 0) > 0
                ? () => ref
                    .read(notificationHistoryControllerProvider.notifier)
                    .markAllRead()
                : null,
            child: Text(isRtl ? 'تحديد الكل كمقروء' : 'Mark all read'),
          ),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () =>
              ref.read(notificationHistoryControllerProvider.notifier).load(),
          child: body,
        ),
      ),
    );
  }

  Widget _historyList(NotificationHistoryState state, bool isRtl) {
    final scheme = Theme.of(context).colorScheme;
    final loadingMore = state.status == NotificationHistoryStatus.loading;
    return ListView.builder(
      itemCount: state.items.length + (state.hasMore ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= state.items.length) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: TextButton(
                key: const Key('notificationHistoryLoadMore'),
                onPressed: loadingMore
                    ? null
                    : () => ref
                        .read(notificationHistoryControllerProvider.notifier)
                        .loadMore(),
                child: Text(
                  loadingMore
                      ? (isRtl ? 'جارٍ التحميل…' : 'Loading…')
                      : (isRtl
                          ? 'تحميل المزيد من الإشعارات'
                          : 'Load more notifications'),
                ),
              ),
            ),
          );
        }
        final item = state.items[index];
        // Karim copy decision: Arabic-first by type (+source_ref.type);
        // the server title/body are the generic fallbacks only.
        final copy = resolveNotificationCopy(
          type: item.type,
          sourceRefType: item.source.type,
          fallbackTitle: item.title,
          fallbackBody: item.body,
          isArabic: isRtl,
        );
        final date = item.createdAt.toLocal();
        final dateLabel = '${date.day}/${date.month}/${date.year}'
            ' · ${localizedTime(date, isRtl)}';
        return ListTile(
          key: ValueKey('notificationItem-${item.id}'),
          onTap: () async {
            final auth = ref.read(authControllerProvider);
            final sessionId = auth.sessionId;
            if (auth.status != AuthStatus.authenticated || sessionId == null) {
              return;
            }
            if (!_pendingReads.add(item.id)) return;
            final bool markedRead;
            try {
              markedRead = await ref
                  .read(notificationHistoryControllerProvider.notifier)
                  .markRead(item.id);
            } finally {
              _pendingReads.remove(item.id);
            }
            if (!context.mounted ||
                ModalRoute.of(context)?.isCurrent != true ||
                ref.read(authControllerProvider).status !=
                    AuthStatus.authenticated ||
                ref.read(authControllerProvider).sessionId != sessionId) {
              return;
            }
            if (!markedRead) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(isRtl
                    ? 'تعذّر فتح الإشعار. حاول مجدداً.'
                    : 'Could not open notification. Try again.'),
              ));
              return;
            }
            final opening = openNotificationDestination(
                GoRouter.of(context), item,
                isInLiveRoom: ref.read(isInLiveRoomProvider)(),
                invalidate: ref.invalidate);
            if (opening == NotificationOpening.heldByLiveRoom) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(isRtl
                    ? 'يمكنك فتحها بعد الخروج من الجلسة'
                    : 'You can open it after leaving the session'),
              ));
            }
          },
          leading: item.isRead
              ? const SizedBox.shrink()
              : Container(
                  width: 14,
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.fiber_manual_record,
                    size: 10,
                    color: scheme.primary,
                    semanticLabel: isRtl ? 'غير مقروء' : 'Unread',
                  ),
                ),
          title: Text(
            copy.title,
            style: Theme.of(context).textTheme.titleSmall,
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(copy.body),
              Text(
                dateLabel,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
              ),
            ],
          ),
        );
      },
    );
  }
}
