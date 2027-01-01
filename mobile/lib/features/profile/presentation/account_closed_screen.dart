import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

const accountClosedPath = '/account-closed';

/// The result of closing an account. It has no Back, because the account is
/// closed, and it never says that the account was deleted (FR-020).
class AccountClosedScreen extends ConsumerWidget {
  const AccountClosedScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final closed = ref.watch(closedAccountProvider);
    // Leaving clears the result just before the next screen replaces this one.
    if (closed == null) return const Scaffold();
    final (title, text) = _result(closed, isRtl);
    final textTheme = Theme.of(context).textTheme;
    final auth = ref.watch(authControllerProvider);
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
                title,
                textAlign: TextAlign.center,
                style: textTheme.headlineSmall,
              ),
            ),
            Text(text, textAlign: TextAlign.center, style: textTheme.bodyLarge),
            if (auth.errorMessage == authLocalCleanupError)
              ClosureMessage(
                text: isRtl
                    ? 'تعذر تسجيل الخروج من هذا الجهاز. أعد تشغيل التطبيق.'
                    : 'We could not sign you out on this device. Restart the app.',
              ),
            FilledButton(
              key: const Key('accountClosedDone'),
              // The session is still being closed on this device.
              onPressed: auth.sessionId != null
                  ? null
                  : () {
                      ref.read(closedAccountProvider.notifier).state = null;
                      context.go('/welcome');
                    },
              child: Text(isRtl ? 'تم' : 'Done'),
            ),
          ],
        ),
      ),
    );
  }

  (String, String) _result(ClosedAccount closed, bool isRtl) {
    final isDeletion = closed.kind == AccountClosureKind.deletion;
    if (!closed.isCertain) {
      return (
        isRtl ? 'تحقق من حسابك' : 'Check your account',
        isDeletion
            ? (isRtl
                ? 'ربما أُغلق حسابك. سجّل الدخول لمعرفة ذلك.'
                : 'Your account may be closed. Sign in to find out.')
            : (isRtl
                ? 'ربما توقف حسابك بالفعل. إذا سجّلت الدخول فسيعود للعمل.'
                : 'Your account may already be deactivated. Signing in makes it active again.'),
      );
    }
    final eraseAfter = closed.eraseAfter?.toLocal();
    if (eraseAfter == null) {
      return (
        isRtl ? 'حسابك متوقف مؤقتًا' : 'Your account is deactivated',
        isRtl
            ? 'لم يُمحَ شيء. سجّل الدخول متى أردت العودة.'
            : 'Nothing was erased. Sign in whenever you want to come back.',
      );
    }
    final date = isolatedName(localizedFullDate(eraseAfter, isRtl));
    final time = isolatedName(localizedTime(eraseAfter, isRtl));
    return (
      isRtl ? 'أُغلق حسابك' : 'Your account is closed',
      isRtl
          ? 'ستُمحى بياناتك الشخصية بعد $date، الساعة $time. للتراجع، سجّل الدخول قبل هذا الموعد.'
          : 'Your personal data will be erased after $date at $time. To change your mind, sign in before then.',
    );
  }
}
