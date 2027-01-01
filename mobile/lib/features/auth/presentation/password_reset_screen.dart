import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';

import '../application/password_reset_controller.dart';

const passwordResetPath = '/password-reset';

/// Catches slips such as a missing `@`; Firebase decides what is valid.
final _emailShape = RegExp(r'^\S+@\S+\.\S+$');

/// Asks for a password reset email (OQ-079). The answer is the same whether or
/// not the email has an account.
class PasswordResetScreen extends ConsumerStatefulWidget {
  const PasswordResetScreen({super.key, this.initialEmail = ''});

  /// What the person already typed on the sign-in screen.
  final String initialEmail;

  @override
  ConsumerState<PasswordResetScreen> createState() =>
      _PasswordResetScreenState();
}

class _PasswordResetScreenState extends ConsumerState<PasswordResetScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _emailController =
      TextEditingController(text: widget.initialEmail);

  @override
  void dispose() {
    _emailController.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    ref.read(passwordResetControllerProvider.notifier).send(
          email: _emailController.text.trim(),
          languageCode: ref.read(appLocaleControllerProvider).languageCode,
        );
  }

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final status = ref.watch(passwordResetControllerProvider);
    ref.listen(passwordResetControllerProvider, (_, next) {
      // An earlier error must not stay beside the new answer.
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      final problem = _problemText(next, isRtl);
      if (problem != null) showHalaqatyError(context, problem);
    });

    return Scaffold(
      appBar: AppBar(
        title: Text(isRtl ? 'استعادة كلمة المرور' : 'Reset password'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: status == PasswordResetStatus.sent
              ? _ResetSent(email: _emailController.text.trim())
              : _buildForm(status, isRtl),
        ),
      ),
    );
  }

  Widget _buildForm(PasswordResetStatus status, bool isRtl) {
    final isSending = status == PasswordResetStatus.sending;
    return Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isRtl
                ? 'اكتب بريدك، وسنرسل إليك رابطًا لاختيار كلمة مرور جديدة.'
                : 'Enter your email, and we will send you a link to choose a new password.',
            style: Theme.of(context).textTheme.bodyLarge,
          ),
          const SizedBox(height: 24),
          TextFormField(
            key: const Key('passwordResetEmailField'),
            controller: _emailController,
            enabled: !isSending,
            keyboardType: TextInputType.emailAddress,
            autofillHints: const [AutofillHints.email],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: isRtl ? 'البريد الإلكتروني' : 'Email',
            ),
            validator: (value) => _emailProblem(value?.trim() ?? '', isRtl),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const Key('passwordResetSendButton'),
            onPressed: isSending ? null : _submit,
            child: isSending
                ? SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      semanticsLabel: isRtl ? 'جارٍ الإرسال' : 'Sending',
                    ),
                  )
                : Text(isRtl ? 'إرسال الرابط' : 'Send link'),
          ),
        ],
      ),
    );
  }
}

String? _emailProblem(String email, bool isRtl) {
  if (email.isEmpty) return isRtl ? 'البريد مطلوب' : 'Email is required';
  return _emailShape.hasMatch(email) ? null : _invalidEmailText(isRtl);
}

String _invalidEmailText(bool isRtl) =>
    isRtl ? 'اكتب بريدًا إلكترونيًا صحيحًا' : 'Enter a valid email address';

String? _problemText(PasswordResetStatus status, bool isRtl) =>
    switch (status) {
      PasswordResetStatus.editing ||
      PasswordResetStatus.sending ||
      PasswordResetStatus.sent =>
        null,
      PasswordResetStatus.invalidEmail => _invalidEmailText(isRtl),
      PasswordResetStatus.offline => isRtl
          ? 'لا يوجد اتصال بالإنترنت. حاول مرة أخرى.'
          : 'There is no internet connection. Try again.',
      PasswordResetStatus.tooManyRequests => isRtl
          ? 'طلبات كثيرة. انتظر قليلًا ثم حاول مرة أخرى.'
          : 'Too many requests. Wait a while, then try again.',
      PasswordResetStatus.failed => isRtl
          ? 'تعذر إرسال الرسالة. حاول مرة أخرى.'
          : 'We could not send the message. Try again.',
    };

/// What to do next. It must never say whether the email has an account.
class _ResetSent extends ConsumerWidget {
  const _ResetSent({required this.email});

  final String email;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        Icon(
          Icons.mark_email_read_outlined,
          size: 56,
          color: Theme.of(context).colorScheme.primary,
        ),
        Text(
          email,
          textAlign: TextAlign.center,
          textDirection: TextDirection.ltr,
          style: textTheme.titleMedium,
        ),
        Semantics(
          liveRegion: true,
          child: Text(
            isRtl
                ? 'إذا كان لهذا البريد حساب، فستصلك رسالة فيها رابط لاختيار كلمة مرور جديدة.'
                : 'If this email has an account, you will get a message with a link to choose a new password.',
            style: textTheme.bodyLarge,
          ),
        ),
        Text(
          isRtl
              ? 'لم تجدها؟ ابحث في الرسائل غير المرغوب فيها. وبعد اختيار كلمة المرور، ارجع إلى التطبيق وسجّل الدخول بها.'
              : 'Cannot find it? Check your spam folder. After you choose a password, come back to the app and sign in with it.',
          style: textTheme.bodyLarge,
        ),
        FilledButton(
          key: const Key('passwordResetBackToLogin'),
          onPressed: context.pop,
          child: Text(isRtl ? 'العودة لتسجيل الدخول' : 'Back to sign in'),
        ),
        TextButton(
          key: const Key('passwordResetAnotherEmail'),
          onPressed: ref.read(passwordResetControllerProvider.notifier).edit,
          child: Text(isRtl
              ? 'تصحيح البريد أو إعادة الإرسال'
              : 'Correct the email or send again'),
        ),
      ],
    );
  }
}
