import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/ownership_request_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

String ownershipRequestPath(String transferId) =>
    '/ownership-requests/$transferId';

GoRoute ownershipRequestRoute() => GoRoute(
      path: ownershipRequestPath(':id'),
      builder: (_, state) =>
          OwnershipRequestScreen(transferId: state.pathParameters['id']!),
    );

String _title(bool isRtl) =>
    isRtl ? 'طلب نقل ملكية حلقة' : 'Circle ownership request';

String _question(OwnershipTransfer transfer, bool isRtl) {
  final sender =
      isolatedName(localizedPersonName(transfer.fromDisplayName, rtl: isRtl));
  final circle = isolatedName(transfer.circleName);
  return isRtl
      ? 'يطلب منك $sender أن تصبح مالك حلقة «$circle».'
      : '$sender is asking you to become the owner of "$circle".';
}

String _lastDay(OwnershipTransfer transfer, bool isRtl) {
  final date =
      isolatedName(localizedFullDate(transfer.expiresAt.toLocal(), isRtl));
  return isRtl ? 'يمكنك الرد حتى $date.' : 'You can answer until $date.';
}

/// Shown above the invitations.
class OwnershipRequestCard extends StatelessWidget {
  const OwnershipRequestCard({super.key, required this.transfer});

  final OwnershipTransfer transfer;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: Key('ownershipRequest-${transfer.id}'),
        title: Text(_title(isRtl)),
        subtitle:
            Text('${_question(transfer, isRtl)}\n${_lastDay(transfer, isRtl)}'),
        // Material mirrors this icon once for RTL.
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.push(ownershipRequestPath(transfer.id)),
      ),
    );
  }
}

/// States both effects of accepting, then takes one tap for either answer
/// (FR-037).
class OwnershipRequestScreen extends ConsumerWidget {
  const OwnershipRequestScreen({super.key, required this.transferId});

  final String transferId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final request = ref.watch(ownershipRequestProvider(transferId));
    final form = ref.watch(ownershipAnswerProvider(transferId));
    final loaded = request.valueOrNull;
    final answer = form.answer ??
        (!request.isLoading && request.hasValue && loaded == null
            ? OwnershipAnswer.gone
            : null);
    return PopScope(
      canPop: form.submitting == null,
      child: Scaffold(
        appBar: AppBar(title: Text(_title(isRtl))),
        body: ClosurePage(
          children: [
            if (answer != null)
              ..._result(context, answer, form.transfer, isRtl)
            else if (request.isLoading)
              LinearProgressIndicator(
                semanticsLabel: isRtl ? 'جارٍ التحميل' : 'Loading',
              )
            else if (request.hasError)
              ClosureMessage(
                text: isRtl
                    ? 'تعذر تحميل الطلب. تحقق من الاتصال ثم أعد المحاولة.'
                    : 'We could not load the request. Check your connection, then retry.',
                onAction: () => ref.invalidate(myOwnershipTransfersProvider),
              )
            else if (loaded != null) ...[
              ..._facts(context, loaded.transfer, loaded.isTeacher, isRtl),
              if (form.problem case final problem?)
                ClosureMessage(text: closureProblemText(problem, isRtl)),
              ..._answers(ref, loaded.transfer, form.submitting, isRtl),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _facts(BuildContext context, OwnershipTransfer transfer,
      bool isTeacher, bool isRtl) {
    final sender =
        isolatedName(localizedPersonName(transfer.fromDisplayName, rtl: isRtl));
    return [
      Text(_question(transfer, isRtl)),
      ClosureDateBlock(text: _lastDay(transfer, isRtl)),
      ClosureFactList(
        title: isRtl ? 'إذا وافقت' : 'If you accept',
        icon: Icons.info_outline,
        facts: [
          isRtl
              ? 'تصبح مالك الحلقة ومسؤولًا عنها فورًا.'
              : 'You own the circle and are responsible for it at once.',
          if (isTeacher)
            isRtl ? 'يبقى دورك معلمًا.' : 'You stay a teacher.'
          else
            isRtl
                ? 'يتغير دورك من مشرف إلى معلم.'
                : 'Your role changes from supervisor to teacher.',
          isRtl
              ? 'يبقى $sender معلمًا في الحلقة.'
              : '$sender stays a teacher in the circle.',
        ],
      ),
    ];
  }

  List<Widget> _answers(WidgetRef ref, OwnershipTransfer transfer,
      OwnershipAnswer? submitting, bool isRtl) {
    VoidCallback? send({required bool accepts}) => submitting != null
        ? null
        : () => ref
            .read(ownershipAnswerProvider(transferId).notifier)
            .send(transfer, accepts: accepts);
    Widget label(OwnershipAnswer answer, String text) => submitting == answer
        ? const ClosureProgress()
        : Text(text, textAlign: TextAlign.center);
    return [
      FilledButton(
        key: const Key('ownershipAccept'),
        onPressed: send(accepts: true),
        child: label(OwnershipAnswer.accepted,
            isRtl ? 'قبول الملكية' : 'Accept ownership'),
      ),
      OutlinedButton(
        key: const Key('ownershipDecline'),
        onPressed: send(accepts: false),
        child: label(OwnershipAnswer.declined, isRtl ? 'رفض' : 'Decline'),
      ),
    ];
  }

  List<Widget> _result(BuildContext context, OwnershipAnswer answer,
      OwnershipTransfer? transfer, bool isRtl) {
    final circle = isolatedName(transfer?.circleName ?? '');
    final text = switch (answer) {
      OwnershipAnswer.accepted =>
        isRtl ? 'أصبحت مالك حلقة «$circle».' : 'You now own "$circle".',
      OwnershipAnswer.declined => isRtl
          ? 'رفضت الطلب. لم يتغير شيء في الحلقة.'
          : 'You declined. Nothing changed in the circle.',
      OwnershipAnswer.gone => isRtl
          ? 'لم يعد هذا الطلب متاحًا.'
          : 'This request is no longer available.',
    };
    return [
      const SizedBox(height: 48),
      const Center(child: HalaqatyLogo(size: 96)),
      Semantics(
        header: true,
        liveRegion: true,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall,
        ),
      ),
      if (answer == OwnershipAnswer.accepted && transfer != null)
        FilledButton(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => CircleDetailScreen(circleId: transfer.circleId),
            ),
          ),
          child: Text(isRtl ? 'فتح الحلقة' : 'Open circle'),
        )
      else
        FilledButton(
          onPressed: () =>
              context.canPop() ? context.pop() : context.go('/home'),
          child: Text(isRtl ? 'رجوع' : 'Back'),
        ),
    ];
  }
}
