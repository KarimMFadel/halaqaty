import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/support_contact.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

/// Shown after a sign-in, restore or registration that app staff closed: why,
/// how to object, and how to have the data deleted. An email remembered from an
/// erased account only learns that it cannot be used.
class StaffClosureScreen extends ConsumerWidget {
  const StaffClosureScreen({super.key, required this.closure});

  final StaffClosure closure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final auth = ref.read(authControllerProvider.notifier);
    final bodyLarge = Theme.of(context).textTheme.bodyLarge;
    return PopScope(
      canPop: false,
      child: Scaffold(
        body: ClosurePage(
          children: [
            const SizedBox(height: 48),
            const Center(child: HalaqatyLogo(size: 96)),
            Semantics(
              header: true,
              liveRegion: true,
              child: Text(
                switch ((closure.isEmailOnly, isRtl)) {
                  (true, true) => 'هذا البريد الإلكتروني غير متاح',
                  (true, false) => 'This email is not available',
                  (false, true) => 'أغلق مسؤولو التطبيق هذا الحساب',
                  (false, false) => 'App staff closed this account',
                },
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
            ),
            if (closure.isEmailOnly)
              Text(
                isRtl
                    ? 'لا يمكن استخدام هذا البريد الإلكتروني لإنشاء حساب جديد.'
                    : 'This email cannot be used for a new account.',
                style: bodyLarge,
              )
            else ...[
              if (closure.reason case final reason?)
                _ClosureReason(closure: closure, reason: reason)
              else
                _ClosureDate(closure: closure),
              SelectableText(objectionText(rtl: isRtl), style: bodyLarge),
              _DataDeletion(closure: closure),
            ],
            OutlinedButton(
              key: const Key('staffClosureSignOut'),
              onPressed: closure.isRequesting ? null : auth.leaveAccountReturn,
              child: Text(isRtl ? 'تسجيل الخروج' : 'Sign out'),
            ),
          ],
        ),
      ),
    );
  }
}

class _ClosureReason extends StatelessWidget {
  const _ClosureReason({required this.closure, required this.reason});

  final StaffClosure closure;
  final String reason;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return ModerationCard(
      title: ModerationLabels(isRtl).reason(ModerationReason.fromWire(reason)),
      children: [
        if (closure.explanation case final explanation?)
          WrittenText(explanation),
        _ClosureDate(closure: closure),
      ],
    );
  }
}

class _ClosureDate extends StatelessWidget {
  const _ClosureDate({required this.closure});

  final StaffClosure closure;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Text('${isRtl ? 'تاريخ الإغلاق' : 'Closed on'}: '
        '${localizedFullDate(closure.closedAt!.toLocal(), isRtl)}');
  }
}

/// Asks for the deletion, or shows the date once it was asked for.
class _DataDeletion extends ConsumerWidget {
  const _DataDeletion({required this.closure});

  final StaffClosure closure;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    if (closure.eraseAfter case final eraseAfter?) {
      final local = eraseAfter.toLocal();
      final date = isolatedName(localizedFullDate(local, isRtl));
      final time = isolatedName(localizedTime(local, isRtl));
      return Semantics(
        liveRegion: true,
        child: ClosureDateBlock(
          key: const Key('staffClosureEraseDate'),
          text: isRtl
              ? 'ستُمحى بياناتك الشخصية بعد $date، الساعة $time. يبقى الحساب مغلقًا.'
              : 'Your personal data will be erased after $date at $time. The account stays closed.',
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        if (closure.problem case final problem?)
          ClosureMessage(text: _problemText(problem, isRtl)),
        // Deletion needs a sign-in from the last few minutes.
        if (closure.problem == AccountReturnProblem.refused)
          FilledButton(
            key: const Key('staffClosureSignInAgain'),
            onPressed:
                ref.read(authControllerProvider.notifier).leaveAccountReturn,
            child: Text(isRtl ? 'تسجيل الدخول مرة أخرى' : 'Sign in again'),
          )
        else
          OutlinedButton(
            key: const Key('staffClosureDelete'),
            style: OutlinedButton.styleFrom(
                foregroundColor: Theme.of(context).colorScheme.error),
            onPressed: closure.isRequesting ? null : () => _ask(context, ref),
            child: closure.isRequesting
                ? const ClosureProgress()
                : Text(isRtl ? 'حذف بياناتي' : 'Delete my data'),
          ),
      ],
    );
  }

  Future<void> _ask(BuildContext context, WidgetRef ref) async {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final auth = ref.read(authControllerProvider.notifier);
    final isConfirmed = await confirmModeration(
      context,
      title: isRtl ? 'حذف بياناتك؟' : 'Delete your data?',
      isDestructive: true,
      facts: [
        isRtl
            ? 'تُمحى بياناتك الشخصية بعد 30 يومًا، ولا يمكن استرجاعها بعد ذلك.'
            : 'Your personal data is erased after 30 days and cannot be restored after that.',
        isRtl
            ? 'يبقى الحساب مغلقًا، وما زال بإمكانك الاعتراض قبل المحو.'
            : 'The account stays closed. You can still object before the data is erased.',
        isRtl
            ? 'لا يمكنك إلغاء هذا الطلب ما دام الحساب مغلقًا.'
            : 'You cannot cancel this request while the account is closed.',
        isRtl
            ? 'نحتفظ ببصمة مشفرة من بريدك الإلكتروني لمدة سنة بعد المحو، حتى لا يُستخدم في حساب جديد.'
            : 'We keep an encoded fingerprint of your email for one year after the erasure, so that it cannot be used for a new account.',
      ],
      confirmLabel: isRtl ? 'حذف بياناتي' : 'Delete my data',
      cancelLabel: ModerationLabels(isRtl).cancel,
    );
    if (isConfirmed) await auth.requestClosedAccountDeletion();
  }

  String _problemText(AccountReturnProblem problem, bool isRtl) =>
      switch (problem) {
        AccountReturnProblem.refused => isRtl
            ? 'لحماية بياناتك، سجّل الدخول مرة أخرى، ثم اطلب حذفها.'
            : 'To protect your data, sign in again, then ask for its deletion.',
        AccountReturnProblem.tryAgain => isRtl
            ? 'تعذر إكمال الطلب. حاول مرة أخرى.'
            : 'We could not complete this. Try again.',
        AccountReturnProblem.offline => isRtl
            ? 'لا يوجد اتصال بالإنترنت.'
            : 'There is no internet connection.',
      };
}
