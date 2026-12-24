import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/settle_circles_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_retirement_screen.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

/// The circles that closing will archive: marked, and not waiting for an
/// answer.
List<OwnedCircle> circlesToArchive(
        List<OwnedCircle> circles, Map<String, CircleChoice> choices) =>
    [
      for (final circle in circles)
        if (!circle.isWaiting &&
            choices[circle.id]?.outcome == CircleOutcome.archive)
          circle,
    ];

/// Where an owner decides what happens to each circle before closing.
class SettleCirclesScreen extends ConsumerWidget {
  const SettleCirclesScreen({super.key, required this.kind});

  final AccountClosureKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void goOn() => context.push(closureConfirmPath(kind));

    // The last circle found a new owner while this screen was open.
    ref.listen(accountClosureStatusProvider, (previous, next) {
      final hadCircles =
          previous?.valueOrNull?.ownedCircles.isNotEmpty ?? false;
      if (hadCircles &&
          next is AsyncData<AccountClosureStatus> &&
          !next.isLoading &&
          next.value.ownedCircles.isEmpty &&
          (ModalRoute.of(context)?.isCurrent ?? false)) {
        goOn();
      }
    });
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final status = ref.watch(accountClosureStatusProvider);
    final choices = ref.watch(settleCirclesProvider);
    final circles = status.valueOrNull?.ownedCircles ?? const <OwnedCircle>[];
    final unsettled =
        circles.length - circlesToArchive(circles, choices).length;
    final isReady = status.hasValue && !status.hasError;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRtl ? 'حلقاتك أولًا' : 'Your circles first'),
      ),
      body: ClosurePage(
        children: [
          if (status.isLoading)
            LinearProgressIndicator(
              semanticsLabel: isRtl ? 'جارٍ التحميل' : 'Loading',
            )
          else if (status.hasError)
            ClosureMessage(
              text: isRtl
                  ? 'تعذر تحميل حلقاتك. تحقق من الاتصال ثم أعد المحاولة.'
                  : 'We could not load your circles. Check your connection, then retry.',
              onAction: () => ref.invalidate(accountClosureStatusProvider),
            ),
          if (circles.isNotEmpty)
            Text(isRtl
                ? 'أنت مالك هذه الحلقات. اختر لكل حلقة ما يحدث لها قبل إغلاق حسابك.'
                : 'You own these circles. Choose what happens to each one before your account closes.'),
          for (final circle in circles)
            _CircleCard(
              key: ValueKey(circle.id),
              circle: circle,
              choice: choices[circle.id] ?? const CircleChoice(),
              isEnabled: isReady,
            ),
          if (circles.any((circle) => circle.isWaiting))
            Text(
              isRtl
                  ? 'يمكنك الخروج والعودة لاحقًا. سيبقى حسابك مفتوحًا، ويصلك إشعار عند الرد.'
                  : 'You can leave and come back later. Your account stays open, and we will notify you of the answer.',
              style: _hintStyle(context),
            ),
          if (unsettled > 0)
            Semantics(
              liveRegion: true,
              child: Text(isRtl
                  ? 'بقيت حلقات لم يُحسم أمرها: $unsettled'
                  : 'Circles still to settle: $unsettled'),
            ),
          FilledButton(
            key: const Key('settleContinue'),
            onPressed: isReady && unsettled == 0 ? goOn : null,
            child: Text(isRtl ? 'متابعة' : 'Continue'),
          ),
        ],
      ),
    );
  }
}

TextStyle? _hintStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        );

/// [text] with its circle, for a screen reader.
String _aboutCircle(String text, OwnedCircle circle, bool isRtl) => isRtl
    ? '$text، حلقة ${isolatedName(circle.name)}'
    : '$text, ${isolatedName(circle.name)} circle';

class _CircleCard extends ConsumerWidget {
  const _CircleCard({
    super.key,
    required this.circle,
    required this.choice,
    required this.isEnabled,
  });

  final OwnedCircle circle;
  final CircleChoice choice;
  final bool isEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final canAct = isEnabled && !choice.isBusy;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 12,
          children: [
            Semantics(header: true, child: SectionHeader(title: circle.name)),
            if (circle.hasActiveSession)
              ClosureMessage(
                text: isRtl
                    ? 'توجد جلسة نشطة في هذه الحلقة. لا يمكن إغلاق حسابك قبل انتهائها.'
                    : 'This circle has a live session. Your account cannot close until it ends.',
                actionLabel: isRtl ? 'الانتقال إلى الجلسة' : 'Go to session',
                onAction: () async {
                  await openActiveCircleSession(context, ref, circle.id);
                  if (context.mounted) {
                    ref.invalidate(accountClosureStatusProvider);
                  }
                },
              ),
            if (circle.isWaiting)
              ..._waiting(ref, circle.transfer!, canAct, isRtl)
            else
              _Choices(circle: circle, choice: choice, canAct: canAct),
            if (choice.problem case final problem?)
              ClosureMessage(text: closureProblemText(problem, isRtl)),
          ],
        ),
      ),
    );
  }

  List<Widget> _waiting(
      WidgetRef ref, OwnershipTransfer transfer, bool canAct, bool isRtl) {
    final person =
        isolatedName(localizedPersonName(transfer.toDisplayName, rtl: isRtl));
    final date =
        isolatedName(localizedFullDate(transfer.expiresAt.toLocal(), isRtl));
    final cancel = isRtl ? 'إلغاء الطلب' : 'Cancel request';
    return [
      Semantics(
        liveRegion: true,
        child: Text(isRtl
            ? 'في انتظار رد $person حتى $date'
            : 'Waiting for $person to answer, until $date'),
      ),
      OutlinedButton(
        key: Key('settleCancel-${circle.id}'),
        onPressed: canAct
            ? () => ref
                .read(settleCirclesProvider.notifier)
                .cancelRequest(circle.id)
            : null,
        child: choice.isBusy
            ? const ClosureProgress()
            : Text(
                cancel,
                semanticsLabel: _aboutCircle(cancel, circle, isRtl),
              ),
      ),
    ];
  }
}

class _Choices extends ConsumerWidget {
  const _Choices({
    required this.circle,
    required this.choice,
    required this.canAct,
  });

  final OwnedCircle circle;
  final CircleChoice choice;
  final bool canAct;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final myId = ref.watch(authControllerProvider.select((a) => a.user?.id));
    final members = ref.watch(circleMembersProvider(circle.id));
    final people = members.valueOrNull
        ?.where((m) => m.userId != myId && m.role != CircleRole.student)
        .toList();
    final hasNobody = people != null && people.isEmpty;
    final pastRequest = _pastRequest(circle.transfer?.state, isRtl);

    Widget option(CircleOutcome outcome, String key, String title) =>
        RadioListTile<CircleOutcome>(
          key: Key('$key-${circle.id}'),
          value: outcome,
          enabled: canAct,
          contentPadding: EdgeInsets.zero,
          title:
              Text(title, semanticsLabel: _aboutCircle(title, circle, isRtl)),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (choice.outcome == null && pastRequest != null)
          Semantics(liveRegion: true, child: Text(pastRequest)),
        Text(
          isRtl ? 'ماذا يحدث للحلقة؟' : 'What happens to this circle?',
          style: _hintStyle(context),
        ),
        if (hasNobody)
          Text(isRtl
              ? 'لا يوجد معلم أو مشرف آخر في هذه الحلقة. يمكنك أرشفتها.'
              : 'There is no other teacher or supervisor in this circle. You can archive it.'),
        RadioGroup<CircleOutcome>(
          groupValue: choice.outcome,
          onChanged: (outcome) {
            if (outcome != null) {
              ref
                  .read(settleCirclesProvider.notifier)
                  .choose(circle.id, outcome);
            }
          },
          child: Column(
            children: [
              if (!hasNobody)
                option(CircleOutcome.handOver, 'settleHandOver',
                    isRtl ? 'نقلها إلى مالك آخر' : 'Hand it over'),
              option(
                  CircleOutcome.archive,
                  'settleArchive',
                  isRtl
                      ? 'أرشفتها عند إغلاق حسابي'
                      : 'Archive it when I close'),
            ],
          ),
        ),
        if (choice.outcome == CircleOutcome.archive)
          Text(
            isRtl
                ? 'تبقى سجلاتها محفوظة، ولا تقبل نشاطًا جديدًا، ويصل إشعار إلى أعضائها. ولن تعود نشطة إذا رجعت.'
                : 'Its records stay, it accepts no new activity, and its members are notified. It does not become active again if you return.',
            style: _hintStyle(context),
          ),
        if (choice.outcome == CircleOutcome.handOver)
          if (members.hasError && !members.isLoading)
            ClosureMessage(
              text: closureProblemText(ClosureProblem.notCompleted, isRtl),
              onAction: () => ref.invalidate(circleMembersProvider(circle.id)),
            )
          else if (people == null)
            const Center(child: ClosureProgress())
          else if (!hasNobody)
            ..._handOver(context, ref, people, isRtl),
      ],
    );
  }

  List<Widget> _handOver(BuildContext context, WidgetRef ref,
      List<CircleMember> people, bool isRtl) {
    final controller = ref.read(settleCirclesProvider.notifier);
    final selected =
        people.indexWhere((person) => person.userId == choice.newOwnerId);
    final hasSelected = selected >= 0;
    final send = isRtl ? 'إرسال الطلب' : 'Send request';
    return [
      IgnorePointer(
        ignoring: !canAct,
        child: FloatingMenuField(
          key: Key('settleNewOwner-${circle.id}'),
          label: isRtl ? 'المالك الجديد' : 'New owner',
          value: hasSelected
              ? localizedPersonName(people[selected].displayName, rtl: isRtl)
              : (isRtl ? 'اختر شخصًا' : 'Choose a person'),
          itemCount: people.length,
          selectedIndex: hasSelected ? selected : null,
          isDetailBelow: true,
          choiceAt: (index) => (
            title: localizedPersonName(people[index].displayName, rtl: isRtl),
            detail: people[index].role == CircleRole.teacher
                ? (isRtl ? 'معلم' : 'Teacher')
                : (isRtl ? 'مشرف' : 'Supervisor'),
          ),
          onSelected: (index) =>
              controller.chooseNewOwner(circle.id, people[index].userId),
        ),
      ),
      Text(
        isRtl
            ? 'أمامه 7 أيام للرد، وتبقى الحلقة لك حتى يوافق.'
            : 'They have 7 days to answer. The circle stays yours until they accept.',
        style: _hintStyle(context),
      ),
      OutlinedButton(
        key: Key('settleSend-${circle.id}'),
        onPressed: canAct && hasSelected
            ? () => controller.sendRequest(circle.id)
            : null,
        child: choice.isBusy
            ? const ClosureProgress()
            : Text(send, semanticsLabel: _aboutCircle(send, circle, isRtl)),
      ),
    ];
  }

  /// What happened to the last request, without a reason or anything about
  /// the other person's account.
  String? _pastRequest(OwnershipTransferState? state, bool isRtl) =>
      switch (state) {
        OwnershipTransferState.refused => isRtl
            ? 'لم يُقبل الطلب. اختر من جديد.'
            : 'The request was declined. Choose again.',
        OwnershipTransferState.expired => isRtl
            ? 'انتهت مهلة الطلب دون رد. اختر من جديد.'
            : 'The request expired without an answer. Choose again.',
        OwnershipTransferState.unavailable => isRtl
            ? 'لم يعد هذا الطلب ممكنًا. اختر من جديد.'
            : 'This request is no longer possible. Choose again.',
        _ => null,
      };
}
