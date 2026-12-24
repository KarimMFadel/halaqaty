import 'dart:async';

import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/recitation_range_fields.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

class QueueGradingPanel extends StatefulWidget {
  const QueueGradingPanel({
    super.key,
    required this.entry,
    required this.assignedRange,
    this.dueRange,
    this.asksGrade = true,
    required this.gradingRequired,
    required this.lifecycle,
    required this.onComplete,
    required this.onCorrect,
    this.onBack,
    this.enabled = true,
    this.layout,
  });

  final QueueEntry entry;

  /// The round's range, which a completed turn takes unless it is changed.
  final RecitationRange assignedRange;

  /// What is left of the student's own assignment, which the recited range
  /// starts from instead of the round's.
  final RecitationRange? dueRange;

  /// False to confirm the recited range only, with no grade and no note.
  final bool asksGrade;
  final bool gradingRequired;
  final String lifecycle;

  /// The recited range is null when the student recited the round's range.
  final void Function(
      String? grade, String? notes, RecitationRange? recitedRange) onComplete;
  final void Function(String? grade, String? notes, bool clearNotes) onCorrect;

  /// Back from grading in place, without finishing the turn.
  final VoidCallback? onBack;

  /// False while the queue cannot accept the grade, such as reconnecting.
  final bool enabled;

  /// Places the fields and their buttons apart, as the room does with its
  /// fixed buttons. Without it they follow each other.
  final Widget Function(List<Widget> fields, Widget buttons)? layout;

  @override
  State<QueueGradingPanel> createState() => _QueueGradingPanelState();
}

class _QueueGradingPanelState extends State<QueueGradingPanel> {
  late String? _grade = widget.entry.grade;

  /// What the recited range starts from.
  late RecitationRange _start = _expected;
  late RecitationRange? _recited = _start;

  /// Whether the teacher started to change the recited range.
  bool _isRangeTouched = false;

  /// While this runs, the range to confirm is too new to have been read. A
  /// second tap on "Finish recitation" would land on the confirm button.
  Timer? _rangeIsNew;
  late final TextEditingController _notes =
      TextEditingController(text: widget.entry.gradeNotes ?? '');

  @override
  void initState() {
    super.initState();
    _noticeNewRange();
  }

  void _noticeNewRange() {
    if (widget.asksGrade) return;
    _rangeIsNew?.cancel();
    _rangeIsNew = Timer(const Duration(milliseconds: 500), () {});
  }

  RecitationRange get _expected => widget.dueRange ?? widget.assignedRange;
  bool get _readOnly => widget.lifecycle == 'finalized';
  bool get _completion => widget.entry.status == 'reciting';

  @override
  void dispose() {
    _rangeIsNew?.cancel();
    _notes.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant QueueGradingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.id != widget.entry.id ||
        oldWidget.entry.version != widget.entry.version) {
      _grade = widget.entry.grade;
      _notes.text = widget.entry.gradeNotes ?? '';
      _isRangeTouched = false;
    }
    // An assignment that arrives late never replaces the teacher's own choice.
    if (!_isRangeTouched && _start != _expected) _noticeNewRange();
    if (!_isRangeTouched) _recited = _start = _expected;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final labels = _Labels(rtl);
    if (_readOnly) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(rtl ? SessionUiLabels.queueEnded : labels.finalized),
          _VisibleGrade(entry: widget.entry, labels: labels),
        ],
      );
    }
    if (!_completion && widget.entry.status != 'completed') {
      return const SizedBox.shrink();
    }
    final title = _completion
        ? labels.titleFor(nameOrDeletedUser(widget.entry.studentName, rtl: rtl),
            asksGrade: widget.asksGrade)
        : labels.correction;
    final saveLabel = !_completion
        ? labels.saveCorrection
        : widget.asksGrade
            ? labels.saveCompletion
            : labels.confirm(_recited);
    final hasNoteChange = _notes.text.isNotEmpty ||
        (widget.entry.gradeNotes?.isNotEmpty ?? false);
    final canSave = _completion
        ? _recited != null && (!widget.gradingRequired || _grade != null)
        : _grade != null || hasNoteChange;
    final fields = [
      Text(title, style: Theme.of(context).textTheme.titleMedium),
      if (_completion)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: RecitedRangeEditor(
            key: ValueKey((widget.entry.id, widget.entry.version)),
            assignedRange: _start,
            onChanged: (range) => setState(() {
              _isRangeTouched = true;
              _recited = range;
            }),
          ),
        )
      else
        _VisibleGrade(entry: widget.entry, labels: labels),
      if (widget.asksGrade) ...[
        const SizedBox(height: 8),
        GradeChoices(
          selected: _grade,
          onSelected: (grade) => setState(() => _grade = grade),
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _notes,
          maxLength: 500,
          minLines: 1,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: labels.notes),
        ),
      ],
    ];
    final buttons = DockButtons(
      main: FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
        onPressed: canSave && widget.enabled
            ? (widget.asksGrade ? _save : _confirmRange)
            : null,
        child: Text(saveLabel, textAlign: TextAlign.center),
      ),
      beside: switch (widget.onBack) {
        null => null,
        final onBack => OutlinedButton(
            key: const Key('queueGradingBack'),
            style: OutlinedButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: onBack,
            child: Text(labels.back, textAlign: TextAlign.center),
          ),
      },
    );
    if (widget.layout case final layout?) return layout(fields, buttons);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [...fields, buttons],
    );
  }

  void _confirmRange() {
    // A screen reader's tap is always meant for the button it named.
    if ((_rangeIsNew?.isActive ?? false) &&
        !MediaQuery.accessibleNavigationOf(context)) {
      return;
    }
    _save();
  }

  void _save() {
    FocusManager.instance.primaryFocus?.unfocus();
    final note = _notes.text.isEmpty ? null : _notes.text;
    if (_completion) {
      widget.onComplete(
          _grade, note, _recited == widget.assignedRange ? null : _recited);
    } else {
      final clearNotes =
          note == null && (widget.entry.gradeNotes?.isNotEmpty ?? false);
      widget.onCorrect(_grade, note, clearNotes);
    }
  }
}

/// Contract grade values always render localized (FR-028), never raw.
const _grades = ['excellent', 'good', 'acceptable', 'needs_review', 'repeat'];

/// The grades side by side, so one tap grades a turn.
class GradeChoices extends StatelessWidget {
  const GradeChoices({
    super.key,
    required this.selected,
    required this.onSelected,
  });

  final String? selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return LayoutBuilder(builder: (context, constraints) {
      // As many equal columns as fit, and one at large text.
      final columns = roomUsesLargeText(context)
          ? 1
          : ((constraints.maxWidth + 8) / 112).floor().clamp(1, _grades.length);
      final width = (constraints.maxWidth - 8 * (columns - 1)) / columns;
      return Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final grade in _grades)
            SizedBox(
              width: width.floorToDouble(),
              child: _choice(
                  context, grade, SessionUiLabels.gradeLabel(grade, rtl)),
            ),
        ],
      );
    });
  }

  static final _style = ButtonStyle(
      padding: WidgetStatePropertyAll(
          const EdgeInsets.symmetric(horizontal: 8, vertical: 4)));

  Widget _choice(BuildContext context, String grade, String label) {
    final isSelected = grade == selected;
    return MergeSemantics(
      child: Semantics(
        selected: isSelected,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          // The selected grade gets a filled treatment so the selection is
          // visible, not semantics-only.
          child: isSelected
              ? FilledButton(
                  style: _style,
                  onPressed: () => onSelected(grade),
                  child: Text(label, textAlign: TextAlign.center),
                )
              : OutlinedButton(
                  style: _style,
                  onPressed: () => onSelected(grade),
                  child: Text(label, textAlign: TextAlign.center),
                ),
        ),
      ),
    );
  }
}

class _Labels {
  const _Labels(this.rtl);

  final bool rtl;

  String titleFor(String name, {required bool asksGrade}) => asksGrade
      ? (rtl ? 'تقييم التلاوة: $name' : 'Grade: $name')
      : (rtl ? 'تأكيد المقروء: $name' : 'Confirm the range: $name');
  String get correction =>
      rtl ? 'تصحيح التقييم أو الملاحظة' : 'Correct grade or note';
  String get notes =>
      rtl ? 'ملاحظة للطالب (اختياري)' : 'Note for the student (optional)';
  String get currentGrade => rtl ? 'التقييم الحالي' : 'Current grade';
  String get currentNotes =>
      rtl ? 'ملاحظة المعلم الحالية' : 'Current teacher note';
  String get saveCompletion => rtl ? 'حفظ التقييم' : 'Save grade';

  /// Names what is recorded, which large text may push off the screen.
  String confirm(RecitationRange? range) => range == null
      ? (rtl ? 'تأكيد المقروء' : 'Confirm range')
      : (rtl
          ? 'تأكيد: ${range.text(rtl: true)}'
          : 'Confirm: ${range.text(rtl: false)}');
  String get saveCorrection => rtl ? 'حفظ التصحيح' : 'Save correction';
  String get back => rtl ? 'رجوع' : 'Back';
  String get finalized => 'Round finalized; grading is read-only';

  String grade(String value) => SessionUiLabels.gradeLabel(value, rtl);
}

class _VisibleGrade extends StatelessWidget {
  const _VisibleGrade({required this.entry, required this.labels});

  final QueueEntry entry;
  final _Labels labels;

  @override
  Widget build(BuildContext context) {
    if (entry.grade == null && entry.gradeNotes == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (entry.grade != null)
            Text('${labels.currentGrade}: ${labels.grade(entry.grade!)}'),
          if (entry.gradeNotes != null && entry.gradeNotes!.isNotEmpty)
            Text('${labels.currentNotes}: ${entry.gradeNotes}'),
        ],
      ),
    );
  }
}
