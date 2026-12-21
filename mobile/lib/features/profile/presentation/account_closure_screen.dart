import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/circles/application/settle_circles_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/closure_widgets.dart';

/// Where the person chooses between a pause and deletion.
const accountClosurePath = '/account-closure';

String closureConfirmPath(AccountClosureKind kind) =>
    '$accountClosurePath/${kind.name}';

String _settleCirclesPath(AccountClosureKind kind) =>
    '${closureConfirmPath(kind)}/circles';

/// Deactivate or delete: two choices of equal weight (FR-024).
class AccountClosureScreen extends ConsumerWidget {
  const AccountClosureScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final status = ref.watch(accountClosureStatusProvider);
    final isReady = !status.isLoading &&
        !status.hasError &&
        (status.valueOrNull?.isAvailable ?? false);
    // Keeps the owner's choices while any closure screen is open.
    ref.listen(settleCirclesProvider, (_, __) {});

    Future<void> goOn(AccountClosureKind kind) async {
      final ownsCircles = status.requireValue.ownedCircles.isNotEmpty;
      if (!ownsCircles) {
        final reviewsCircles =
            await context.push<bool>(closureConfirmPath(kind)) ?? false;
        if (!context.mounted) return;
        if (reviewsCircles) await context.push(_settleCirclesPath(kind));
      } else {
        await context.push(_settleCirclesPath(kind));
      }
      // An answer to a request may have arrived meanwhile.
      if (context.mounted) ref.invalidate(accountClosureStatusProvider);
    }

    Widget choice(AccountClosureKind kind, IconData icon, String title,
            String text) =>
        Expanded(
          child: _ChoiceCard(
            key: Key('closureChoice_${kind.name}'),
            icon: icon,
            title: title,
            text: text,
            onTap: isReady ? () => goOn(kind) : null,
          ),
        );

    return Scaffold(
      appBar: AppBar(
        title: Text(
            isRtl ? 'إيقاف الحساب أو حذفه' : 'Deactivate or delete account'),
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
                  ? 'تعذر تحميل حالة حسابك. تحقق من الاتصال ثم أعد المحاولة.'
                  : 'We could not load your account status. Check your connection, then retry.',
              onAction: () => ref.invalidate(accountClosureStatusProvider),
            )
          else if (!isReady)
            ClosureMessage(
              text: isRtl
                  ? 'إغلاق الحساب غير متاح حاليًا للمعلمين والمشرفين.'
                  : 'Closing an account is not available to teachers and supervisors yet.',
            ),
          // Both choices get the height of the taller one.
          IntrinsicHeight(
              child: Column(spacing: 16, children: [
            choice(
              AccountClosureKind.deactivation,
              Icons.pause_circle_outline,
              isRtl ? 'إيقاف مؤقت' : 'Deactivate',
              isRtl
                  ? 'خذ استراحة للمدة التي تريدها. لن يُمحى شيء، وتعود بتسجيل الدخول.'
                  : 'Take a break for as long as you like. Nothing is erased, and you come back by signing in.',
            ),
            choice(
              AccountClosureKind.deletion,
              Icons.delete_outline,
              isRtl ? 'حذف الحساب' : 'Delete',
              isRtl
                  ? 'يُغلق حسابك الآن، وأمامك 30 يومًا للتراجع. بعدها تُمحى بياناتك الشخصية.'
                  : 'Your account closes now. You have 30 days to change your mind. After that, your personal data is erased.',
            ),
          ])),
          Text(
            isRtl
                ? 'إزالة التطبيق من هاتفك لا توقف حسابك ولا تحذفه.'
                : 'Removing the app from your phone does not deactivate or delete your account.',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    super.key,
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        enabled: onTap != null,
        contentPadding: const EdgeInsets.all(16),
        leading: Icon(icon),
        title: Text(title, style: Theme.of(context).textTheme.titleMedium),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(text),
        ),
        // Material mirrors this icon once for RTL.
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      ),
    );
  }
}
