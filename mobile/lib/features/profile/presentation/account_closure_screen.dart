import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

/// Where the person chooses between a pause and deletion.
const accountClosurePath = '/account-closure';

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

    Widget choice(AccountClosureKind kind, IconData icon, String title,
            String text) =>
        Expanded(
          child: _ChoiceCard(
            key: Key('closureChoice_${kind.name}'),
            icon: icon,
            title: title,
            text: text,
            onTap: isReady
                ? () => context.push('$accountClosurePath/${kind.name}')
                : null,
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
              onRetry: () => ref.invalidate(accountClosureStatusProvider),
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

/// One scrolling column, kept readable on wide screens.
class ClosurePage extends StatelessWidget {
  const ClosurePage({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: children,
            ),
          ),
        ),
      ),
    );
  }
}

/// A problem beside its cause, announced once to a screen reader.
class ClosureMessage extends StatelessWidget {
  const ClosureMessage({super.key, required this.text, this.onRetry});

  final String text;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.errorContainer,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.error_outline, color: scheme.onErrorContainer),
              const SizedBox(width: 12),
              Expanded(
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    text,
                    style: TextStyle(color: scheme.onErrorContainer),
                  ),
                ),
              ),
            ],
          ),
          if (onRetry != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: scheme.onErrorContainer,
                minimumSize: const Size(48, 48),
              ),
              onPressed: onRetry,
              child: Text(isRtl ? 'إعادة المحاولة' : 'Retry'),
            ),
        ],
      ),
    );
  }
}
