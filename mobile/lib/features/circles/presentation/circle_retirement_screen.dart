import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_retirement_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/circles/presentation/reload_circle_on_open.dart';
import 'package:halaqaty_mobile/features/sessions/application/circle_sessions_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/circle_session_ui_labels.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

String _archiveDetail(bool rtl) => rtl
    ? 'ستبقى السجلات والتقارير محفوظة، لكن لن تقبل الحلقة نشاطاً جديداً.'
    : 'Records and reports are kept, but the circle accepts no new activity.';
String _archiveLabel(bool rtl) => rtl ? 'أرشفة' : 'Archive';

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
  await openSessionRoom(
    context,
    SessionRoomScreen(
      sessionId: active.first.id,
      circleId: circleId,
      circleName: ref.read(circleDetailProvider(circleId)).valueOrNull?.name,
      canCorrectAttendance: true,
    ),
  );
  // The circle page underneath shows the same list.
  if (context.mounted) await ref.read(provider.notifier).load();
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
            child: Text(circleCancelLabel(rtl)),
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

  Future<void> _confirmArchive(BuildContext screenContext, WidgetRef ref) {
    final rtl = Directionality.of(screenContext) == TextDirection.rtl;
    return showDialog<void>(
      context: screenContext,
      builder: (context) => AlertDialog(
        title: Text(
            rtl ? CircleDetailLabels.archiveAr : CircleDetailLabels.archiveEn),
        content: Text(_archiveDetail(rtl)),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(circleCancelLabel(rtl)),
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
                    SnackBar(
                      key: const Key('circleMutationError'),
                      content: Text(circleMutationErrorLabel(rtl)),
                    ),
                  );
              }
            },
            child: Text(_archiveLabel(rtl)),
          ),
        ],
      ),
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
                ? CircleDetailLabels.archiveAr
                : CircleDetailLabels.archiveEn)),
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
              if (circle.isArchived) {
                return Center(
                    child: Text(rtl
                        ? CircleDetailLabels.archivedAr
                        : CircleDetailLabels.archivedEn));
              }
              if (current?.role != CircleRole.teacher) {
                return Center(
                    child: Text(rtl
                        ? 'لا تملك صلاحية أرشفة الحلقة'
                        : 'You are not allowed to archive this circle'));
              }
              return Center(
                child: FilledButton.tonalIcon(
                  style: ButtonStyle(side: tonalButtonFocusSide(context)),
                  key: const Key('archiveCircleButton'),
                  onPressed: () => _confirmArchive(context, ref),
                  icon: const Icon(Icons.archive),
                  label: Text(_archiveLabel(rtl)),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
