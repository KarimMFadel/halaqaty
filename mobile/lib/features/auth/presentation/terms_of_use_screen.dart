import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_hub_screen.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_text_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

/// Where a signed-in person accepts the terms of use (OQ-078).
const termsOfUsePath = '/terms';

/// The words of the agreement screen, in the app's language. With the texts
/// in `assets/legal/` they are what `currentTermsVersion` names: change them
/// and the version together, on the server as well (ADR-043).
class TermsOfUseText {
  const TermsOfUseText(this.rtl);

  final bool rtl;

  String get title => rtl ? 'قبل أن تبدأ' : 'Before you start';
  String get intro => rtl
      ? 'حلقتي تطبيق خيري مجاني لتعليم القرآن الكريم في حلقات. هذا أهم ما توافق عليه:'
      : 'Halaqaty is a free, charitable app for learning the Quran in circles. This is the most important part of what you agree to:';
  List<({IconData icon, String title, String body})> get points => rtl
      ? const [
          (
            icon: Icons.person_outline,
            title: 'السن',
            body:
                'التطبيق لمن عمره 13 سنة فأكثر. ومن هو دون 18 يحتاج موافقة ولي أمره.'
          ),
          (
            icon: Icons.favorite_outline,
            title: 'احترم من معك',
            body:
                'لا إساءة ولا تحرش ولا محتوى فاحشًا ولا رسائل مزعجة ولا انتحال شخصية. ولا تسامح مع ذلك.'
          ),
          (
            icon: Icons.mic_none,
            title: 'أصوات الناس أمانة',
            body: 'لا تسجل صوت أحد ولا تنشره إلا بإذنه.'
          ),
          (
            icon: Icons.shield_outlined,
            title: 'سلامتك',
            body:
                'أبلغ عن أي رسالة أو شخص أو احظره. نراجع كل بلاغ خلال 48 ساعة.'
          ),
          (
            icon: Icons.flag_outlined,
            title: 'عند المخالفة',
            body: 'نحذف المحتوى، وقد نُخرج المخالف من الحلقة أو نغلق حسابه.'
          ),
          (
            icon: Icons.lock_outline,
            title: 'بياناتك',
            body: 'لا إعلانات ولا بيع لبياناتك. ويمكنك حذف حسابك متى شئت.'
          ),
        ]
      : const [
          (
            icon: Icons.person_outline,
            title: 'Age',
            body:
                "The app is for people aged 13 and over. Anyone under 18 needs their guardian's consent."
          ),
          (
            icon: Icons.favorite_outline,
            title: 'Respect the people with you',
            body:
                'No abuse, harassment, obscene content, spam or pretending to be someone else. There is no tolerance for it.'
          ),
          (
            icon: Icons.mic_none,
            title: 'Voices are a trust',
            body:
                "Do not record anyone's voice or share it without their permission."
          ),
          (
            icon: Icons.shield_outlined,
            title: 'Your safety',
            body:
                'Report or block any person, or report a message. We review every report within 48 hours.'
          ),
          (
            icon: Icons.flag_outlined,
            title: 'When a rule is broken',
            body:
                'We remove the content, and may remove the person from the circle or close their account.'
          ),
          (
            icon: Icons.lock_outline,
            title: 'Your data',
            body:
                'No advertising, and we do not sell your data. You can delete your account at any time.'
          ),
        ];
  String get dataConsent => rtl
      ? 'أوافق على استخدام بياناتي كما في سياسة الخصوصية، ومنها مشاركتي في حلقات القرآن وسجل تلاوتي، وقد يدلان على ديني.'
      : 'I agree to the use of my data as the privacy policy describes, including my part in Quran circles and my recitation record, which may reveal my religion.';
  String get consentMissing => rtl
      ? 'ضع علامة على الموافقة أولًا لتتمكن من المتابعة.'
      : 'Tick your agreement first so you can continue.';
  String get accept => rtl ? 'أوافق على الشروط' : 'I agree to the terms';
  String get saving => rtl ? 'جارٍ الحفظ' : 'Saving';
  String get signOut => rtl ? 'تسجيل الخروج' : 'Sign out';
  String get closeAccount =>
      rtl ? 'إيقاف الحساب أو حذفه' : 'Deactivate or delete account';
  String get failed => rtl
      ? 'تعذر حفظ موافقتك، حاول مرة أخرى'
      : 'Could not save your agreement. Try again.';
  String get updateBar => rtl ? 'تحديث' : 'Update';
  String get updateTitle =>
      rtl ? 'حدّث التطبيق للمتابعة' : 'Update the app to continue';
  String get updateBody => rtl
      ? 'تغيرت الشروط، وهذه النسخة من التطبيق لا تعرض النص الجديد. حدّث التطبيق لتقرأه وتوافق عليه.'
      : 'The terms have changed, and this version of the app cannot show the new text. Update the app to read it and agree.';
  String get noConnection => rtl
      ? 'تعذر الاتصال. تأكد من الإنترنت وحاول مرة أخرى.'
      : 'Could not connect. Check your internet and try again.';
  String get tryAgain => rtl ? 'حاول مرة أخرى' : 'Try again';
}

/// Shown at sign-up and, once, to accounts that agreed to an earlier version
/// or to none. Until the person agrees, the app opens only the two texts;
/// they may sign out, or close their account, instead (ADR-043).
class TermsOfUseScreen extends ConsumerStatefulWidget {
  const TermsOfUseScreen({super.key});

  @override
  ConsumerState<TermsOfUseScreen> createState() => _TermsOfUseScreenState();
}

class _TermsOfUseScreenState extends ConsumerState<TermsOfUseScreen> {
  bool _saving = false;
  bool _dataConsent = false;
  bool _consentMissing = false;
  bool _outdatedApp = false;

  Future<void> _accept() async {
    if (!_dataConsent) {
      setState(() => _consentMissing = true);
      return;
    }
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final text = TermsOfUseText(
      Directionality.of(context) == TextDirection.rtl,
    );
    final result =
        await ref.read(authControllerProvider.notifier).acceptTerms();
    if (!mounted) return;
    setState(() {
      _saving = false;
      // A failed retry does not make the app any newer.
      _outdatedApp = _outdatedApp || result == TermsAcceptance.outdatedApp;
    });
    if (result == TermsAcceptance.failed) {
      messenger.showSnackBar(SnackBar(
        content: Text(_outdatedApp ? text.noConnection : text.failed),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = TermsOfUseText(
      Directionality.of(context) == TextDirection.rtl,
    );
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Text(_outdatedApp ? text.updateBar : text.title),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          key: const Key('termsOfUseBody'),
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_outdatedApp) ..._update(text) else ..._agreement(text),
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
                    : Text(_outdatedApp ? text.tryAgain : text.accept),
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
      ),
    );
  }

  List<Widget> _update(TermsOfUseText text) {
    final theme = Theme.of(context);
    return [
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
          text.updateTitle,
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
      ),
      const SizedBox(height: 12),
      Text(
        text.updateBody,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge,
      ),
    ];
  }

  List<Widget> _agreement(TermsOfUseText text) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return [
      Text(text.intro, style: theme.textTheme.bodyLarge),
      const SizedBox(height: 4),
      for (final point in text.points) ...[
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: MergeSemantics(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(point.icon, color: scheme.primary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(point.title, style: theme.textTheme.titleMedium),
                      Text(
                        point.body,
                        style: theme.textTheme.bodyMedium
                            ?.copyWith(color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        const Divider(height: 1),
      ],
      for (final legal in LegalText.values) ...[
        LegalTextTile(text: legal, contentPadding: EdgeInsets.zero),
        const Divider(height: 1),
      ],
      const SizedBox(height: 20),
      Material(
        color: scheme.surfaceContainerLowest,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: _consentMissing
              ? BorderSide(color: scheme.error, width: 2)
              : BorderSide(color: scheme.outline),
        ),
        child: CheckboxListTile(
          key: const Key('termsDataConsent'),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsetsDirectional.fromSTEB(4, 4, 12, 4),
          horizontalTitleGap: 4,
          isError: _consentMissing,
          value: _dataConsent,
          onChanged: _saving
              ? null
              : (value) => setState(() {
                    _dataConsent = value ?? false;
                    _consentMissing = false;
                  }),
          title: Text(text.dataConsent, style: theme.textTheme.bodyMedium),
        ),
      ),
      if (_consentMissing)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Semantics(
            liveRegion: true,
            child: Text(
              text.consentMissing,
              style: theme.textTheme.bodyMedium?.copyWith(color: scheme.error),
            ),
          ),
        ),
    ];
  }
}
