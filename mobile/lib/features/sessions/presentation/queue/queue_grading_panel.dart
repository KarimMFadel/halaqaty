import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/recitation_range_fields.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

class QueueGradingPanel extends StatefulWidget {
  const QueueGradingPanel({
    super.key,
    required this.entry,
    required this.assignedRange,
    required this.gradingRequired,
    required this.lifecycle,
    required this.onComplete,
    required this.onCorrect,
    this.onBack,
    this.enabled = true,
  });

  final QueueEntry entry;

  /// The round's range, which a completed turn takes unless it is changed.
  final RecitationRange assignedRange;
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

  @override
  State<QueueGradingPanel> createState() => _QueueGradingPanelState();
}

class _QueueGradingPanelState extends State<QueueGradingPanel> {
  late String? _grade = widget.entry.grade;
  late RecitationRange? _recited = widget.assignedRange;
  late final TextEditingController _notes =
      TextEditingController(text: widget.entry.gradeNotes ?? '');

  bool get _readOnly => widget.lifecycle == 'finalized';
  bool get _completion => widget.entry.status == 'reciting';

  @override
  void dispose() {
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
      _recited = widget.assignedRange;
    }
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
    final title = _completion ? labels.title : labels.correction;
    final saveLabel =
        _completion ? labels.saveCompletion : labels.saveCorrection;
    final hasNoteChange = _notes.text.isNotEmpty ||
        (widget.entry.gradeNotes?.isNotEmpty ?? false);
    final canSave = _completion
        ? _recited != null && (!widget.gradingRequired || _grade != null)
        : _grade != null || hasNoteChange;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: Theme.of(context).textTheme.titleSmall),
        if (_completion)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: RecitedRangeEditor(
              key: ValueKey((widget.entry.id, widget.entry.version)),
              assignedRange: widget.assignedRange,
              onChanged: (range) => setState(() => _recited = range),
            ),
          )
        else
          _VisibleGrade(entry: widget.entry, labels: labels),
        const SizedBox(height: 8),
        GradeChoices(
          selected: _grade,
          onSelected: (grade) => setState(() => _grade = grade),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          maxLength: 500,
          minLines: 1,
          maxLines: 4,
          keyboardType: TextInputType.multiline,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: labels.notes),
        ),
        Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (widget.onBack case final onBack?)
                OutlinedButton(
                  key: const Key('queueGradingBack'),
                  style:
                      OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                  onPressed: onBack,
                  child: Text(labels.back),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
                child: FilledButton(
                  onPressed: canSave && widget.enabled
                      ? () {
                          FocusManager.instance.primaryFocus?.unfocus();
                          final note = _notes.text.isEmpty ? null : _notes.text;
                          if (_completion) {
                            widget.onComplete(
                                _grade,
                                note,
                                _recited == widget.assignedRange
                                    ? null
                                    : _recited);
                          } else {
                            final clearNotes = note == null &&
                                (widget.entry.gradeNotes?.isNotEmpty ?? false);
                            widget.onCorrect(_grade, note, clearNotes);
                          }
                        }
                      : null,
                  child: Text(saveLabel),
                ),
              ),
            ]),
      ],
    );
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
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final grade in _grades)
          _choice(context, grade, SessionUiLabels.gradeLabel(grade, rtl)),
      ],
    );
  }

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
                  onPressed: () => onSelected(grade),
                  child: Text(label),
                )
              : OutlinedButton(
                  onPressed: () => onSelected(grade),
                  child: Text(label),
                ),
        ),
      ),
    );
  }
}

class _Labels {
  const _Labels(this.rtl);

  final bool rtl;

  String get title => rtl ? 'تقييم التلاوة' : 'Grade recitation';
  String get correction =>
      rtl ? 'تصحيح التقييم أو الملاحظة' : 'Correct grade or note';
  String get notes => rtl ? 'ملاحظات المعلم' : 'Teacher notes';
  String get currentGrade => rtl ? 'التقييم الحالي' : 'Current grade';
  String get currentNotes =>
      rtl ? 'ملاحظة المعلم الحالية' : 'Current teacher note';
  String get saveCompletion => rtl ? 'حفظ التقييم' : 'Save grade';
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
