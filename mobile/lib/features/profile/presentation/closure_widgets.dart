import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';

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
  const ClosureMessage(
      {super.key, required this.text, this.onAction, this.actionLabel});

  final String text;
  final VoidCallback? onAction;

  /// Retry when null.
  final String? actionLabel;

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
          if (onAction != null)
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: scheme.onErrorContainer,
                minimumSize: const Size(48, 48),
              ),
              onPressed: onAction,
              child: Text(actionLabel ?? (isRtl ? 'إعادة المحاولة' : 'Retry')),
            ),
        ],
      ),
    );
  }
}

/// Progress inside the tapped button.
class ClosureProgress extends StatelessWidget {
  const ClosureProgress({super.key});

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          semanticsLabel: Directionality.of(context) == TextDirection.rtl
              ? 'جارٍ التنفيذ'
              : 'Working',
        ),
      );
}

/// A date that the person must not miss.
class ClosureDateBlock extends StatelessWidget {
  const ClosureDateBlock({super.key, required this.text});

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
class ClosureFactList extends StatelessWidget {
  const ClosureFactList({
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

/// What to tell the person about [problem].
String closureProblemText(ClosureProblem problem, bool isRtl) =>
    switch (problem) {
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
      ClosureProblem.circleInSession => isRtl
          ? 'توجد جلسة نشطة في إحدى حلقاتك. لم يتغير شيء.'
          : 'One of your circles has a live session. Nothing changed.',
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
