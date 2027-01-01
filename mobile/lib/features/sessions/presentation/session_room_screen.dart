import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/notifications/application/notification_permission_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/application/session_summary_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_place.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/next_assignment_step.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_notices.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_views.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_manager_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_student_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/labeled_number_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/recitation_range_fields.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/speak_request_banner.dart';

/// What the current turn starts from, and whether it may still arrive or could
/// not be loaded.
typedef _DueAssignment = ({
  RecitationRange? range,
  bool isLoading,
  bool isFailed,
});

const _DueAssignment _noAssignment =
    (range: null, isLoading: false, isFailed: false);

/// Opens [room] over the whole app, so that no main bar shows (F-020 FR-001).
/// Completes once the room is closed and the server was told, so a list
/// reloaded next does not still count this person.
Future<void> openSessionRoom(
    BuildContext context, SessionRoomScreen room) async {
  await Navigator.of(context, rootNavigator: true)
      .push(MaterialPageRoute<void>(builder: (_) => room));
  if (!context.mounted) return;
  await ProviderScope.containerOf(context, listen: false)
      .read(sessionRoomControllerProvider(room.sessionId).notifier)
      .departureReported();
}

class SessionRoomScreen extends ConsumerWidget {
  const SessionRoomScreen(
      {super.key,
      required this.sessionId,
      this.circleId,
      this.circleName,
      this.canStart = false,
      this.canCorrectAttendance = false,
      this.isEnded = false,
      this.startedAt});
  final String sessionId;

  /// The session's circle, for its summary once it ended.
  final String? circleId;

  /// The circle's name for the header, when the caller knows it.
  final String? circleName;
  final bool canStart;
  final bool canCorrectAttendance;
  final bool isEnded;

  /// When the session started, if the caller knows. Joining tells it too.
  final DateTime? startedAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final controller =
        ref.watch(sessionRoomControllerProvider(sessionId).notifier);
    final asksBeforeLeaving = ref.watch(sessionRoomControllerProvider(sessionId)
        .select((state) => state.asksBeforeLeaving));
    return SessionRoomPresence(
      sessionId: sessionId,
      controller: controller,
      asksBeforeLeaving: asksBeforeLeaving,
      // Under the presence, which the Leave buttons look up.
      child: Consumer(
          builder: (context, ref, _) => _buildRoom(context, ref, controller)),
    );
  }

  /// When the assignments have to be read again: the room opened, the turn
  /// changed or was completed, or the step that sets the next one closed.
  static Object? _assignmentMoment(SessionRoomState state) {
    if (!state.asksBeforeLeaving) return null;
    final queue = state.queueState?.queue;
    return (
      queue?.roundId,
      currentTurn(queue)?.id,
      queue?.entries.where((entry) => entry.status == 'completed').length,
      state.queueState?.completedTurn == null,
    );
  }

  /// What is left of the assignment of the person whose turn this is about: the
  /// current student for staff, or the student's own.
  _DueAssignment _dueAssignment(WidgetRef ref, SessionRoomState state) {
    final session = state.connection?.session;
    if (session == null) return _noAssignment;
    final queue = state.queueState?.queue;
    final OpenParts? parts;
    var isFailed = false;
    var isLoading = false;
    if (state.isModerator) {
      final circle = ref.watch(circleAssignmentsProvider(session.circleId));
      isFailed = circle.failure != null;
      // Without the session's start, no assignment is filled in anyway.
      isLoading =
          !isFailed && circle.pages.isEmpty && session.actualStart != null;
      parts = isFailed
          ? null
          : circle.pages.lastOrNull?[currentTurn(queue)?.studentId];
    } else {
      parts = ref
          .watch(myAssignmentsProvider)
          .pages
          .lastOrNull
          ?.where((mine) => mine.circleId == session.circleId)
          .firstOrNull
          ?.parts;
    }
    return (
      range: dueRange(parts, AssignmentPart.ofRound(queue?.roundType),
          sessionStart: session.actualStart),
      isLoading: isLoading,
      isFailed: isFailed,
    );
  }

  Widget _buildRoom(
      BuildContext context, WidgetRef ref, SessionRoomController controller) {
    final state = ref.watch(sessionRoomControllerProvider(sessionId));
    // F-008 T026: an ended room (teacher end or `session.ended` event) feeds
    // the gentle denied-permission prompt path (FR-017). The permission
    // controller deduplicates: it prompts on denial only, once per install.
    ref.listen<bool>(
      sessionRoomControllerProvider(sessionId)
          .select((roomState) => roomState.status == SessionRoomStatus.ended),
      (_, ended) {
        if (ended) {
          ref
              .read(notificationPermissionControllerProvider.notifier)
              .onFirstSessionEnded();
        }
      },
    );
    void readAssignments() {
      final circleId = ref
          .read(sessionRoomControllerProvider(sessionId))
          .connection
          ?.session
          .circleId;
      if (circleId != null) ref.invalidate(circleAssignmentsProvider(circleId));
      ref.invalidate(myAssignmentsProvider);
    }

    ref.listen(
        sessionRoomControllerProvider(sessionId).select(_assignmentMoment),
        (_, moment) {
      // While the next assignment is being set, what it started from stays.
      final isSetting = ref
              .read(sessionRoomControllerProvider(sessionId))
              .queueState
              ?.completedTurn !=
          null;
      if (moment != null && !isSetting) readAssignments();
    });
    final displayState =
        isEnded ? state.copyWith(status: SessionRoomStatus.ended) : state;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final circleId = state.connection?.session.circleId;
    final isOutside = displayState.status == SessionRoomStatus.ended ||
        !state.asksBeforeLeaving;
    void leave() => unawaited(SessionRoomPresence.requestLeave(context));
    if (isOutside) {
      return RoomStatePage(
        circleName: circleName,
        state: displayState,
        canStart: canStart,
        isStaff: canCorrectAttendance,
        onEnter: () =>
            canStart ? controller.start(sessionId) : controller.join(sessionId),
        onRetry: controller.retry,
        onLeave: leave,
        onReviewAttendance: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => AttendanceScreen(
              sessionId: sessionId,
              canCorrect: canCorrectAttendance,
              circleId: this.circleId,
              circleName: circleName,
              startedAt: startedAt ?? state.connection?.session.actualStart,
            ),
          ),
        ),
      );
    }
    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: RoomHeader(circleName: circleName, state: state, onLeave: leave),
      bottomNavigationBar: RoomBar(
        sessionId: sessionId,
        circleId: circleId,
        chatAvailable:
            state.status == SessionRoomStatus.connected && !state.isDeparting,
      ),
      // In the body only, so a request to speak never covers the bar.
      body: SpeakRequestHost(
          sessionId: sessionId,
          child: LayoutBuilder(
              builder: (context, body) => Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.status == SessionRoomStatus.connected)
                        _StatusAnnouncement(
                            label: rtl
                                ? SessionUiLabels.connected
                                : 'Connected. You can listen now.'),
                      // At most half the body, scrolling, so at large text the
                      // room's views keep a share of a short screen.
                      ConstrainedBox(
                        constraints:
                            BoxConstraints(maxHeight: body.maxHeight / 2),
                        child: RoomNotices(sessionId: sessionId),
                      ),
                      Expanded(
                          child: _RoomViews(
                        sessionId: sessionId,
                        circleId: circleId,
                        turn: _turnView(
                          context,
                          state,
                          controller,
                          due: _dueAssignment(ref, state),
                          onRetryAssignments: readAssignments,
                        ),
                      )),
                    ],
                  ))),
    );
  }

  Widget _turnView(
    BuildContext context,
    SessionRoomState state,
    SessionRoomController controller, {
    required _DueAssignment due,
    required VoidCallback onRetryAssignments,
  }) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final queueState = state.queueState;
    if (queueState == null) {
      return TurnLayout(
        stage: RoomStage(
          queue: null,
          participants: state.participants,
          isKnown: false,
          small: state.isModerator,
        ),
        children: const [],
      );
    }
    if (!state.isModerator) {
      return QueueStudentPanel(
        queue: queueState.queue,
        myEntry: _myEntry(queueState.queue?.entries, state.currentUserId),
        status: _queueStudentPanelStatus(state),
        participants: state.participants,
        isMicrophoneOn: state.isMicrophoneOn,
        dueRange: due.range,
        optOutStatus: _studentOptOutStatus(queueState.optOutFeedback),
        onRequestOptOut: controller.requestQueueOptOut,
      );
    }
    final circleId = state.connection?.session.circleId;
    if (queueState.completedTurn case final turn? when circleId != null) {
      return NextAssignmentStep(
        key: ValueKey(turn),
        turn: turn,
        circleId: circleId,
        onClose: controller.closeCompletedTurn,
      );
    }
    return QueueManagerPanel(
      queue: queueState.queue,
      status: _queuePanelStatus(state),
      participants: state.participants,
      preparedRoundNumber: queueState.preparedRoundNumber,
      currentUserId: state.currentUserId,
      gradingEntryId: queueState.gradingEntryId,
      dueRange: due.range,
      isLoadingAssignments: due.isLoading,
      onRetryAssignments: due.isFailed ? onRetryAssignments : null,
      onPrepare: () => _showRoundDetailsDialog(
        context,
        sessionId: sessionId,
        rtl: rtl,
        title: rtl ? SessionUiLabels.prepareRound : 'Prepare round',
        circleId: circleId,
        queue: queueState.queue,
        onConfirm: controller.prepareQueueRound,
      ),
      onReorder: (target) => _showQueueReorderDialog(
        context,
        sessionId: sessionId,
        rtl: rtl,
        preorder: target.preorder,
        onConfirm: (order) => controller.reorderQueue(
          order,
          expectedVersion: target.version,
          roundId: target.roundId,
        ),
      ),
      onMove: () => _showMoveEntryDialog(
        context,
        sessionId: sessionId,
        rtl: rtl,
        entries: queueState.queue?.entries ?? const <QueueEntry>[],
        onConfirm: controller.moveQueueEntry,
      ),
      onAdvance: controller.advanceQueue,
      onStart: controller.startSelectedQueueEntry,
      onSkip: controller.skipSelectedQueueEntry,
      onBeginGrading: controller.beginQueueGrading,
      onCancelGrading: controller.cancelQueueGrading,
      onCompleteWithoutGrade: (entryId) =>
          controller.completeQueueEntry(entryId: entryId),
      onSaveGrade: (entryId, grade, notes, recitedRange) =>
          controller.completeQueueEntry(
        entryId: entryId,
        grade: grade,
        notes: notes,
        recitedRange: recitedRange,
      ),
      onFinishRound: controller.finishQueueRound,
      onCorrect: (entryId) {
        final entries = queueState.queue?.entries ?? const <QueueEntry>[];
        final matching = entries.where((entry) => entry.id == entryId);
        final entry = matching.isEmpty ? null : matching.first;
        if (entry != null) {
          _showGradeDialog(
            context,
            sessionId: sessionId,
            rtl: rtl,
            entryId: entry.id,
            initialGrade: entry.grade,
            initialNotes: entry.gradeNotes,
            title: rtl ? 'تصحيح التقييم' : 'Correct grade',
            onConfirm: (
                    {required entryId,
                    grade,
                    notes,
                    recitedRange,
                    required clearNotes}) =>
                controller.correctQueueGrade(
              entryId: entryId,
              grade: grade,
              notes: notes,
              clearNotes: clearNotes,
            ),
          );
        }
      },
      isAnsweringOptOut: queueState.isAnsweringOptOut,
      onAnswerOptOut: (entryId, approve) =>
          controller.answerQueueOptOut(entryId, approve: approve),
      onEditPolicy: () {
        final policy = queueState.queue?.policy;
        if (policy != null) {
          _showQueuePolicyDialog(
            context,
            sessionId: sessionId,
            rtl: rtl,
            policy: policy,
            onConfirm: (
                    {population,
                    unfinishedFinalization,
                    optOut,
                    gradeVisibility,
                    gradeCorrection}) =>
                controller.updateQueuePolicy(
              expectedVersion: policy.version,
              population: population,
              unfinishedFinalization: unfinishedFinalization,
              optOut: optOut,
              gradeVisibility: gradeVisibility,
              gradeCorrection: gradeCorrection,
            ),
          );
        }
      },
    );
  }
}

/// The turn, people, and chat views in one place. Chat stays built once it
/// has been shown, so a draft survives switching views (plan item 7).
class _RoomViews extends ConsumerWidget {
  const _RoomViews({
    required this.sessionId,
    required this.circleId,
    required this.turn,
  });

  final String sessionId;
  final String? circleId;
  final Widget turn;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = ref.watch(roomViewProvider(sessionId));
    final circleId = this.circleId;
    final showChat = views.view == RoomView.chat && circleId != null;
    final content = Stack(
      fit: StackFit.expand,
      children: [
        // Kept built while hidden, like the chat, so a grade being written
        // survives a look at People or Chat.
        _KeptView(shown: views.view == RoomView.turn, child: turn),
        if (views.view == RoomView.people) RoomPeopleView(sessionId: sessionId),
        if (circleId != null && views.chatShown)
          _KeptView(
            shown: showChat,
            child: RoomChatView(sessionId: sessionId, circleId: circleId),
          ),
      ],
    );
    if (circleId == null) return content;
    return RoomChatLink(
        sessionId: sessionId, circleId: circleId, child: content);
  }
}

/// A room view that keeps its state while hidden. Hidden, it gives up the
/// focus, so its text field cannot hold the keyboard open or bring it back
/// when a dialog closes.
class _KeptView extends StatelessWidget {
  const _KeptView({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) => Offstage(
        offstage: !shown,
        child: TickerMode(
          enabled: shown,
          child: ExcludeFocus(excluding: !shown, child: child),
        ),
      );
}

/// Tells screen readers that the room is live (FR-014). The header already
/// shows it.
class _StatusAnnouncement extends StatelessWidget {
  const _StatusAnnouncement({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        liveRegion: true,
        label: label,
        child: const SizedBox.shrink(),
      );
}

QueueManagerPanelStatus _queuePanelStatus(
  SessionRoomState room,
) {
  final queue = room.queueState;
  if (room.status == SessionRoomStatus.ended ||
      queue?.status == QueueControllerStatus.ended) {
    return QueueManagerPanelStatus.terminal;
  }
  // FR-019: no queue action while the connection is lost.
  if (queue?.queue != null &&
      (room.status == SessionRoomStatus.loading ||
          room.status == SessionRoomStatus.error)) {
    return QueueManagerPanelStatus.reconnecting;
  }
  return switch (queue?.status) {
    QueueControllerStatus.loading => QueueManagerPanelStatus.loading,
    QueueControllerStatus.idle => QueueManagerPanelStatus.empty,
    QueueControllerStatus.ready when queue?.queue == null =>
      QueueManagerPanelStatus.empty,
    QueueControllerStatus.ready => QueueManagerPanelStatus.ready,
    QueueControllerStatus.error => QueueManagerPanelStatus.recoverableError,
    QueueControllerStatus.ended => QueueManagerPanelStatus.terminal,
    null => QueueManagerPanelStatus.loading,
  };
}

QueueEntry? _myEntry(List<QueueEntry>? entries, String? currentUserId) {
  if (entries == null || currentUserId == null) return null;
  for (final entry in entries) {
    if (entry.studentId == currentUserId) return entry;
  }
  return null;
}

QueueStudentPanelStatus _queueStudentPanelStatus(SessionRoomState room) {
  final queue = room.queueState;
  if (room.status == SessionRoomStatus.ended ||
      queue?.status == QueueControllerStatus.ended) {
    return QueueStudentPanelStatus.terminal;
  }
  // FR-019: no queue action while the connection is lost.
  if (queue?.queue != null &&
      (room.status == SessionRoomStatus.loading ||
          room.status == SessionRoomStatus.error)) {
    return QueueStudentPanelStatus.reconnecting;
  }
  return switch (queue?.status) {
    QueueControllerStatus.loading => QueueStudentPanelStatus.loading,
    QueueControllerStatus.idle => QueueStudentPanelStatus.empty,
    QueueControllerStatus.ready when queue?.queue?.entries.isEmpty ?? true =>
      QueueStudentPanelStatus.empty,
    QueueControllerStatus.ready => QueueStudentPanelStatus.ready,
    QueueControllerStatus.error => QueueStudentPanelStatus.recoverableError,
    QueueControllerStatus.ended => QueueStudentPanelStatus.terminal,
    null => QueueStudentPanelStatus.loading,
  };
}

StudentOptOutStatus _studentOptOutStatus(QueueOptOutFeedback? feedback) {
  if (feedback == null) return StudentOptOutStatus.notRequested;
  return switch (feedback) {
    QueueOptOutFeedback.pending => StudentOptOutStatus.pending,
    QueueOptOutFeedback.declined => StudentOptOutStatus.declined,
    QueueOptOutFeedback.approved => StudentOptOutStatus.approved,
    QueueOptOutFeedback.autoApproved => StudentOptOutStatus.autoApproved,
  };
}

/// Round types from the StartRoundRequest contract; the server validates.
const _roundTypeValues = [
  'new_memorization',
  'revision',
  'old_revision',
  'test',
];

typedef _RoundDetailsAction = Future<void> Function({
  required String roundType,
  required RecitationRange range,
  required bool gradingRequired,
});

typedef _GradeAction = Future<void> Function({
  required String entryId,
  String? grade,
  String? notes,
  RecitationRange? recitedRange,
  required bool clearNotes,
});

typedef _PolicyAction = Future<void> Function({
  String? population,
  String? unfinishedFinalization,
  String? optOut,
  String? gradeVisibility,
  String? gradeCorrection,
});

Future<void> _showQueueReorderDialog(
  BuildContext context, {
  required String sessionId,
  required bool rtl,
  required List<QueuePreorderItem> preorder,
  required Future<void> Function(List<String>) onConfirm,
}) async {
  final order = List<QueuePreorderItem>.of(preorder)
    ..sort((a, b) => a.position.compareTo(b.position));
  final originalOrder = [for (final student in order) student.studentId];
  await showDialog<void>(
    context: context,
    routeSettings: RoomDialog.routeSettings,
    builder: (_) => StatefulBuilder(
      builder: (context, setDialogState) => RoomDialog(
        sessionId: sessionId,
        title: rtl ? SessionUiLabels.reorderQueue : 'Reorder queue',
        slivers: [
          SliverToBoxAdapter(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < order.length; index++)
                  ListTile(
                    title: Text(localizedPersonName(order[index].studentName,
                        rtl: rtl)),
                    leading: Text('${index + 1}'),
                    trailing: Wrap(
                      children: [
                        IconButton(
                          key: Key('queueMoveUp-${order[index].studentId}'),
                          tooltip: rtl
                              ? 'نقل ${localizedPersonName(order[index].studentName, rtl: rtl)} للأعلى إلى الموضع $index'
                              : 'Move ${localizedPersonName(order[index].studentName, rtl: rtl)} up to position $index',
                          onPressed: index == 0
                              ? null
                              : () => setDialogState(() {
                                    final item = order.removeAt(index);
                                    order.insert(index - 1, item);
                                  }),
                          icon: const Icon(Icons.arrow_upward),
                        ),
                        IconButton(
                          key: Key('queueMoveDown-${order[index].studentId}'),
                          tooltip: rtl
                              ? 'نقل ${localizedPersonName(order[index].studentName, rtl: rtl)} للأسفل إلى الموضع ${index + 2}'
                              : 'Move ${localizedPersonName(order[index].studentName, rtl: rtl)} down to position ${index + 2}',
                          onPressed: index == order.length - 1
                              ? null
                              : () => setDialogState(() {
                                    final item = order.removeAt(index);
                                    order.insert(index + 1, item);
                                  }),
                          icon: const Icon(Icons.arrow_downward),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          )
        ],
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
          ),
          FilledButton(
            onPressed: !order.asMap().entries.any((entry) =>
                    entry.value.studentId != originalOrder[entry.key])
                ? null
                : () {
                    Navigator.of(context).pop();
                    unawaited(onConfirm([
                      for (final item in order) item.studentId,
                    ]));
                  },
            child: Text(rtl ? 'حفظ' : 'Save'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _showQueuePolicyDialog(
  BuildContext context, {
  required String sessionId,
  required bool rtl,
  required QueuePolicy policy,
  required _PolicyAction onConfirm,
}) async {
  var population = policy.population;
  var finalization = policy.unfinishedFinalization;
  var optOut = policy.optOut;
  var visibility = policy.gradeVisibility;
  var correction = policy.gradeCorrection;
  await showDialog<void>(
    context: context,
    routeSettings: RoomDialog.routeSettings,
    builder: (_) => StatefulBuilder(
      builder: (context, setDialogState) {
        Widget choice(
          String field,
          String label,
          String value,
          List<String> values,
          ValueChanged<String> onChanged,
        ) =>
            DropdownButtonFormField<String>(
              key: Key('queuePolicy$field'),
              // A value this build does not list must not break the editor.
              initialValue: values.contains(value) ? value : null,
              hint: Text(rtl ? 'اختر' : 'Choose'),
              isExpanded: true,
              // Dense fields clip a wrapped choice to its first line.
              isDense: false,
              decoration: InputDecoration(labelText: label),
              items: [
                for (final option in values)
                  DropdownMenuItem(
                    value: option,
                    child: Text(_queuePolicyValueLabel(option, rtl)),
                  ),
              ],
              onChanged: (next) {
                if (next != null) setDialogState(() => onChanged(next));
              },
            );

        return RoomDialog(
          sessionId: sessionId,
          title: rtl ? SessionUiLabels.queuePolicy : 'Queue settings',
          slivers: [
            SliverToBoxAdapter(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  choice(
                      'Population',
                      rtl ? 'المشاركون' : 'Population',
                      population,
                      const ['present_at_activation', 'all_active_students'],
                      (value) => population = value),
                  choice(
                      'Finalization',
                      rtl ? 'إنهاء الجولة' : 'Unfinished turns',
                      finalization,
                      const ['mark_unfinished_skipped', 'preserve_last_state'],
                      (value) => finalization = value),
                  choice(
                      'OptOut',
                      rtl ? 'الاعتذار' : 'Opt-out',
                      optOut,
                      const ['approval_required', 'auto_approve'],
                      (value) => optOut = value),
                  choice(
                      'Visibility',
                      rtl
                          ? 'ظهور التقييم والملاحظات'
                          : 'Grade and note visibility',
                      visibility,
                      const ['managers_and_student', 'all_participants'],
                      (value) => visibility = value),
                  choice(
                      'Correction',
                      rtl ? 'تصحيح التقييم' : 'Grade correction',
                      correction,
                      const [
                        'audited_any_time',
                        'before_round_finalization',
                        'immutable'
                      ],
                      (value) => correction = value),
                ],
              ),
            )
          ],
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
            ),
            FilledButton(
              onPressed: population == policy.population &&
                      finalization == policy.unfinishedFinalization &&
                      optOut == policy.optOut &&
                      visibility == policy.gradeVisibility &&
                      correction == policy.gradeCorrection
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      unawaited(onConfirm(
                        population:
                            population == policy.population ? null : population,
                        unfinishedFinalization:
                            finalization == policy.unfinishedFinalization
                                ? null
                                : finalization,
                        optOut: optOut == policy.optOut ? null : optOut,
                        gradeVisibility: visibility == policy.gradeVisibility
                            ? null
                            : visibility,
                        gradeCorrection: correction == policy.gradeCorrection
                            ? null
                            : correction,
                      ));
                    },
              child: Text(rtl ? 'حفظ' : 'Save'),
            ),
          ],
        );
      },
    ),
  );
}

String _queuePolicyValueLabel(String value, bool rtl) => switch (value) {
      'present_at_activation' =>
        rtl ? 'الحاضرون عند البدء' : 'Present at activation',
      'all_active_students' =>
        rtl ? 'كل الطلاب النشطين' : 'All active students',
      'mark_unfinished_skipped' =>
        rtl ? 'تخطي غير المكتمل' : 'Skip unfinished turns',
      'preserve_last_state' =>
        rtl ? 'الإبقاء على الحالة' : 'Preserve last state',
      'approval_required' => rtl ? 'موافقة مطلوبة' : 'Approval required',
      'auto_approve' => rtl ? 'موافقة تلقائية' : 'Auto approve',
      'managers_and_student' => rtl
          ? 'المعلم والمشرف والطالب صاحب التقييم'
          : 'Teachers, supervisors and the graded student',
      'all_participants' => rtl ? 'جميع المشاركين' : 'All participants',
      'audited_any_time' => rtl ? 'في أي وقت مع تسجيل' : 'Audited any time',
      'before_round_finalization' =>
        rtl ? 'قبل إنهاء الجولة' : 'Before round finalization',
      'immutable' => rtl ? 'غير قابل للتعديل' : 'Immutable',
      _ => unknownValueLabel(rtl),
    };

Future<void> _showGradeDialog(
  BuildContext context, {
  required String sessionId,
  required bool rtl,
  required String? entryId,
  required String title,
  String? initialGrade,
  String? initialNotes,
  RecitationRange? assignedRange,
  required _GradeAction onConfirm,
}) async {
  if (entryId == null) return;
  await showDialog<void>(
    context: context,
    routeSettings: RoomDialog.routeSettings,
    builder: (_) => _GradeDialog(
      sessionId: sessionId,
      rtl: rtl,
      entryId: entryId,
      title: title,
      initialGrade: initialGrade,
      initialNotes: initialNotes,
      assignedRange: assignedRange,
      onConfirm: onConfirm,
    ),
  );
}

/// Records a completed turn, or corrects its grade.
class _GradeDialog extends StatefulWidget {
  const _GradeDialog({
    required this.sessionId,
    required this.rtl,
    required this.entryId,
    required this.title,
    required this.initialGrade,
    required this.initialNotes,
    required this.assignedRange,
    required this.onConfirm,
  });

  final String sessionId;
  final bool rtl;
  final String entryId;
  final String title;
  final String? initialGrade;
  final String? initialNotes;

  /// The round's range when completing a turn; null when correcting a grade.
  final RecitationRange? assignedRange;
  final _GradeAction onConfirm;

  @override
  State<_GradeDialog> createState() => _GradeDialogState();
}

class _GradeDialogState extends State<_GradeDialog> {
  late final _notes = TextEditingController(text: widget.initialNotes);
  late String? _grade = widget.initialGrade;
  late RecitationRange? _recited = widget.assignedRange;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.of(context).pop();
    widget.onConfirm(
      entryId: widget.entryId,
      grade: _grade,
      notes: _notes.text,
      recitedRange: _recited == widget.assignedRange ? null : _recited,
      clearNotes: widget.initialGrade != null && _notes.text.isEmpty,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rtl = widget.rtl;
    final assignedRange = widget.assignedRange;
    return RoomDialog(
      sessionId: widget.sessionId,
      title: widget.title,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (assignedRange != null) ...[
                RecitedRangeEditor(
                  assignedRange: assignedRange,
                  onChanged: (range) => setState(() => _recited = range),
                ),
                const SizedBox(height: 8),
              ],
              Text(rtl ? 'اختر التقييم' : 'Select grade',
                  style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              GradeChoices(
                selected: _grade,
                onSelected: (grade) => setState(() => _grade = grade),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _notes,
                maxLength: 500,
                maxLines: 3,
                decoration: InputDecoration(
                  labelText: rtl ? 'ملاحظات' : 'Notes',
                ),
              ),
            ],
          ),
        ),
      ],
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(rtl ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: assignedRange != null && _recited == null ? null : _save,
          child: Text(rtl ? 'حفظ' : 'Save'),
        ),
      ],
    );
  }
}

Future<void> _showRoundDetailsDialog(
  BuildContext context, {
  required String sessionId,
  required bool rtl,
  required String title,
  required String? circleId,
  required QueueState? queue,
  required _RoundDetailsAction onConfirm,
}) =>
    showDialog<void>(
      context: context,
      routeSettings: RoomDialog.routeSettings,
      builder: (_) => _RoundDetailsDialog(
        sessionId: sessionId,
        rtl: rtl,
        title: title,
        circleId: circleId,
        queue: queue,
        onConfirm: onConfirm,
      ),
    );

/// Collects the StartRoundRequest fields. Defaults stay contract-valid.
class _RoundDetailsDialog extends ConsumerStatefulWidget {
  const _RoundDetailsDialog({
    required this.sessionId,
    required this.rtl,
    required this.title,
    required this.circleId,
    required this.queue,
    required this.onConfirm,
  });

  final String sessionId;
  final bool rtl;
  final String title;
  final String? circleId;

  /// The round shown in the room, with the one that waits behind it.
  final QueueState? queue;
  final _RoundDetailsAction onConfirm;

  @override
  ConsumerState<_RoundDetailsDialog> createState() =>
      _RoundDetailsDialogState();
}

class _RoundDetailsDialogState extends ConsumerState<_RoundDetailsDialog> {
  /// Null until the teacher changes the range the form opened at.
  RecitationRange? _chosen;
  String _roundType = 'revision';
  bool _gradingRequired = false;

  /// A round has many students who each stopped somewhere else, so its picker
  /// goes on from the circle's last round of the same kind: the latest in this
  /// room, otherwise the one in the latest sessions.
  RecitationRange _opening() {
    final shown = widget.queue;
    final waiting = shown?.nextPrepared;
    final last = switch (_roundType) {
      final type when type == waiting?.roundType => waiting!.range,
      final type when type == shown?.roundType => shown!.range,
      final type => switch (widget.circleId) {
          null => null,
          final circleId => lastRoundRange(
              ref.watch(recentTurnsProvider(circleId)).valueOrNull ?? const [],
              type),
        },
    };
    if (last == null) return firstRange;
    final divisions = ref.watch(quranDivisionsProvider).pages.lastOrNull;
    return rangeAfter(last, divisions) ?? firstRange;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = widget.rtl;
    final range = _chosen ?? _opening();
    return RoomDialog(
      sessionId: widget.sessionId,
      title: widget.title,
      slivers: [
        SliverToBoxAdapter(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              FloatingMenuField(
                key: const Key('roundType'),
                label: rtl ? SessionUiLabels.roundType : 'Round type',
                value: SessionUiLabels.roundTypeLabel(_roundType, rtl),
                itemCount: _roundTypeValues.length,
                selectedIndex: _roundTypeValues.indexOf(_roundType),
                choiceAt: (index) => (
                  title: SessionUiLabels.roundTypeLabel(
                      _roundTypeValues[index], rtl),
                  detail: null,
                ),
                onSelected: (index) =>
                    setState(() => _roundType = _roundTypeValues[index]),
              ),
              const SizedBox(height: 12),
              RecitationRangeFields(
                initialRange: range,
                isAssigning: true,
                onChanged: (range) => setState(() => _chosen = range),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _gradingRequired,
                onChanged: (value) => setState(() => _gradingRequired = value),
                title: Text(
                    rtl ? SessionUiLabels.gradingRequired : 'Grading required'),
              ),
            ],
          ),
        )
      ],
      actions: [
        _DialogAction(
          label: rtl ? SessionUiLabels.cancel : 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        _DialogAction(
          label: rtl ? SessionUiLabels.confirm : 'Confirm',
          filled: true,
          onPressed: () {
            Navigator.of(context).pop();
            widget.onConfirm(
              roundType: _roundType,
              range: range,
              gradingRequired: _gradingRequired,
            );
          },
        ),
      ],
    );
  }
}

Future<void> _showMoveEntryDialog(
  BuildContext context, {
  required String sessionId,
  required bool rtl,
  required List<QueueEntry> entries,
  required Future<void> Function(String entryId, int newPosition) onConfirm,
}) =>
    showDialog<void>(
      context: context,
      routeSettings: RoomDialog.routeSettings,
      builder: (_) => _MoveEntryDialog(
        sessionId: sessionId,
        rtl: rtl,
        entries: entries,
        onConfirm: onConfirm,
      ),
    );

class _MoveEntryDialog extends StatefulWidget {
  const _MoveEntryDialog({
    required this.sessionId,
    required this.rtl,
    required this.entries,
    required this.onConfirm,
  });

  final String sessionId;
  final bool rtl;
  final List<QueueEntry> entries;
  final Future<void> Function(String entryId, int newPosition) onConfirm;

  @override
  State<_MoveEntryDialog> createState() => _MoveEntryDialogState();
}

class _MoveEntryDialogState extends State<_MoveEntryDialog> {
  final _positionController = TextEditingController();
  String? _entryId;

  @override
  void initState() {
    super.initState();
    final entries = _waitingEntries;
    if (entries.isNotEmpty) {
      _entryId = entries.first.id;
      _positionController.text = entries.first.position.toString();
    }
  }

  @override
  void dispose() {
    _positionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = widget.rtl;
    final entries = _waitingEntries;
    final entryId = _entryId;
    final position = int.tryParse(_positionController.text);
    final canConfirm = entryId != null &&
        position != null &&
        position >= 1 &&
        position <= widget.entries.length;
    return RoomDialog(
      sessionId: widget.sessionId,
      title: rtl ? SessionUiLabels.moveStudent : 'Move student',
      slivers: [
        SliverToBoxAdapter(
            child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            MergeSemantics(
              child: Semantics(
                label: rtl ? SessionUiLabels.student : 'Student',
                child: DropdownButton<String>(
                  value: entryId,
                  isExpanded: true,
                  items: [
                    for (final entry in entries)
                      DropdownMenuItem(
                        value: entry.id,
                        child: PersonNameText(entry.studentName),
                      ),
                  ],
                  onChanged: entries.isEmpty
                      ? null
                      : (value) => setState(() => _entryId = value),
                ),
              ),
            ),
            LabeledNumberField(
              label: rtl ? SessionUiLabels.newPosition : 'New position',
              controller: _positionController,
              onChanged: (_) => setState(() {}),
            ),
          ],
        ))
      ],
      actions: [
        _DialogAction(
          label: rtl ? SessionUiLabels.cancel : 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        _DialogAction(
          label: rtl ? SessionUiLabels.confirm : 'Confirm',
          filled: true,
          onPressed: canConfirm
              ? () {
                  Navigator.of(context).pop();
                  widget.onConfirm(entryId, position);
                }
              : null,
        ),
      ],
    );
  }

  List<QueueEntry> get _waitingEntries => widget.entries
      .where((entry) => entry.status == 'waiting')
      .toList(growable: false);
}

class _DialogAction extends StatelessWidget {
  const _DialogAction({
    required this.label,
    this.onPressed,
    this.filled = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool filled;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        child: filled
            ? FilledButton(
                onPressed: onPressed,
                child: Text(label),
              )
            : OutlinedButton(
                onPressed: onPressed,
                child: Text(label),
              ),
      );
}
