import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/error_text.dart';

import '../application/auth_controller.dart';
import 'legal_text_screen.dart';
import 'password_reset_screen.dart';

/// The app's own auth messages are English constants; anything else is an
/// error key.
String _localizedAuthError(BuildContext context, String message) {
  final rtl = Directionality.of(context) == TextDirection.rtl;
  return switch (message) {
    authAlreadySignedInError =>
      rtl ? 'سجّل الخروج قبل استخدام حساب آخر.' : message,
    authLogoutCleanupError =>
      rtl ? 'تعذّر تسجيل الخروج بأمان. يرجى المحاولة مجدداً.' : message,
    authFcmCleanupError => rtl
        ? 'تعذّر تأمين إشعارات الحساب السابق. يرجى المحاولة مجدداً.'
        : message,
    authLocalCleanupError => rtl
        ? 'تعذّر إكمال تسجيل الخروج من هذا الجهاز. يرجى المحاولة مجدداً.'
        : message,
    _ => errorText(message, rtl: rtl),
  };
}

/// Groups the sign-in fields, and lets the phone offer to save them only once
/// they proved right: they opened an account, or reached one waiting for
/// erasure. Closing the page after a refusal saves nothing.
class _AccountAutofillGroup extends ConsumerWidget {
  const _AccountAutofillGroup({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Heard at once, because the router closes the page on the next frame.
    ref.listen(
        authControllerProvider
            .select((s) => s.isAuthenticated || s.accountReturn != null),
        (_, accepted) {
      if (accepted) TextInput.finishAutofillContext();
    });
    return AutofillGroup(
      onDisposeAction: AutofillContextAction.cancel,
      child: child,
    );
  }
}

// ---------------------------------------------------------------------------
// Supported languages
// ---------------------------------------------------------------------------

const _supportedLanguages = [
  _LanguageOption(code: 'ar', labelEn: 'Arabic', labelAr: 'العربية'),
  _LanguageOption(code: 'en', labelEn: 'English', labelAr: 'الإنجليزية'),
];

class _LanguageOption {
  const _LanguageOption({
    required this.code,
    required this.labelEn,
    required this.labelAr,
  });
  final String code;
  final String labelEn;
  final String labelAr;
}

/// Full-width in-flight indicator shown while the submit button is disabled,
/// so it must stay readable on the disabled (grey) button surface.
Widget _submitProgress(BuildContext context) {
  return SizedBox(
    height: 20,
    width: 20,
    child: CircularProgressIndicator(
      strokeWidth: 2,
      color: Theme.of(context).colorScheme.onSurfaceVariant,
    ),
  );
}

// ---------------------------------------------------------------------------
// RegisterScreen
// ---------------------------------------------------------------------------

/// Registration screen.
///
/// Flow:
/// 1. Collects email, password, display_name, preferred_language.
/// 2. Creates a Firebase account via [createUserWithEmailAndPassword].
/// 3. Delegates to [AuthController.register] to provision the backend user
///    and persist the opaque backend session ID.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key, this.onSuccess});

  /// Called after successful registration and backend session creation.
  final VoidCallback? onSuccess;

  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _displayNameController = TextEditingController();

  // Starts from the language the form is shown in, so a person who does not
  // touch the field keeps it.
  late String _selectedLanguage =
      ref.read(appLocaleControllerProvider).languageCode;
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    _displayNameController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    // An earlier error must not stay beside the new answer.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await ref.read(authControllerProvider.notifier).register(
          email: _emailController.text.trim(),
          password: _passwordController.text,
          displayName: _displayNameController.text.trim(),
          preferredLanguage: _selectedLanguage,
        );

    if (!mounted) return;
    final authState = ref.read(authControllerProvider);
    if (authState.errorMessage != null) {
      showHalaqatyError(
          context, _localizedAuthError(context, authState.errorMessage!));
    } else if (authState.isAuthenticated) {
      widget.onSuccess?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      authControllerProvider.select((s) => s.isLoading),
    );
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRtl ? 'إنشاء حساب' : 'Create Account'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: _AccountAutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: HalaqatyLogo(size: 56)),
                  const SizedBox(height: 8),
                  Text(
                    isRtl
                        ? 'أنشئ حسابك للانضمام إلى حلقتك'
                        : 'Create your account to join your circle',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),
                  // Display name
                  TextFormField(
                    key: const Key('displayNameField'),
                    controller: _displayNameController,
                    autofillHints: const [AutofillHints.name],
                    textInputAction: TextInputAction.next,
                    textDirection:
                        isRtl ? TextDirection.rtl : TextDirection.ltr,
                    decoration: InputDecoration(
                      labelText: isRtl ? 'الاسم المعروض' : 'Display Name',
                    ),
                    validator: (value) {
                      final v = value?.trim() ?? '';
                      if (v.isEmpty) {
                        return isRtl
                            ? 'الاسم المعروض مطلوب'
                            : 'Display name is required';
                      }
                      if (v.length < 2) {
                        return isRtl
                            ? 'الاسم يجب أن يكون حرفين على الأقل'
                            : 'Display name must be at least 2 characters';
                      }
                      if (v.length > 100) {
                        return isRtl
                            ? 'الاسم يجب أن لا يتجاوز 100 حرف'
                            : 'Display name must be at most 100 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Email
                  TextFormField(
                    key: const Key('emailField'),
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: isRtl ? 'البريد الإلكتروني' : 'Email',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return isRtl ? 'البريد مطلوب' : 'Email is required';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Password
                  TextFormField(
                    key: const Key('passwordField'),
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: isRtl ? 'كلمة المرور' : 'Password',
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? (isRtl ? 'إظهار كلمة المرور' : 'Show password')
                            : (isRtl ? 'إخفاء كلمة المرور' : 'Hide password'),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return isRtl
                            ? 'كلمة المرور مطلوبة'
                            : 'Password is required';
                      }
                      if (value.length < 6) {
                        return isRtl
                            ? 'كلمة المرور يجب أن تكون 6 أحرف على الأقل'
                            : 'Password must be at least 6 characters';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),

                  // Preferred language
                  DropdownButtonFormField<String>(
                    key: const Key('languageDropdown'),
                    initialValue: _selectedLanguage,
                    decoration: InputDecoration(
                      labelText: isRtl ? 'اللغة المفضلة' : 'Preferred Language',
                    ),
                    items: _supportedLanguages
                        .map(
                          (l) => DropdownMenuItem(
                            value: l.code,
                            child: Text(isRtl ? l.labelAr : l.labelEn),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() => _selectedLanguage = v);
                        // Registration choice drives UI direction immediately
                        // (FR-029), before the account exists.
                        ref
                            .read(appLocaleControllerProvider.notifier)
                            .selectLanguage(v);
                      }
                    },
                  ),
                  const SizedBox(height: 24),
                  Text(
                    isRtl
                        ? 'إذا علّمت غيرك في حلقتي، فاسمك جزء من إسناد طلابك. وإذا حذفت حسابك يومًا، فسنسألك هل يبقى اسمك على سجلاتهم.'
                        : "If you teach others here, your name is part of your students' isnad. If you ever delete your account, we will ask whether it may stay on their records.",
                    key: const Key('registerNameNotice'),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),

                  FilledButton(
                    key: const Key('submitButton'),
                    onPressed: isLoading ? null : _submit,
                    child: isLoading
                        ? _submitProgress(context)
                        : Text(isRtl ? 'إنشاء حساب' : 'Register'),
                  ),
                  const SizedBox(height: 16),
                  // The email reaches us before the agreement screen, so what
                  // it is for, and both texts, are here as well (FR-073).
                  Text(
                    isRtl
                        ? 'نستخدم بريدك الإلكتروني لإنشاء حسابك وتسجيل دخولك.'
                        : 'We use your email to create your account and sign you in.',
                    key: const Key('registerEmailNotice'),
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 8,
                    children: [
                      for (final text in LegalText.values)
                        TextButton(
                          key: Key('registerLegal-${text.name}'),
                          style: TextButton.styleFrom(
                            minimumSize: const Size(48, 48),
                          ),
                          onPressed: () => context.push(text.path),
                          child: Text(text.title(rtl: isRtl)),
                        ),
                    ],
                  ),
                  TextButton(
                    key: const Key('registerToLoginLink'),
                    onPressed: () => context.push('/login'),
                    child: Text(
                      isRtl
                          ? 'لديك حساب بالفعل؟ تسجيل الدخول'
                          : 'Already registered? Sign in',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LoginScreen
// ---------------------------------------------------------------------------

/// Login screen.
///
/// Flow:
/// 1. Signs in via Firebase [signInWithEmailAndPassword].
/// 2. Delegates to [AuthController.signIn] to create a backend session.
class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key, this.onSuccess});

  final VoidCallback? onSuccess;

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  bool _obscurePassword = true;

  @override
  void dispose() {
    _emailController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    // An earlier error must not stay beside the new answer.
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    await ref.read(authControllerProvider.notifier).signIn(
          email: _emailController.text.trim(),
          password: _passwordController.text,
        );

    if (!mounted) return;
    final authState = ref.read(authControllerProvider);
    if (authState.errorMessage != null) {
      showHalaqatyError(
          context, _localizedAuthError(context, authState.errorMessage!));
    } else if (authState.isAuthenticated) {
      widget.onSuccess?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    final isLoading = ref.watch(
      authControllerProvider.select((s) => s.isLoading),
    );
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    return Scaffold(
      appBar: AppBar(
        title: Text(isRtl ? 'تسجيل الدخول' : 'Sign In'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Form(
            key: _formKey,
            child: _AccountAutofillGroup(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: HalaqatyLogo(size: 56)),
                  const SizedBox(height: 8),
                  Text(
                    isRtl
                        ? 'مرحباً بعودتك إلى حلقاتك'
                        : 'Welcome back to your circles',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                  ),
                  const SizedBox(height: 24),
                  TextFormField(
                    key: const Key('emailField'),
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [
                      AutofillHints.username,
                      AutofillHints.email,
                    ],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: isRtl ? 'البريد الإلكتروني' : 'Email',
                    ),
                    validator: (value) {
                      if (value == null || value.trim().isEmpty) {
                        return isRtl ? 'البريد مطلوب' : 'Email is required';
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 16),
                  TextFormField(
                    key: const Key('passwordField'),
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: const [AutofillHints.password],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _submit(),
                    decoration: InputDecoration(
                      labelText: isRtl ? 'كلمة المرور' : 'Password',
                      suffixIcon: IconButton(
                        tooltip: _obscurePassword
                            ? (isRtl ? 'إظهار كلمة المرور' : 'Show password')
                            : (isRtl ? 'إخفاء كلمة المرور' : 'Hide password'),
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_off
                              : Icons.visibility,
                        ),
                        onPressed: () => setState(
                          () => _obscurePassword = !_obscurePassword,
                        ),
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return isRtl
                            ? 'كلمة المرور مطلوبة'
                            : 'Password is required';
                      }
                      return null;
                    },
                  ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: TextButton(
                      key: const Key('forgotPasswordLink'),
                      onPressed: isLoading
                          ? null
                          : () => context.push(passwordResetPath,
                              extra: _emailController.text.trim()),
                      child: Text(
                        isRtl ? 'نسيت كلمة المرور؟' : 'Forgot password?',
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  FilledButton(
                    key: const Key('submitButton'),
                    onPressed: isLoading ? null : _submit,
                    child: isLoading
                        ? _submitProgress(context)
                        : Text(isRtl ? 'دخول' : 'Sign In'),
                  ),
                  TextButton(
                    key: const Key('loginToRegisterLink'),
                    onPressed: () => context.push('/register'),
                    child: Text(
                      isRtl
                          ? 'ليس لديك حساب؟ إنشاء حساب'
                          : 'No account yet? Create one',
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// LogoutButton
// ---------------------------------------------------------------------------

/// A button widget that triggers [AuthController.signOut] when tapped.
///
/// Shown as a subordinate outlined action in the account section — clearly
/// separated from the routine profile-save primary action. Shows a loading
/// indicator while logout is in progress.
class LogoutButton extends ConsumerWidget {
  const LogoutButton({super.key, this.onLoggedOut});

  final VoidCallback? onLoggedOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLoading = ref.watch(
      authControllerProvider.select((s) => s.isLoading),
    );
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final scheme = Theme.of(context).colorScheme;

    return OutlinedButton.icon(
      key: const Key('logoutButton'),
      style: OutlinedButton.styleFrom(
        foregroundColor: scheme.error,
        side: BorderSide(color: scheme.error),
      ),
      onPressed: isLoading
          ? null
          : () async {
              await ref.read(authControllerProvider.notifier).signOut();
              if (!context.mounted) return;
              final auth = ref.read(authControllerProvider);
              if (auth.isAuthenticated ||
                  auth.errorMessage == authLocalCleanupError) {
                return;
              }
              onLoggedOut?.call();
            },
      icon: isLoading
          ? SizedBox(
              height: 20,
              width: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: scheme.error,
              ),
            )
          : const Icon(Icons.logout),
      label: Text(isRtl ? 'تسجيل الخروج' : 'Logout'),
    );
  }
}
