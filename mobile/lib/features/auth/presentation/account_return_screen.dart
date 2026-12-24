import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/staff_closure_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

const accountReturnPath = '/account-return';

/// Shown after signing in to an account waiting for erasure. The person
/// restores it or signs out; the sign-in is kept until they choose. An account
/// closed by app staff cannot be restored and shows [StaffClosureScreen].
class AccountReturnScreen extends ConsumerWidget {
  const AccountReturnScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final closure =
        ref.watch(authControllerProvider.select((s) => s.staffClosure));
    if (closure != null) return StaffClosureScreen(closure: closure);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final back =
        ref.watch(authControllerProvider.select((s) => s.accountReturn));
    // Leaving clears the state just before the next screen replaces this one.
    if (back == null) return const Scaffold();
    final auth = ref.read(authControllerProvider.notifier);
    final textTheme = Theme.of(context).textTheme;
    final eraseAfter = back.eraseAfter.toLocal();
    final date = isolatedName(localizedFullDate(eraseAfter, isRtl));
    final time = isolatedName(localizedTime(eraseAfter, isRtl));
    final problem = back.problem;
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
                back.restored
                    ? (isRtl
                        ? 'عاد حسابك، وأُلغي موعد المحو.'
                        : 'Your account is back, and the erasure date is cancelled.')
                    : (isRtl ? 'حسابك مغلق' : 'Your account is closed'),
                textAlign: TextAlign.center,
                style: textTheme.headlineSmall,
              ),
            ),
            if (back.restored)
              FilledButton(
                key: const Key('accountReturnContinue'),
                onPressed: auth.finishAccountReturn,
                child: Text(isRtl ? 'متابعة' : 'Continue'),
              )
            else ...[
              Text(
                isRtl
                    ? 'طلبت حذف حسابك. ستُمحى بياناتك الشخصية بعد $date، الساعة $time. يمكنك استرجاع حسابك قبل هذا الموعد.'
                    : 'You asked to delete your account. Your personal data will be erased after $date at $time. You can restore your account before then.',
                style: textTheme.bodyLarge,
              ),
              Text(
                isRtl
                    ? 'يعود إليك ملفك ورسائلك وإعداداتك وعضوياتك الباقية.'
                    : 'Your profile, messages, settings, and remaining memberships come back.',
                style: textTheme.bodyLarge,
              ),
              Text(
                isRtl
                    ? 'لا تعود ملكية الحلقات التي نقلتها، ولا تنشط الحلقات التي أُرشفت.'
                    : 'Circles you handed over stay with their new owner, and archived circles stay archived.',
                style: textTheme.bodyLarge,
              ),
              if (problem != null)
                ClosureMessage(text: _problemText(problem, isRtl)),
              FilledButton(
                key: const Key('accountReturnRestore'),
                onPressed: back.isRestoring ? null : auth.restoreAccount,
                child: back.isRestoring
                    ? SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          semanticsLabel: isRtl ? 'جارٍ التنفيذ' : 'Working',
                        ),
                      )
                    : Text(isRtl ? 'استرجاع الحساب' : 'Restore account'),
              ),
              OutlinedButton(
                key: const Key('accountReturnSignOut'),
                onPressed: back.isRestoring ? null : auth.leaveAccountReturn,
                child: Text(isRtl ? 'تسجيل الخروج' : 'Sign out'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  String _problemText(AccountReturnProblem problem, bool isRtl) =>
      switch (problem) {
        AccountReturnProblem.refused => isRtl
            ? 'تعذر استرجاع الحساب. إذا مر الموعد فلا يمكن استرجاعه. وإلا فسجّل الدخول مرة أخرى.'
            : 'We could not restore your account. If the date has passed, it cannot be restored. Otherwise, sign in again.',
        AccountReturnProblem.tryAgain => isRtl
            ? 'تعذر إكمال الطلب. لم يتغير شيء. حاول مرة أخرى.'
            : 'We could not complete this. Nothing changed. Try again.',
        AccountReturnProblem.offline => isRtl
            ? 'لا يوجد اتصال بالإنترنت.'
            : 'There is no internet connection.',
      };
}
