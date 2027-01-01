import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/application/attendance_controller.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_summary.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/session_summary_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/session_report_screen.dart';

/// The attendance of an ended session. Current staff of an active circle get
/// the session's summary: attendance with who recited and the grades (F-011).
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({
    super.key,
    required this.sessionId,
    this.canCorrect = false,
    this.circleId,
    this.circleName,
    this.startedAt,
  });

  final String sessionId;

  /// For current staff, who may correct everyone's attendance but their own.
  final bool canCorrect;

  /// The session's circle, if the caller knows. The summary needs it.
  final String? circleId;
  final String? circleName;

  /// When the session started, if the caller knows.
  final DateTime? startedAt;

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  ({String sessionId, bool canCorrect}) get _args =>
      (sessionId: widget.sessionId, canCorrect: widget.canCorrect);

  /// Null for a person who gets no summary.
  SessionInCircle? get _summarySession => switch (widget.circleId) {
        final circleId? when widget.canCorrect => (
            circleId: circleId,
            sessionId: widget.sessionId
          ),
        _ => null,
      };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(attendanceControllerProvider(_args).notifier).load();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(attendanceControllerProvider(_args));
    final session = _summarySession;
    final turns =
        session == null ? null : ref.watch(sessionTurnsProvider(session));
    final assignments = session == null
        ? null
        : ref.watch(circleAssignmentsProvider(session.circleId));
    // The server refuses when the circle was archived meanwhile, or when the
    // person is no longer staff: attendance shows as for anyone else.
    final isSummary =
        turns != null && turns.failure != ProgressFailure.unavailable;
    final labels = watchMyProgressLabels(context, ref);
    return Scaffold(
      appBar: AppBar(
          title: Text(isSummary
              ? labels.text('ملخص الجلسة', 'Session summary')
              : labels.text('الحضور', 'Attendance'))),
      body: switch (state.status) {
        AttendanceViewStatus.loading when state.records.isEmpty =>
          _loading(isSummary),
        AttendanceViewStatus.error when state.records.isEmpty => _Message(
            text: _errorLabel(state.failure, labels.rtl),
            onRetry: _load,
            labels: labels,
          ),
        _
            when isSummary &&
                (_isFirstLoad(turns) || _isFirstLoad(assignments!)) =>
          _loading(isSummary),
        _
            when state.records.isEmpty &&
                (turns?.pages.lastOrNull ?? const []).isEmpty =>
          isSummary
              ? _Message(
                  text: labels.text('لم تظهر سجلات هذه الجلسة بعد',
                      "This session's records are not here yet"),
                  onRetry: _load,
                  labels: labels,
                )
              : EmptyStateCard(
                  title: labels.text(
                      'لا توجد سجلات حضور', 'No attendance records'),
                  hint: labels.text('ستظهر سجلات الحضور بعد انتهاء الجلسة',
                      'Attendance records appear after the session ends'),
                ),
        _ => _records(
            state,
            labels,
            isSummary: isSummary,
            children: isSummary
                ? _summary(state, turns, assignments!, labels)
                : _attendanceCards(context, state, labels.rtl),
          ),
      },
    );
  }

  Widget _records(
    AttendanceState state,
    ProgressLabels labels, {
    required bool isSummary,
    required List<Widget> children,
  }) =>
      RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          physics: const AlwaysScrollableScrollPhysics(),
          children: [
            if (widget.circleName case final name? when isSummary)
              ProgressNote(labels.name(name)),
            if (widget.startedAt case final startedAt?)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  labels.dateTime(startedAt),
                  key: const Key('attendanceSessionDate'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
            ...children,
            // The summary says it on top, with a way to try again.
            if (state.failure != null && !isSummary)
              Padding(
                padding: const EdgeInsets.all(8),
                child: Text(_errorLabel(state.failure, labels.rtl),
                    style:
                        TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
          ],
        ),
      );

  static bool _isFirstLoad(ProgressLoadState<Object?> state) =>
      state.pages.isEmpty && state.failure == null;

  static Widget _loading(bool isSummary) => HalaqatyLoading(
      words: isSummary
          ? (ar: 'جارٍ تحميل الملخص...', en: 'Loading the summary...')
          : (ar: 'جارٍ تحميل الحضور...', en: 'Loading attendance...'));

  Future<void> _load() async {
    final session = _summarySession;
    await Future.wait([
      ref.read(attendanceControllerProvider(_args).notifier).load(),
      if (session != null) ...[
        ref.read(sessionTurnsProvider(session).notifier).reload(),
        ref.read(circleAssignmentsProvider(session.circleId).notifier).reload(),
      ],
    ]);
  }

  List<Widget> _attendanceCards(
          BuildContext context, AttendanceState state, bool rtl) =>
      [
        for (final (index, record) in state.records.indexed)
          _attendanceCard(context, record, index, state, rtl),
      ];

  List<Widget> _summary(
    AttendanceState state,
    ProgressLoadState<List<SessionTurn>> turns,
    ProgressLoadState<Map<String, OpenParts>> assignments,
    ProgressLabels labels,
  ) {
    final loadedTurns = turns.pages.lastOrNull;
    final failure = _summaryFailure(state, turns, assignments, labels);
    final failureNote = failure == null
        ? null
        : ProgressRefreshFailed(
            message: failure, labels: labels, onRetry: _load);
    if (loadedTurns == null) {
      // Without the turns nobody may be said not to have recited.
      return [
        if (failureNote != null) failureNote,
        ..._attendanceCards(context, state, labels.rtl),
      ];
    }
    final students = assignments.pages.lastOrNull;
    final shared = ref.watch(sharedReportsProvider(widget.sessionId));
    // A report keeps what it was opened with, so it waits for every answer.
    final isCurrent =
        state.isCurrent && !turns.isLoading && !assignments.isLoading;
    return [
      if (failureNote != null) failureNote,
      ...sessionSummaryGroups(
        summary: summarizeSession(state.records, loadedTurns),
        labels: labels,
        student: (student) {
          final record = student.attendance;
          return SessionStudentCard(
            key: Key('attendance-${student.id}'),
            student: student,
            labels: labels,
            correction: switch (record?.correction) {
              final correction? =>
                _correctionLabel(correction.reason, labels.rtl),
              null => null,
            },
            correctButton: record == null
                ? null
                : _correctButton(
                    context,
                    record,
                    localizedPersonName(student.name, rtl: labels.rtl),
                    state,
                    labels.rtl),
            isReportShared: shared.contains(student.id),
            // Only current students are in the list of assignments.
            report: switch (students?[student.id]) {
              final parts? when failure == null => (
                  open: isCurrent ? () => _openReport(student, parts) : null
                ),
              _ => null,
            },
          );
        },
        deleted: (record, index) =>
            _attendanceCard(context, record, index, state, labels.rtl),
      ),
    ];
  }

  /// What did not load or save, in one sentence. No report is offered then:
  /// it could tell a parent something that is no longer true.
  static String? _summaryFailure(
    AttendanceState state,
    ProgressLoadState<List<SessionTurn>> turns,
    ProgressLoadState<Map<String, OpenParts>> assignments,
    ProgressLabels labels,
  ) {
    if (state.failure != null) {
      return state.status == AttendanceViewStatus.error
          ? labels.text('قد لا يكون هذا أحدث حضور، فلا يمكن إعداد التقارير',
              'This may not be the latest attendance, so no report can be made')
          : labels.text(
              'لم يُؤكَّد حفظ التصحيح. أعد التحميل لترى الحضور المسجل.',
              'The correction was not confirmed. Reload to see the recorded attendance.');
    }
    if (turns.failure != null) {
      return turns.pages.isEmpty
          ? labels.text('تعذّر تحميل التسميع', 'Could not load the recitations')
          : labels.text(
              'قد لا يكون هذا أحدث ملخص', 'This may not be the latest summary');
    }
    if (assignments.failure != null) {
      return labels.text('تعذّر تحميل الواجبات، فلا يمكن إعداد التقارير',
          'Could not load the assignments, so no report can be made');
    }
    return null;
  }

  void _openReport(SessionStudent student, OpenParts assignment) {
    final shared = sharedReportsProvider(widget.sessionId).notifier;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SessionReportScreen(
        student: student,
        assignment: assignment,
        circleName: widget.circleName,
        startedAt: widget.startedAt,
        onShareOpened: () {
          if (mounted) {
            ref.read(shared).update((students) => {...students, student.id});
          }
        },
      ),
    ));
  }

  Widget _attendanceCard(
    BuildContext context,
    AttendanceRecord record,
    int index,
    AttendanceState state,
    bool rtl,
  ) {
    final name = switch (record.displayName) {
      '' => rtl ? 'العضو ${index + 1}' : 'Member ${index + 1}',
      // An erased person has no name; the widgets show the label for that.
      null => null,
      final name => localizedPersonName(name, rtl: rtl),
    };
    final userId = record.userId;
    return Card(
      key: Key('attendance-${userId ?? 'erased-$index'}'),
      child: ListTile(
        leading: const HalaqatyBadge.icon(Icons.person_outline),
        title: PersonNameText(name),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(attendanceStatusLabel(record.status, rtl)),
            if (record.correction case final correction?)
              Text(_correctionLabel(correction.reason, rtl)),
          ],
        ),
        trailing: _correctButton(context, record, name, state, rtl),
      ),
    );
  }

  /// Null when the viewer may not correct [record].
  Widget? _correctButton(
    BuildContext context,
    AttendanceRecord record,
    String? name,
    AttendanceState state,
    bool rtl,
  ) {
    final userId = record.userId;
    // A deleted person has no ID, so nobody can correct their record.
    if (!widget.canCorrect ||
        userId == null ||
        userId ==
            ref.watch(authControllerProvider.select((auth) => auth.user?.id))) {
      return null;
    }
    return IconButton(
      key: Key('attendanceCorrect-$userId'),
      tooltip: rtl ? 'تصحيح حضور $name' : 'Correct attendance for $name',
      // The controller saves one correction at a time and refuses others.
      onPressed: state.savingUserId != null
          ? null
          : () => _showCorrection(context, userId, record, rtl),
      icon: const Icon(Icons.edit_outlined),
    );
  }

  Future<void> _showCorrection(
    BuildContext context,
    String userId,
    AttendanceRecord record,
    bool rtl,
  ) async {
    final correction = await showDialog<(AttendanceStatus, String)>(
      context: context,
      builder: (_) => _CorrectionDialog(initialStatus: record.status, rtl: rtl),
    );
    if (correction == null || !mounted) return;
    await ref.read(attendanceControllerProvider(_args).notifier).correct(
          userId: userId,
          status: correction.$1,
          reason: correction.$2,
        );
  }
}

/// One sentence with a way to try again.
class _Message extends StatelessWidget {
  const _Message({
    required this.text,
    required this.onRetry,
    required this.labels,
  });

  final String text;
  final VoidCallback onRetry;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              Text(text, textAlign: TextAlign.center),
              OutlinedButton(
                key: const Key('attendanceRetry'),
                onPressed: onRetry,
                child: Text(labels.text('إعادة المحاولة', 'Retry')),
              ),
            ],
          ),
        ),
      );
}

/// Closes with the corrected status and its reason, or with nothing.
class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({required this.initialStatus, required this.rtl});

  final AttendanceStatus initialStatus;
  final bool rtl;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  // Owned here because the field still builds while the dialog closes.
  final _reason = TextEditingController();

  /// Null until a status is chosen, when the recorded one is unknown here.
  late AttendanceStatus? _status =
      widget.initialStatus == AttendanceStatus.unknown
          ? null
          : widget.initialStatus;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = widget.rtl;
    return AlertDialog(
      scrollable: true,
      title: Text(rtl ? 'تصحيح الحضور' : 'Correct attendance'),
      content: Column(mainAxisSize: MainAxisSize.min, children: [
        DropdownButton<AttendanceStatus>(
          key: const Key('attendanceStatus'),
          value: _status,
          isExpanded: true,
          hint: Text(attendanceStatusLabel(widget.initialStatus, rtl)),
          items: [
            for (final value in AttendanceStatus.values)
              if (value != AttendanceStatus.unknown)
                DropdownMenuItem(
                  value: value,
                  child: Text(attendanceStatusLabel(value, rtl)),
                ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _status = value);
          },
        ),
        TextField(
          key: const Key('attendanceReason'),
          controller: _reason,
          maxLength: 1000,
          maxLines: 3,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: rtl ? 'سبب التصحيح' : 'Reason for correction',
          ),
        ),
      ]),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(rtl ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          key: const Key('attendanceSaveCorrection'),
          onPressed: switch (_status) {
            final status? when _reason.text.trim().isNotEmpty => () =>
                Navigator.of(context).pop((status, _reason.text)),
            _ => null,
          },
          child: Text(rtl ? 'حفظ' : 'Save'),
        ),
      ],
    );
  }
}

/// Localized name of an attendance status.
String attendanceStatusLabel(AttendanceStatus status, bool rtl) =>
    switch (status) {
      AttendanceStatus.present => rtl ? 'حاضر' : 'Present',
      AttendanceStatus.late => rtl ? 'متأخر' : 'Late',
      AttendanceStatus.absent => rtl ? 'غائب' : 'Absent',
      AttendanceStatus.excused => rtl ? 'بعذر' : 'Excused',
      AttendanceStatus.unknown => unknownValueLabel(rtl),
    };

/// An excuse decision corrects attendance with a code in place of a typed
/// reason.
String _correctionLabel(String reason, bool rtl) => switch (reason) {
      'excuse_approved' => rtl ? 'قُبل عذر الطالب' : 'Excuse accepted',
      'excuse_withdrawn' =>
        rtl ? 'لم يعد العذر مقبولًا' : 'Excuse no longer accepted',
      _ => rtl ? 'تم التصحيح: $reason' : 'Corrected: $reason',
    };

String _errorLabel(AttendanceFailure? failure, bool rtl) => switch (failure) {
      AttendanceFailure.permission =>
        rtl ? 'لا يمكن عرض الحضور' : 'Attendance is unavailable',
      AttendanceFailure.network =>
        rtl ? 'تعذر الاتصال. حاول مرة أخرى.' : 'Connection failed. Try again.',
      _ => rtl ? 'تعذر تحميل الحضور' : 'Unable to load attendance',
    };
