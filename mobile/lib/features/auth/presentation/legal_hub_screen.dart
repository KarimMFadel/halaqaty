import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/presentation/legal_text_screen.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';

/// "Terms and privacy" in the profile: both texts, the version the person
/// agreed to, and the phone's permission settings (FR-075).
class LegalHubScreen extends ConsumerWidget {
  const LegalHubScreen({super.key});

  Future<void> _openPhoneSettings(
      BuildContext context, WidgetRef ref, bool rtl) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await ref.read(microphonePermissionProvider).openSettings();
    } on Exception catch (error) {
      if (error is! PlatformException && error is! MissingPluginException) {
        rethrow;
      }
      messenger.showSnackBar(SnackBar(
        content: Text(rtl
            ? 'تعذر فتح إعدادات الهاتف. افتحها من الهاتف مباشرة.'
            : 'Could not open the phone settings. Open them on your phone.'),
      ));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final version =
        ref.watch(authControllerProvider.select((s) => s.user?.termsVersion));
    return Scaffold(
      appBar:
          AppBar(title: Text(rtl ? 'الشروط والخصوصية' : 'Terms and privacy')),
      body: SafeArea(
        child: ListView(
          children: [
            LegalTextTile(
              text: LegalText.terms,
              subtitle: version == null
                  ? null
                  // Isolated, so that the date keeps its order in Arabic.
                  : rtl
                      ? 'وافقت على نسخة \u2066$version\u2069'
                      : 'You agreed to the version of $version',
            ),
            const LegalTextTile(text: LegalText.privacy),
            ListTile(
              key: const Key('phonePermissionsTile'),
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.mic_none),
              title: Text(rtl ? 'أذونات الهاتف' : 'Phone permissions'),
              subtitle: Text(rtl
                  ? 'الميكروفون والإشعارات'
                  : 'Microphone and notifications'),
              trailing: const Icon(Icons.arrow_forward_ios, size: 16),
              onTap: () => _openPhoneSettings(context, ref, rtl),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens one legal text over the current screen.
class LegalTextTile extends StatelessWidget {
  const LegalTextTile({
    super.key,
    required this.text,
    this.subtitle,
    this.contentPadding = const EdgeInsets.symmetric(horizontal: 20),
  });

  final LegalText text;
  final String? subtitle;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return ListTile(
      key: Key('legalTile-${text.name}'),
      contentPadding: contentPadding,
      leading: Icon(text == LegalText.terms
          ? Icons.description_outlined
          : Icons.lock_outline),
      title: Text(text.title(rtl: rtl)),
      subtitle: subtitle == null ? null : Text(subtitle!),
      trailing: const Icon(Icons.arrow_forward_ios, size: 16),
      onTap: () => context.push(text.path),
    );
  }
}
