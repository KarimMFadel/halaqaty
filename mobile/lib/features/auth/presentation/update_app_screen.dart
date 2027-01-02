import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_update.dart';
import 'package:halaqaty_mobile/core/app_store.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

/// Where a person whose version of the app is too old is held.
const updateAppPath = '/update';

/// The words shown when an old version of the app cannot continue.
class UpdateAppText {
  const UpdateAppText(this.rtl);

  final bool rtl;

  String get bar => rtl ? 'تحديث' : 'Update';
  String get title =>
      rtl ? 'حدّث التطبيق للمتابعة' : 'Update the app to continue';
  String get oldVersion => rtl
      ? 'هذه النسخة من التطبيق قديمة ولم تعد تعمل. حسابك وحلقاتك محفوظة كما هي.'
      : 'This version of the app is old and no longer works. Your account and circles are safe.';
  String get withoutStore => rtl
      ? 'نزّل النسخة الجديدة من المكان الذي حصلت منه على التطبيق، ثم افتحه من جديد.'
      : 'Get the new version from the same place you got it before, then open the app again.';
  String get openStore => rtl ? 'افتح المتجر' : 'Open the store';
  String get storeFailed => rtl
      ? 'تعذر فتح المتجر. افتحه بنفسك وابحث عن «حلقتي».'
      : 'Could not open the store. Open it yourself and search for Halaqaty.';
  String get noConnection => rtl
      ? 'تعذر الاتصال. تأكد من الإنترنت وحاول مرة أخرى.'
      : 'Could not connect. Check your internet and try again.';
  String get stillOutdated => rtl
      ? 'ما زالت هذه النسخة تحتاج إلى التحديث.'
      : 'This version still needs the update.';
  String get checking => rtl ? 'جارٍ التحقق' : 'Checking';
  String get tryAgain => rtl ? 'حاول مرة أخرى' : 'Try again';
  String get signOut => rtl ? 'تسجيل الخروج' : 'Sign out';
  String get closeAccount =>
      rtl ? 'إيقاف الحساب أو حذفه' : 'Deactivate or delete account';
}

/// Shown when the server says that this version of the app is too old. Signing
/// out and closing the account stay possible, as with the outdated terms.
class UpdateAppScreen extends ConsumerStatefulWidget {
  const UpdateAppScreen({super.key});

  @override
  ConsumerState<UpdateAppScreen> createState() => _UpdateAppScreenState();
}

class _UpdateAppScreenState extends ConsumerState<UpdateAppScreen> {
  bool _checking = false;

  Future<void> _tryAgain() async {
    setState(() => _checking = true);
    final messenger = ScaffoldMessenger.of(context);
    final text = UpdateAppText(Directionality.of(context) == TextDirection.rtl);
    final result = await ref.read(appOutdatedProvider.notifier).checkAgain();
    if (!mounted) return;
    setState(() => _checking = false);
    final message = switch (result) {
      AppVersionCheck.accepted => null,
      AppVersionCheck.outdated => text.stillOutdated,
      AppVersionCheck.noConnection => text.noConnection,
    };
    if (message == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final text = UpdateAppText(Directionality.of(context) == TextDirection.rtl);
    final hasStore = ref.watch(storeUrlProvider).isNotEmpty;
    final isSignedIn =
        ref.watch(authControllerProvider.select((s) => s.isAuthenticated));
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(text.bar),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              UpdateAppNotice(
                body: hasStore
                    ? text.oldVersion
                    : '${text.oldVersion}\n\n${text.withoutStore}',
              ),
              const SizedBox(height: 16),
              UpdateTryAgainButton(
                key: const Key('updateAppTryAgain'),
                isBusy: _checking,
                onPressed: _tryAgain,
              ),
              if (isSignedIn) ...[
                const SizedBox(height: 8),
                LeaveAccountButtons(isEnabled: !_checking),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Says that the app must be updated and why, with a button to the store when
/// this release knows its address.
class UpdateAppNotice extends ConsumerWidget {
  const UpdateAppNotice({super.key, required this.body});

  final String body;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = UpdateAppText(Directionality.of(context) == TextDirection.rtl);
    final theme = Theme.of(context);
    final storeUrl = ref.watch(storeUrlProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        ExcludeSemantics(
          child: Icon(Icons.system_update,
              size: 56, color: theme.colorScheme.primary),
        ),
        const SizedBox(height: 16),
        Semantics(
          header: true,
          liveRegion: true,
          child: Text(
            text.title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 12),
        Text(
          body,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyLarge,
        ),
        if (storeUrl.isNotEmpty) ...[
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('updateAppStore'),
            style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () async {
              final messenger = ScaffoldMessenger.of(context);
              if (await openAppStore(storeUrl)) return;
              messenger
                ..hideCurrentSnackBar()
                ..showSnackBar(SnackBar(content: Text(text.storeFailed)));
            },
            child: Text(text.openStore),
          ),
        ],
      ],
    );
  }
}

/// "Try again" below an [UpdateAppNotice]. It steps back when there is a store
/// button, which is what helps most.
class UpdateTryAgainButton extends ConsumerWidget {
  const UpdateTryAgainButton(
      {super.key, required this.isBusy, required this.onPressed});

  final bool isBusy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = UpdateAppText(Directionality.of(context) == TextDirection.rtl);
    final child = isBusy
        ? SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              semanticsLabel: text.checking,
            ),
          )
        : Text(text.tryAgain);
    const size = Size(48, 48);
    return ref.watch(storeUrlProvider).isEmpty
        ? FilledButton(
            style: FilledButton.styleFrom(minimumSize: size),
            onPressed: isBusy ? null : onPressed,
            child: child,
          )
        : OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: size),
            onPressed: isBusy ? null : onPressed,
            child: child,
          );
  }
}

/// Signing out and closing the account, for a page that holds a signed-in
/// person.
class LeaveAccountButtons extends ConsumerWidget {
  const LeaveAccountButtons({super.key, required this.isEnabled});

  final bool isEnabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final text = UpdateAppText(Directionality.of(context) == TextDirection.rtl);
    final style = TextButton.styleFrom(minimumSize: const Size(48, 48));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextButton(
          key: const Key('termsSignOutButton'),
          style: style,
          onPressed: isEnabled
              ? () => ref.read(authControllerProvider.notifier).signOut()
              : null,
          child: Text(text.signOut),
        ),
        TextButton(
          key: const Key('termsCloseAccount'),
          style: style,
          onPressed: isEnabled ? () => context.push(accountClosurePath) : null,
          child: Text(text.closeAccount),
        ),
      ],
    );
  }
}
