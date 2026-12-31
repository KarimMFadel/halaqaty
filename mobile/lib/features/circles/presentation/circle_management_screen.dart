import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_management_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/circles/presentation/reload_circle_on_open.dart';

class CircleManagementScreen extends ConsumerWidget {
  const CircleManagementScreen({
    super.key,
    required this.circleId,
    required this.currentUserId,
  });

  final String circleId;
  final String currentUserId;

  bool _canManage(CircleRole role) =>
      role == CircleRole.teacher || role == CircleRole.supervisor;

  String _roleLabel(CircleRole role, bool rtl) => switch (role) {
        CircleRole.teacher => rtl ? 'معلم' : 'Teacher',
        CircleRole.supervisor => rtl ? 'مشرف' : 'Supervisor',
        CircleRole.student => rtl ? 'طالب' : 'Student',
        CircleRole.unknown => unknownValueLabel(rtl),
      };

  Future<void> _confirmRole(
    BuildContext context,
    WidgetRef ref,
    CircleMember member,
  ) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final role = await showModalBottomSheet<CircleRole>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: CircleRole.values
              .where((role) => role != CircleRole.unknown)
              .map((role) => ListTile(
                    key: Key('circleRole-${role.name}'),
                    title: Text(_roleLabel(role, rtl)),
                    onTap: () => Navigator.pop(context, role),
                  ))
              .toList(growable: false),
        ),
      ),
    );
    if (role == null || !context.mounted) return;
    final name = localizedPersonName(member.displayName, rtl: rtl);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rtl ? 'تأكيد تغيير الدور' : 'Change role'),
        content: Text(switch ((role == CircleRole.teacher, rtl)) {
          (true, true) =>
            'سيتم إرسال دعوة إلى $name. لن يصبح معلماً حتى يقبلها.',
          (true, false) => '$name will get an invitation and '
              'becomes a teacher only after accepting it.',
          (false, true) => 'تغيير دور $name إلى ${_roleLabel(role, rtl)}؟',
          (false, false) => 'Change $name to ${_roleLabel(role, rtl)}?',
        }),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(circleCancelLabel(rtl))),
          FilledButton(
            key: const Key('confirmCircleRoleChange'),
            onPressed: () async {
              final controller = ref.read(circleManagementControllerProvider);
              final succeeded = role == CircleRole.teacher
                  ? await controller.inviteMember(
                      circleId, member.userId, CircleRole.teacher)
                  : await controller.assignRole(circleId, member.userId, role);
              if (!context.mounted) return;
              if (succeeded) {
                Navigator.pop(context);
              } else {
                _showMutationError(context, rtl);
              }
            },
            child: Text(rtl ? 'تأكيد' : 'Confirm'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRefresh(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rtl ? 'تحديث رابط الدعوة' : 'Refresh invite link'),
        content: Text(rtl
            ? 'سيتوقف الرابط السابق عن العمل.'
            : 'The current link will stop working.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context),
              child: Text(circleCancelLabel(rtl))),
          FilledButton(
            key: const Key('confirmCircleInviteRefresh'),
            onPressed: () async {
              final succeeded = await ref
                  .read(circleManagementControllerProvider)
                  .refreshInvite(circleId);
              if (!context.mounted) return;
              if (succeeded) {
                Navigator.pop(context);
              } else {
                _showMutationError(context, rtl);
              }
            },
            child: Text(rtl ? 'تحديث' : 'Refresh'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmRemoval(
    BuildContext context,
    WidgetRef ref,
    CircleMember member,
  ) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final name = localizedPersonName(member.displayName, rtl: rtl);
    return showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rtl ? 'إزالة عضو' : 'Remove member'),
        content: Text(
            rtl ? 'إزالة $name من الحلقة؟' : 'Remove $name from the circle?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(circleCancelLabel(rtl)),
          ),
          FilledButton(
            key: const Key('confirmCircleMemberRemoval'),
            onPressed: () async {
              final succeeded = await ref
                  .read(circleManagementControllerProvider)
                  .removeMember(circleId, member.userId);
              if (!context.mounted) return;
              if (succeeded) {
                Navigator.pop(context);
              } else {
                _showMutationError(context, rtl);
              }
            },
            child: Text(rtl ? 'إزالة' : 'Remove'),
          ),
        ],
      ),
    );
  }

  void _showMutationError(BuildContext context, bool rtl) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        key: const Key('circleMutationError'),
        content: Text(circleMutationErrorLabel(rtl)),
      ),
    );
  }

  void _shareInvite(BuildContext context, String inviteLink) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    Clipboard.setData(ClipboardData(text: inviteLink));
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
          content: Text(rtl ? 'تم نسخ رابط الدعوة' : 'Invite link copied')),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final circle = ref.watch(circleDetailProvider(circleId));
    final members = ref.watch(circleMembersProvider(circleId));
    return ReloadCircleOnOpen(
      circleId: circleId,
      child: Scaffold(
        appBar: AppBar(
            title: Text(rtl
                ? CircleDetailLabels.manageAr
                : CircleDetailLabels.manageEn)),
        body: circle.when(
          skipError: !isCircleAccessLost(circle.error),
          loading: () => const HalaqatyLoading(
              words: (ar: 'جارٍ تحميل الحلقة...', en: 'Loading the circle...')),
          error: (_, __) => Center(child: Text(circleLoadErrorLabel(rtl))),
          data: (circle) => members.when(
            skipError: !isCircleAccessLost(members.error),
            loading: () => const HalaqatyLoading(words: (
              ar: 'جارٍ تحميل الحلقة...',
              en: 'Loading the circle...'
            )),
            error: (_, __) =>
                Center(child: Text(circleMembersLoadErrorLabel(rtl))),
            data: (members) {
              final current = members
                  .where((member) => member.userId == currentUserId)
                  .firstOrNull;
              final canManage = !circle.isArchived &&
                  current != null &&
                  _canManage(current.role);
              if (!canManage) {
                return Center(
                    key: const Key('circleManagementDenied'),
                    child: Text(rtl
                        ? 'لا تملك صلاحية إدارة الحلقة'
                        : 'You are not allowed to manage this circle'));
              }
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  if (current.role == CircleRole.teacher) ...[
                    SelectableText(circle.inviteLink,
                        key: const Key('circleInviteLink')),
                    Row(children: [
                      IconButton(
                          key: const Key('shareCircleInvite'),
                          tooltip:
                              rtl ? 'مشاركة رابط الدعوة' : 'Share invite link',
                          onPressed: () =>
                              _shareInvite(context, circle.inviteLink),
                          icon: const Icon(Icons.share)),
                      IconButton(
                          key: const Key('refreshCircleInvite'),
                          tooltip:
                              rtl ? 'تحديث رابط الدعوة' : 'Refresh invite link',
                          onPressed: () => _confirmRefresh(context, ref),
                          icon: const Icon(Icons.refresh)),
                    ]),
                  ],
                  for (final member in members)
                    ListTile(
                      title: Text(
                          localizedPersonName(member.displayName, rtl: rtl)),
                      subtitle: Text(_roleLabel(member.role, rtl)),
                      trailing: member.userId == currentUserId
                          ? null
                          : Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  key: Key('manageRole-${member.userId}'),
                                  tooltip: rtl ? 'إدارة الدور' : 'Change role',
                                  onPressed: () =>
                                      _confirmRole(context, ref, member),
                                  icon: const Icon(Icons.manage_accounts),
                                ),
                                if (current.role == CircleRole.teacher)
                                  IconButton(
                                    key: Key('removeMember-${member.userId}'),
                                    tooltip:
                                        rtl ? 'إزالة العضو' : 'Remove member',
                                    onPressed: () =>
                                        _confirmRemoval(context, ref, member),
                                    icon: const Icon(Icons.person_remove),
                                  ),
                              ],
                            ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
