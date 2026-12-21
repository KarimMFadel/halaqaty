import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_retirement_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/sessions/application/circle_sessions_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/circle_session_ui_labels.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

const _archiveTitle = 'أرشفة الحلقة';
const _archiveDetail =
    'ستبقى السجلات والتقارير محفوظة، لكن لن تقبل الحلقة نشاطاً جديداً.';
const _archiveLabel = 'أرشفة';

/// Opens the active session of a circle, or says why it cannot.
Future<void> openActiveCircleSession(
    BuildContext context, WidgetRef ref, String circleId) async {
  final provider = circleSessionsControllerProvider(circleId);
  await ref.read(provider.notifier).load();
  if (!context.mounted) return;
  final state = ref.read(provider);
  final rtl = Directionality.of(context) == TextDirection.rtl;
  final active = state.sessions.where((session) => session.status == 'active');
  if (state.status == CircleSessionsStatus.error) {
    _showMessage(
      context,
      const Key('activeSessionLoadError'),
      rtl
          ? CircleSessionUiLabels.loadErrorAr
          : CircleSessionUiLabels.loadErrorEn,
    );
    return;
  }
  if (active.isEmpty) {
    _showMessage(
      context,
      const Key('activeSessionEnded'),
      rtl
          ? CircleDetailLabels.sessionEndedArchiveAr
          : CircleDetailLabels.sessionEndedArchiveEn,
    );
    return;
  }
  // Only a teacher reaches this action, so attendance correction is allowed.
  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => SessionRoomScreen(
        sessionId: active.first.id,
        canCorrectAttendance: true,
      ),
    ),
  );
}

void _showMessage(BuildContext context, Key key, String message) =>
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(key: key, content: Text(message)),
    );

class CircleRetirementScreen extends ConsumerWidget {
  const CircleRetirementScreen({
    super.key,
    required this.circleId,
    required this.currentUserId,
  });

  final String circleId;
  final String currentUserId;

  /// Explains why the archive was refused and offers the way to the session.
  Future<void> _showSessionActive(BuildContext context, WidgetRef ref) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final goToSession = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('circleArchiveSessionActive'),
        content: Text(rtl
            ? CircleDetailLabels.archiveSessionActiveAr
            : CircleDetailLabels.archiveSessionActiveEn),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(rtl ? circleCancelLabel : 'Cancel'),
          ),
          FilledButton(
            key: const Key('openActiveSession'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(rtl
                ? CircleDetailLabels.openActiveSessionAr
                : CircleDetailLabels.openActiveSessionEn),
          ),
        ],
      ),
    );
    if (goToSession == true && context.mounted) {
      await openActiveCircleSession(context, ref, circleId);
    }
  }

  Future<void> _confirmArchive(BuildContext screenContext, WidgetRef ref) =>
      showDialog<void>(
        context: screenContext,
        builder: (context) => AlertDialog(
          title: const Text(_archiveTitle),
          content: const Text(_archiveDetail),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text(circleCancelLabel),
            ),
            FilledButton(
              key: const Key('confirmCircleArchive'),
              onPressed: () async {
                final result = await ref
                    .read(circleRetirementControllerProvider)
                    .archive(circleId);
                if (!context.mounted) return;
                switch (result) {
                  case CircleArchiveResult.archived:
                    Navigator.pop(context);
                  case CircleArchiveResult.sessionActive:
                    Navigator.pop(context);
                    if (screenContext.mounted) {
                      await _showSessionActive(screenContext, ref);
                    }
                  case CircleArchiveResult.failed:
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        key: Key('circleMutationError'),
                        content: Text(circleMutationErrorLabel),
                      ),
                    );
                }
              },
              child: const Text(_archiveLabel),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final circle = ref.watch(circleDetailProvider(circleId));
    final members = ref.watch(circleMembersProvider(circleId));
    return Scaffold(
      appBar: AppBar(
          title: Text(Directionality.of(context) == TextDirection.rtl
              ? CircleDetailLabels.archiveAr
              : CircleDetailLabels.archiveEn)),
      body: circle.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('تعذر تحميل الحلقة')),
        data: (circle) => members.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (_, __) => const Center(child: Text('تعذر تحميل الأعضاء')),
          data: (members) {
            final current = members
                .where((member) => member.userId == currentUserId)
                .firstOrNull;
            if (circle.isArchived) {
              return const Center(
                  child: Text('الحلقة مؤرشفة ومتاحة للقراءة فقط'));
            }
            if (current?.role != CircleRole.teacher) {
              return const Center(child: Text('لا تملك صلاحية أرشفة الحلقة'));
            }
            return Center(
              child: FilledButton.tonalIcon(
                style: ButtonStyle(side: tonalButtonFocusSide(context)),
                key: const Key('archiveCircleButton'),
                onPressed: () => _confirmArchive(context, ref),
                icon: const Icon(Icons.archive),
                label: const Text(_archiveLabel),
              ),
            );
          },
        ),
      ),
    );
  }
}
