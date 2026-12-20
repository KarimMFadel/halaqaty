import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/localized_dates.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/profile_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closed_screen.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';

/// Last step before closing: what happens, the password, and one button.
class AccountClosureConfirmScreen extends ConsumerStatefulWidget {
  const AccountClosureConfirmScreen({super.key, required this.kind});

  final AccountClosureKind kind;

  @override
  ConsumerState<AccountClosureConfirmScreen> createState() =>
      _AccountClosureConfirmScreenState();
}

class _AccountClosureConfirmScreenState
    extends ConsumerState<AccountClosureConfirmScreen> {
  final _password = TextEditingController();
  final _passwordFocus = FocusNode();
  final _questionKey = GlobalKey();
  final _messageKey = GlobalKey();

  bool get _isDeletion => widget.kind == AccountClosureKind.deletion;

  @override
  void dispose() {
    _password.dispose();
    _passwordFocus.dispose();
    super.dispose();
  }

  /// Brings the person to what needs their attention.
  void _showProblem(ClosureProblem problem) {
    final key = problem == ClosureProblem.nameAnswerMissing
        ? _questionKey
        : _messageKey;
    // The field cannot take focus until the next frame enables it again.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (problem.isAboutPassword) return _passwordFocus.requestFocus();
      final target = key.currentContext;
      if (target != null) Scrollable.ensureVisible(target, alignment: 0.2);
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(closedAccountProvider, (_, closed) {
      if (closed != null) context.go(accountClosedPath);
    });
    ref.listen(accountClosureControllerProvider, (previous, next) {
      final problem = next.problem;
      // Answering the name question keeps an older problem on the screen.
      if (problem != null && previous?.keepName == next.keepName) {
        _showProblem(problem);
      }
    });
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final form = ref.watch(accountClosureControllerProvider);
    final status = ref.watch(accountClosureStatusProvider).valueOrNull;
    final askKeepName = _isDeletion && (status?.askKeepName ?? false);
    final problem = form.problem ??
        ((status?.isInLiveSession ?? false)
            ? ClosureProblem.inLiveSession
            : null);

    void submit() => ref.read(accountClosureControllerProvider.notifier).close(
          kind: widget.kind,
          password: _password.text,
          askKeepName: askKeepName,
        );

    return PopScope(
      canPop: !form.isSubmitting,
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isDeletion
              ? (isRtl ? 'حذف الحساب' : 'Delete account')
              : (isRtl ? 'إيقاف الحساب مؤقتًا' : 'Deactivate account')),
        ),
        body: ClosurePage(
          children: [
            if (_isDeletion)
              ..._deletionFacts(
                isRtl: isRtl,
                wroteAboutOthers: askKeepName,
                keepsName: askKeepName && form.keepName == true,
              )
            else
              _FactList(
                icon: Icons.check,
                facts: isRtl
                    ? const [
                        'ستخرج من حسابك على كل الأجهزة.',
                        'لن تظهر في قوائم الأعضاء ولا في البحث.',
                        'لن تصلك إشعارات.',
                        'لن يُمحى شيء من بياناتك.',
                        'تعود في أي وقت بتسجيل الدخول.',
                      ]
                    : const [
                        'You are signed out on every device.',
                        'You do not appear in member lists or search.',
                        'You get no notifications.',
                        'None of your data is erased.',
                        'Come back at any time by signing in.',
                      ],
              ),
            if (askKeepName)
              _NameQuestion(
                key: _questionKey,
                answer: form.keepName,
                isMissing: problem == ClosureProblem.nameAnswerMissing,
                onAnswer: form.isSubmitting
                    ? null
                    : ref
                        .read(accountClosureControllerProvider.notifier)
                        .answerNameQuestion,
              ),
            _PasswordField(
              controller: _password,
              focusNode: _passwordFocus,
              enabled: !form.isSubmitting,
              problem: problem,
              onSubmitted: submit,
            ),
            if (problem != null &&
                !problem.isAboutPassword &&
                problem != ClosureProblem.nameAnswerMissing)
              ClosureMessage(
                key: _messageKey,
                text: _problemText(problem, isRtl),
              ),
            FilledButton(
              key: const Key('closureConfirmButton'),
              style: _isDeletion
                  ? FilledButton.styleFrom(
                      backgroundColor: theme.colorScheme.error,
                      foregroundColor: theme.colorScheme.onError,
                    )
                  : null,
              onPressed: form.isSubmitting ? null : submit,
              child: form.isSubmitting
                  ? SizedBox(
                      height: 20,
                      width: 20,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        semanticsLabel: isRtl ? 'جارٍ التنفيذ' : 'Working',
                      ),
                    )
                  : Text(
                      _isDeletion
                          ? (isRtl ? 'حذف الحساب' : 'Delete account')
                          : (isRtl ? 'إيقاف الحساب' : 'Deactivate account'),
                      textAlign: TextAlign.center,
                    ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _deletionFacts({
    required bool isRtl,
    required bool wroteAboutOthers,
    required bool keepsName,
  }) {
    // An estimate: the server sends the exact date after closing.
    final date = isolatedName(
        localizedFullDate(DateTime.now().add(const Duration(days: 30)), isRtl));
    final teacherNotes =
        isRtl ? 'ملاحظات المعلمين عنك' : "Teachers' notes about you";
    return [
      _DateBlock(
        text: isRtl
            ? 'إذا أكدت اليوم، يُغلق حسابك الآن وتُمحى بياناتك الشخصية بعد $date. يمكنك التراجع قبل ذلك بتسجيل الدخول.'
            : 'If you confirm today, your account closes now and your personal data is erased after $date. You can change your mind before then by signing in.',
      ),
      _FactList(
        key: const Key('closureErasedList'),
        title: isRtl ? 'ما سيُمحى' : 'What is erased',
        icon: Icons.close,
        facts: [
          if (keepsName)
            isRtl
                ? 'بريدك وهاتفك وبقية ملفك الشخصي'
                : 'Your email, phone, and the rest of your profile'
          else
            isRtl
                ? 'اسمك وبريدك وهاتفك وبقية ملفك الشخصي'
                : 'Your name, email, phone, and the rest of your profile',
          isRtl
              ? 'نصوص رسائلك وملفاتك ورسائلك الصوتية'
              : 'The text of your messages, your files, and your voice notes',
          isRtl
              ? 'أسباب أعذارك وإشعاراتك'
              : 'Your excuse reasons and notifications',
          if (!keepsName) teacherNotes,
        ],
      ),
      _FactList(
        key: const Key('closureKeptList'),
        title: isRtl ? 'ما سيبقى' : 'What is kept',
        icon: Icons.check,
        facts: [
          if (keepsName)
            isRtl
                ? 'سجلات التلاوة والتقييم والحضور، ومعها اسمك'
                : 'Recitation, grade, and attendance records, with your name'
          else
            isRtl
                ? 'سجلات التلاوة والتقييم والحضور، دون اسمك، حتى تبقى سجلات الحلقة صحيحة'
                : "Recitation, grade, and attendance records, without your name, so that the circle's records stay correct",
          if (wroteAboutOthers)
            isRtl
                ? 'ما كتبته لطلابك من تقييمات وملاحظات، لأنه جزء من سجلهم'
                : 'Grades and notes you wrote for your students, because they are part of their record',
          if (keepsName) teacherNotes,
        ],
      ),
    ];
  }
}

String _problemText(ClosureProblem problem, bool isRtl) => switch (problem) {
      ClosureProblem.passwordMissing =>
        isRtl ? 'كلمة المرور مطلوبة' : 'Password is required',
      ClosureProblem.wrongPassword =>
        isRtl ? 'كلمة المرور غير صحيحة.' : 'The password is not correct.',
      ClosureProblem.signInTooOld => isRtl
          ? 'انتهت مهلة التأكيد. أدخل كلمة المرور مرة أخرى.'
          : 'The confirmation timed out. Enter your password again.',
      ClosureProblem.nameAnswerMissing =>
        isRtl ? 'اختر إجابة للمتابعة.' : 'Choose an answer to continue.',
      ClosureProblem.inLiveSession => isRtl
          ? 'أنت الآن في جلسة مباشرة. غادرها ثم حاول مرة أخرى. لم يتغير شيء.'
          : 'You are in a live session. Leave it, then try again. Nothing changed.',
      ClosureProblem.circlesChanged => isRtl
          ? 'تغيّرت حلقاتك. راجع القائمة ثم أكد مرة أخرى. لم يتغير شيء.'
          : 'Your circles changed. Check the list, then confirm again. Nothing changed.',
      ClosureProblem.unavailable => isRtl
          ? 'إغلاق الحساب غير متاح حاليًا للمعلمين والمشرفين.'
          : 'Closing an account is not available to teachers and supervisors yet.',
      ClosureProblem.offline =>
        isRtl ? 'لا يوجد اتصال بالإنترنت.' : 'There is no internet connection.',
      ClosureProblem.notCompleted => isRtl
          ? 'تعذر إكمال الطلب. لم يتغير شيء. حاول مرة أخرى.'
          : 'We could not complete this. Nothing changed. Try again.',
      ClosureProblem.unknownOutcome => isRtl
          ? 'انقطع الاتصال ولا نعرف هل اكتمل الطلب. حاول مرة أخرى.'
          : 'The connection was lost, and we do not know if this finished. Try again.',
    };

class _DateBlock extends StatelessWidget {
  const _DateBlock({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: scheme.softFill,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.event_outlined, color: scheme.onSoftFill),
          const SizedBox(width: 12),
          Expanded(
            child: Text(text, style: TextStyle(color: scheme.onSurface)),
          ),
        ],
      ),
    );
  }
}

/// A list of facts, announced again when an answer changes it.
class _FactList extends StatelessWidget {
  const _FactList({
    super.key,
    this.title,
    required this.icon,
    required this.facts,
  });

  final String? title;
  final IconData icon;
  final List<String> facts;

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 12,
          children: [
            if (title != null)
              Semantics(header: true, child: SectionHeader(title: title)),
            for (final fact in facts)
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon,
                      size: 20,
                      color: Theme.of(context).colorScheme.onSurfaceVariant),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Semantics(
                      liveRegion: title != null,
                      child: Text(fact),
                    ),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Asks whether the person's name may stay on their students' records. No
/// answer is selected or recommended (FR-054).
class _NameQuestion extends ConsumerWidget {
  const _NameQuestion({
    super.key,
    required this.answer,
    required this.isMissing,
    required this.onAnswer,
  });

  final bool? answer;
  final bool isMissing;
  final ValueChanged<bool>? onAnswer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final name = isolatedName(ref.watch(profileControllerProvider
            .select((state) => state.profile?.displayName)) ??
        ref.watch(authControllerProvider.select((s) => s.user?.displayName)) ??
        '');
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Semantics(
              header: true,
              child: SectionHeader(
                title: isRtl
                    ? 'هل يبقى اسمك على سجلات طلابك؟'
                    : "May your name stay on your students' records?",
              ),
            ),
            Text(isRtl
                ? 'اسم من علّم وقيّم جزء من إسناد الطالب. القرار لك، ويمكنك حذف حسابك في الحالتين.'
                : "The name of the person who taught and graded is part of a student's isnad. It is your decision, and you can delete your account either way."),
            RadioGroup<bool>(
              groupValue: answer,
              onChanged: (value) {
                if (value != null) onAnswer?.call(value);
              },
              child: Column(
                children: [
                  RadioListTile(
                    key: const Key('closureKeepName'),
                    value: true,
                    enabled: onAnswer != null,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isRtl
                        ? 'نعم، يبقى اسمي: «$name». وتبقى معه ملاحظات المعلمين عني.'
                        : 'Yes, keep my name: "$name". Teachers\' notes about me stay with it.'),
                  ),
                  RadioListTile(
                    key: const Key('closureRemoveName'),
                    value: false,
                    enabled: onAnswer != null,
                    contentPadding: EdgeInsets.zero,
                    title: Text(isRtl
                        ? 'لا، يُحذف اسمي. ويظهر بدلًا منه «مستخدم محذوف».'
                        : 'No, remove my name. "Deleted user" is shown instead.'),
                  ),
                ],
              ),
            ),
            if (isMissing)
              Semantics(
                liveRegion: true,
                child: Text(
                  _problemText(ClosureProblem.nameAnswerMissing, isRtl),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.error),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _PasswordField extends StatefulWidget {
  const _PasswordField({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.problem,
    required this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final ClosureProblem? problem;
  final VoidCallback onSubmitted;

  @override
  State<_PasswordField> createState() => _PasswordFieldState();
}

class _PasswordFieldState extends State<_PasswordField> {
  bool _isHidden = true;

  @override
  Widget build(BuildContext context) {
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final problem = widget.problem;
    return TextField(
      key: const Key('closurePasswordField'),
      controller: widget.controller,
      focusNode: widget.focusNode,
      enabled: widget.enabled,
      obscureText: _isHidden,
      autofillHints: const [AutofillHints.password],
      textInputAction: TextInputAction.done,
      onSubmitted: (_) => widget.onSubmitted(),
      decoration: InputDecoration(
        labelText: isRtl ? 'كلمة المرور' : 'Password',
        helperText: isRtl
            ? 'نطلبها للتأكد من أنك صاحب الحساب.'
            : 'We ask for it to make sure this is your account.',
        helperMaxLines: 3,
        errorText: problem != null && problem.isAboutPassword
            ? _problemText(problem, isRtl)
            : null,
        errorMaxLines: 3,
        suffixIcon: IconButton(
          tooltip: _isHidden
              ? (isRtl ? 'إظهار كلمة المرور' : 'Show password')
              : (isRtl ? 'إخفاء كلمة المرور' : 'Hide password'),
          icon: Icon(_isHidden ? Icons.visibility_off : Icons.visibility),
          onPressed: () => setState(() => _isHidden = !_isHidden),
        ),
      ),
    );
  }
}
