import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

/// Where a signed-in person accepts the terms of use (OQ-078).
const termsOfUsePath = '/terms';

/// The short terms of use, in the app's language. The version they carry is
/// `currentTermsVersion`; change the text and the version together, on the
/// server as well (ADR-043).
class TermsOfUseText {
  const TermsOfUseText(this.rtl);

  final bool rtl;

  String get title => rtl ? 'شروط الاستخدام' : 'Terms of use';
  String get intro => rtl
      ? 'حلقتي مجتمع لتعليم القرآن الكريم، لمن عمره 13 سنة فأكثر. باستخدامك التطبيق توافق على ما يلي:'
      : 'Halaqaty is a community for learning the Quran, for people aged 13 and over. By using the app you agree to the following:';
  List<String> get rules => rtl
      ? const [
          'احترم الجميع: لا إساءة ولا تحرش ولا تهديد.',
          'لا محتوى غير لائق: لا كلام ولا صور ولا ملفات فاحشة أو مسيئة أو مخالفة للقانون.',
          'لا رسائل مزعجة، ولا تنتحل شخصية أحد.',
          'يمكنك الإبلاغ عن أي رسالة أو شخص، ويراجع المسؤولون كل بلاغ خلال 48 ساعة.',
          'لا تسامح مع المحتوى المسيء أو مع من يسيء لغيره: يُحذف هذا المحتوى، ويُخرَج من يخالف هذه الشروط من الحلقة أو يُغلق حسابه.',
        ]
      : const [
          'Respect everyone: no abuse, harassment or threats.',
          'No inappropriate content: no obscene, offensive or unlawful words, pictures or files.',
          'No spam, and do not pretend to be someone else.',
          'You can report any message or person, and staff review every report within 48 hours.',
          'There is no tolerance for objectionable content or abusive users: such content is removed, and anyone who breaks these terms is removed from the circle or has their account closed.',
        ];
  String get accept => rtl ? 'أوافق على الشروط' : 'I agree to the terms';
  String get saving => rtl ? 'جارٍ الحفظ' : 'Saving';
  String get signOut => rtl ? 'تسجيل الخروج' : 'Sign out';
  String get closeAccount =>
      rtl ? 'إيقاف الحساب أو حذفه' : 'Deactivate or delete account';
  String get failed => rtl
      ? 'تعذر حفظ موافقتك، حاول مرة أخرى'
      : 'Could not save your agreement. Try again.';
}

/// Shown at sign-up and, once, to accounts made before the terms. Until the
/// person agrees, the app opens nothing else; they may sign out, or close
/// their account, instead (ADR-043).
class TermsOfUseScreen extends ConsumerStatefulWidget {
  const TermsOfUseScreen({super.key});

  @override
  ConsumerState<TermsOfUseScreen> createState() => _TermsOfUseScreenState();
}

class _TermsOfUseScreenState extends ConsumerState<TermsOfUseScreen> {
  bool _saving = false;

  Future<void> _accept() async {
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final failed = TermsOfUseText(
      Directionality.of(context) == TextDirection.rtl,
    ).failed;
    final accepted =
        await ref.read(authControllerProvider.notifier).acceptTerms();
    if (!mounted) return;
    setState(() => _saving = false);
    if (!accepted) {
      messenger.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = TermsOfUseText(
      Directionality.of(context) == TextDirection.rtl,
    );
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false, title: Text(text.title)),
      body: SafeArea(
        child: ListView(
          key: const Key('termsOfUseBody'),
          padding: const EdgeInsets.all(20),
          children: [
            Semantics(
              header: true,
              child: Text(text.intro, style: theme.textTheme.bodyLarge),
            ),
            const SizedBox(height: 16),
            for (final rule in text.rules)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const ExcludeSemantics(
                      child: Padding(
                        padding: EdgeInsetsDirectional.only(top: 2, end: 8),
                        child: Icon(Icons.check_circle_outline, size: 20),
                      ),
                    ),
                    Expanded(
                      child: Text(rule, style: theme.textTheme.bodyLarge),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('termsAcceptButton'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _saving ? null : _accept,
              child: _saving
                  ? SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: text.saving,
                      ),
                    )
                  : Text(text.accept),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('termsSignOutButton'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: _saving
                  ? null
                  : () => ref.read(authControllerProvider.notifier).logout(),
              child: Text(text.signOut),
            ),
            TextButton(
              key: const Key('termsCloseAccount'),
              style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed:
                  _saving ? null : () => context.push(accountClosurePath),
              child: Text(text.closeAccount),
            ),
          ],
        ),
      ),
    );
  }
}
