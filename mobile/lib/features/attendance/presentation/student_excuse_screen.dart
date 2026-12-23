import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_controllers.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_reason.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_details.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The session a student came from, shown until there is a request.
typedef ExcuseSession = ({String circleName, DateTime startsAt});

/// The student's excuse for one session: the form first, then the request's
/// status with its decisions.
class StudentExcuseScreen extends ConsumerWidget {
  /// Opens a request that exists, such as from a notification.
  const StudentExcuseScreen.request(String requestId, {super.key})
      : _lookup = (requestId: requestId, occurrence: null),
        _session = null;

  /// Starts an excuse, or shows the one already sent from another device.
  const StudentExcuseScreen.session({
    super.key,
    required ExcuseOccurrence occurrence,
    required ExcuseSession session,
  })  : _lookup = (requestId: null, occurrence: occurrence),
        _session = session;

  final ExcuseLookup _lookup;

  /// Null only when [_lookup] names an existing request.
  final ExcuseSession? _session;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final form = excuseFormProvider(_lookup);
    final formState = ref.watch(form);
    // A new account's form starts in an equal state, so only this notices it.
    final controller = ref.watch(form.notifier);
    ref.listen(form, (before, after) {
      final hasSent = before != null &&
          before.isSending &&
          !after.isSending &&
          after.failure == null;
      if (!hasSent) return;
      unawaited(SemanticsService.sendAnnouncement(
        View.of(context),
        labels.text('تم إرسال العذر', 'Excuse sent'),
        Directionality.of(context),
      ));
    });
    return ProgressScaffold(
      title: labels.text('العذر', 'Excuse'),
      slivers: [
        ExcuseRequestSliver(
          lookup: _lookup,
          labels: labels,
          partsOf: (request) => [
            _sessionCard(context, request, labels),
            if (request == null || formState.isEditing && request.canEdit)
              _ExcuseForm(
                state: formState,
                request: request,
                controller: controller,
                labels: labels,
              )
            else
              ..._status(request, formState, controller, labels),
          ],
        ),
      ],
    );
  }

  Widget _sessionCard(
      BuildContext context, ExcuseRequest? request, ProgressLabels labels) {
    final (circleName, startsAt) = request == null
        ? (_session!.circleName, _session.startsAt)
        : (request.circleName, request.startsAt);
    return MergeSemantics(
      child: ProgressCard(
        margin: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text(circleName, style: Theme.of(context).textTheme.titleSmall),
            ProgressNote(labels.sessionTime(startsAt)),
            if (request != null)
              ExcuseChip(excuse: request.summary, labels: labels),
          ],
        ),
      ),
    );
  }

  List<Widget> _status(ExcuseRequest request, ExcuseFormState form,
          ExcuseFormController controller, ProgressLabels labels) =>
      [
        Text(labels.studentEffect(request)),
        if (form.failure case final failure?)
          ExcuseFailureNote(labels.sendFailure(failure)),
        ExcuseReasonCard(
            request: request, privacy: _privacy(labels), labels: labels),
        if (request.canEdit) _editButton(request, controller, labels),
        ExcuseDecisions(decisions: request.decisions, labels: labels),
      ];

  Widget _editButton(ExcuseRequest request, ExcuseFormController controller,
      ProgressLabels labels) {
    const key = Key('excuseEdit');
    return request.status == ExcuseStatus.pending
        ? OutlinedButton(
            key: key,
            onPressed: controller.open,
            child: Text(labels.text('تعديل السبب', 'Edit the reason')),
          )
        : FilledButton(
            key: key,
            onPressed: controller.open,
            child:
                Text(labels.text('إرسال توضيح جديد', 'Send a new explanation')),
          );
  }
}

String _privacy(ProgressLabels labels) => labels.text(
    'لا يقرأ السبب إلا أنت ومعلمو الحلقة ومشرفوها الحاليون.',
    'Only you and the circle’s current teachers and supervisors can read the reason.');

/// Where the student types. The text stays after a failed send, and goes with
/// the screen.
class _ExcuseForm extends StatefulWidget {
  const _ExcuseForm({
    required this.state,
    required this.request,
    required this.controller,
    required this.labels,
  });

  final ExcuseFormState state;

  /// The request being changed, or null for a first excuse.
  final ExcuseRequest? request;
  final ExcuseFormController controller;
  final ProgressLabels labels;

  @override
  State<_ExcuseForm> createState() => _ExcuseFormState();
}

class _ExcuseFormState extends State<_ExcuseForm> with WidgetsBindingObserver {
  late final _text = TextEditingController(text: widget.state.text);
  final _focus = FocusNode();
  final _sendKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  /// The keyboard opened or changed size.
  @override
  void didChangeMetrics() => _keepSendVisible();

  /// While typing, a small phone's keyboard must not hide Send: the field
  /// alone scrolls into view by itself, Send below it does not.
  void _keepSendVisible() {
    if (!_focus.hasFocus) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final send = _sendKey.currentContext;
      if (!mounted || send == null) return;
      unawaited(Scrollable.ensureVisible(
        send,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: const Duration(milliseconds: 150),
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    final _ExcuseForm(:state, :request, :controller, :labels) = widget;
    final isRejected = request?.status == ExcuseStatus.rejected;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: excuseSpacing,
      children: [
        // Above the field, so the field and Send fit together over the
        // keyboard of a small phone.
        ExcusePrivacyNote(_privacy(labels)),
        TextField(
          key: const Key('excuseReason'),
          controller: _text,
          focusNode: _focus,
          onChanged: (text) {
            controller.write(text);
            _keepSendVisible();
          },
          readOnly: state.isSending,
          minLines: 4,
          maxLines: 10,
          // The keyboard must not learn from a private text.
          enableIMEPersonalizedLearning: false,
          decoration: InputDecoration(
            labelText: isRejected
                ? labels.text('التوضيح الجديد', 'New explanation')
                : labels.reasonTitle,
            alignLabelWithHint: true,
            errorText: _problem(state.text),
            errorMaxLines: 10,
            // The field's own counter counts a joined emoji as one character,
            // unlike the server.
            counterText:
                '${excuseReasonLength(state.text)} / $maxExcuseReasonLength',
          ),
        ),
        if (state.failure case final failure?)
          ExcuseFailureNote(labels.sendFailure(failure)),
        KeyedSubtree(
          key: _sendKey,
          child: FilledButton(
            key: const Key('excuseSend'),
            onPressed: state.isSending || !isValidExcuseReason(state.text)
                ? null
                : controller.send,
            child: Text(switch (request?.status) {
              _ when state.isSending =>
                labels.text('جارٍ الإرسال…', 'Sending…'),
              null => labels.text('إرسال العذر', 'Send excuse'),
              ExcuseStatus.rejected =>
                labels.text('إرسال التوضيح', 'Send explanation'),
              _ => labels.text('حفظ التعديل', 'Save changes'),
            }),
          ),
        ),
        if (request != null)
          OutlinedButton(
            key: const Key('excuseCancel'),
            onPressed: state.isSending ? null : controller.cancel,
            child: Text(labels.text('إلغاء', 'Cancel')),
          ),
      ],
    );
  }

  String? _problem(String text) {
    if (text.isEmpty || isValidExcuseReason(text)) return null;
    return hasVisibleCharacter(text)
        ? widget.labels.text('السبب أطول من $maxExcuseReasonLength حرف.',
            'The reason is longer than $maxExcuseReasonLength characters.')
        : widget.labels.text('اكتب سببًا ظاهرًا، فالمسافات وحدها لا تكفي.',
            'Write a visible reason. Spaces alone are not enough.');
  }
}
