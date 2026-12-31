import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/reload_circle_on_open.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/direct_chat_screen.dart';

bool canOpenDirectChat({
  required String? currentUserId,
  required CircleRole? currentRole,
  required String peerUserId,
  required CircleRole peerRole,
  required bool isArchived,
}) {
  if (isArchived ||
      currentUserId == null ||
      currentRole == null ||
      currentUserId == peerUserId) {
    return false;
  }
  return (currentRole == CircleRole.teacher &&
          peerRole == CircleRole.student) ||
      (currentRole == CircleRole.student && peerRole == CircleRole.teacher) ||
      (currentRole == CircleRole.supervisor &&
          peerRole == CircleRole.student) ||
      (currentRole == CircleRole.student && peerRole == CircleRole.supervisor);
}

class CircleMembersScreen extends ConsumerWidget {
  const CircleMembersScreen(
      {super.key, required this.circleId, this.currentUserId});

  final String circleId;
  final String? currentUserId;

  String _getRoleLabel(CircleRole role, bool rtl) {
    if (!rtl) {
      return switch (role) {
        CircleRole.student => 'Student',
        CircleRole.supervisor => 'Supervisor',
        CircleRole.teacher => 'Teacher',
        CircleRole.unknown => unknownValueLabel(rtl),
      };
    }
    switch (role) {
      case CircleRole.student:
        return 'طالب';
      case CircleRole.supervisor:
        return 'مشرف';
      case CircleRole.teacher:
        return 'معلم';
      case CircleRole.unknown:
        return unknownValueLabel(rtl);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Unknown when the page opened after an offline start, and known later.
    final currentUserId = this.currentUserId ??
        ref.watch(authControllerProvider.select((auth) => auth.user?.id));
    final membersAsync = ref.watch(circleMembersProvider(circleId));
    final circleAsync = ref.watch(circleDetailProvider(circleId));
    final isArchived = circleAsync.valueOrNull?.isArchived ?? false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final scheme = Theme.of(context).colorScheme;

    return ReloadCircleOnOpen(
      circleId: circleId,
      child: Scaffold(
        appBar: AppBar(
          title: Text(rtl ? 'أعضاء الحلقة' : 'Circle members'),
        ),
        body: Column(
          children: [
            if (isArchived)
              Container(
                key: const Key('circleArchivedReadOnlyBanner'),
                padding: const EdgeInsets.all(12),
                width: double.infinity,
                color: scheme.secondaryContainer,
                child: Row(
                  children: [
                    Icon(Icons.archive, color: scheme.onSecondaryContainer),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        rtl
                            ? 'الحلقة مؤرشفة. لا يمكن تعديل الأعضاء.'
                            : 'This circle is archived. Members cannot be changed.',
                        style: TextStyle(color: scheme.onSecondaryContainer),
                      ),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: membersAsync.when(
                skipError: !isCircleAccessLost(membersAsync.error),
                data: (members) {
                  if (members.isEmpty) {
                    return Center(
                      child: Text(
                        rtl ? 'لا يوجد أعضاء بعد.' : 'No members yet.',
                      ),
                    );
                  }
                  return ListView.builder(
                    key: const Key('circleMembersList'),
                    itemCount: members.length,
                    itemBuilder: (context, index) {
                      final member = members[index];
                      CircleRole? currentRole;
                      for (final candidate in members) {
                        if (candidate.userId == currentUserId) {
                          currentRole = candidate.role;
                          break;
                        }
                      }
                      final roleLabel = _getRoleLabel(member.role, rtl);
                      final name =
                          localizedPersonName(member.displayName, rtl: rtl);
                      return ListTile(
                        leading: HalaqatyBadge.initial(name),
                        title: Text(name),
                        subtitle: Text(
                          '${rtl ? 'انضم في' : 'Joined'}: ${member.joinedAt.year}/${member.joinedAt.month}/${member.joinedAt.day}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Semantics(
                              label: rtl
                                  ? 'دور العضو $name: $roleLabel'
                                  : '$name role: $roleLabel',
                              excludeSemantics: true,
                              child: Chip(
                                label: Text(
                                  roleLabel,
                                  style: TextStyle(
                                    color: scheme.onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                                backgroundColor: scheme.surfaceContainerHighest,
                              ),
                            ),
                            if (canOpenDirectChat(
                              currentUserId: currentUserId,
                              currentRole: currentRole,
                              peerUserId: member.userId,
                              peerRole: member.role,
                              isArchived: isArchived,
                            ))
                              IconButton(
                                key: Key('directChat-${member.userId}'),
                                tooltip: rtl ? 'محادثة مباشرة' : 'Direct chat',
                                icon: const Icon(Icons.chat_outlined),
                                onPressed: () => Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) =>
                                        DirectChatScreen(peerId: member.userId),
                                  ),
                                ),
                              ),
                            // Report or block from the list (T104, OQ-075).
                            if (currentUserId != null &&
                                member.userId != currentUserId)
                              ChatPersonSafetyMenu(
                                personId: member.userId,
                                personName: name,
                              ),
                          ],
                        ),
                      );
                    },
                  );
                },
                loading: () => const HalaqatyLoading(
                    key: Key('circleMembersLoading'),
                    words: (
                      ar: 'جارٍ تحميل الأعضاء...',
                      en: 'Loading members...'
                    )),
                error: (error, stack) => Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(rtl
                          ? 'حدث خطأ أثناء تحميل الأعضاء'
                          : 'Could not load circle members'),
                      const SizedBox(height: 12),
                      FilledButton.tonal(
                        style: ButtonStyle(side: tonalButtonFocusSide(context)),
                        key: const Key('circleMembersRetry'),
                        onPressed: () =>
                            ref.invalidate(circleMembersProvider(circleId)),
                        child: Text(rtl ? 'إعادة المحاولة' : 'Retry'),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
