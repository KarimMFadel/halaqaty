import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_management_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

final _acceptingInvitationsProvider = StateProvider.autoDispose<Set<String>>(
  (ref) => {},
);

class CircleInvitationInboxScreen extends ConsumerWidget {
  const CircleInvitationInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final invitations = ref.watch(myCircleInvitationsProvider);
    final requests = ref.watch(myOwnershipTransfersProvider);
    final transfers = requests.valueOrNull ?? const <OwnershipTransfer>[];
    final accepting = ref.watch(_acceptingInvitationsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(rtl ? 'دعوات الحلقات' : 'Circle invitations'),
      ),
      body: invitations.when(
        loading: () => const HalaqatyLoading(
            words: (ar: 'جارٍ تحميل الدعوات...', en: 'Loading invitations...')),
        error: (_, __) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Semantics(
                liveRegion: true,
                child: Text(
                    rtl ? 'تعذر تحميل الدعوات' : 'Could not load invitations'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => ref.invalidate(myCircleInvitationsProvider),
                child: Text(rtl ? 'إعادة المحاولة' : 'Retry'),
              ),
            ],
          ),
        ),
        data: (pending) =>
            pending.isEmpty && transfers.isEmpty && requests.hasValue
                ? Center(
                    child: Text(
                        rtl ? 'لا توجد دعوات معلقة' : 'No pending invitations'),
                  )
                : ListView(
                    children: [
                      if (requests.isLoading && !requests.hasValue)
                        const Center(child: ClosureProgress())
                      else if (requests.hasError)
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: ClosureMessage(
                            text: rtl
                                ? 'تعذر تحميل طلبات الملكية'
                                : 'Could not load ownership requests',
                            onAction: () =>
                                ref.invalidate(myOwnershipTransfersProvider),
                          ),
                        ),
                      for (final transfer in transfers)
                        OwnershipRequestCard(transfer: transfer),
                      for (final invitation in pending)
                        Card(
                          margin: const EdgeInsets.symmetric(
                              horizontal: 16, vertical: 8),
                          child: ListTile(
                            key: Key('inboxInvitation-${invitation.id}'),
                            title: Text(_roleLabel(invitation.role, rtl)),
                            subtitle: Text(
                              rtl
                                  ? 'معرّف الحلقة: ${invitation.circleId}'
                                  : 'Circle ID: ${invitation.circleId}',
                            ),
                            trailing: FilledButton(
                              key: Key('acceptInvitation-${invitation.id}'),
                              // Nobody accepts a role they cannot read.
                              onPressed: accepting.contains(invitation.id) ||
                                      invitation.role == CircleRole.unknown
                                  ? null
                                  : () =>
                                      _accept(context, ref, invitation, rtl),
                              child: accepting.contains(invitation.id)
                                  ? Semantics(
                                      liveRegion: true,
                                      label: rtl
                                          ? 'جارٍ قبول الدعوة'
                                          : 'Accepting invitation',
                                      child: const SizedBox.square(
                                        dimension: 20,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2),
                                      ),
                                    )
                                  : Text(rtl ? 'قبول' : 'Accept'),
                            ),
                          ),
                        ),
                    ],
                  ),
      ),
    );
  }

  Future<void> _accept(BuildContext context, WidgetRef ref,
      CircleInvitation invitation, bool rtl) async {
    final pending = ref.read(_acceptingInvitationsProvider.notifier);
    if (pending.state.contains(invitation.id)) return;
    pending.state = {...pending.state, invitation.id};
    try {
      final accepted = await ref
          .read(circleManagementControllerProvider)
          .acceptInvitation(invitation.circleId, invitation.id);
      if (!context.mounted) return;
      if (!accepted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const Key('circleInvitationAcceptError'),
            content:
                Text(rtl ? 'تعذر قبول الدعوة' : 'Could not accept invitation'),
          ),
        );
        return;
      }
      await ref
          .read(circleDiscoveryControllerProvider.notifier)
          .loadMyCircles();
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(rtl ? 'تم قبول الدعوة' : 'Invitation accepted')),
      );
    } finally {
      if (pending.mounted) {
        pending.state = {...pending.state}..remove(invitation.id);
      }
    }
  }

  String _roleLabel(CircleRole role, bool rtl) => switch (role) {
        CircleRole.teacher =>
          rtl ? 'دعوة لتولي دور المعلم' : 'Teacher invitation',
        CircleRole.student =>
          rtl ? 'دعوة للانضمام كطالب' : 'Student invitation',
        CircleRole.supervisor => rtl ? 'مشرف' : 'Supervisor',
        CircleRole.unknown => rtl
            ? 'دعوة إلى دور لا تعرفه هذه النسخة. حدّث التطبيق.'
            : 'Invitation to a role this version does not know. Update the app.',
      };
}
