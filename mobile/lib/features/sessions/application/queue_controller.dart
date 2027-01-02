import 'dart:async';
import 'dart:math';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_protocol_constants.dart';

enum QueueControllerStatus { idle, loading, ready, error, ended }

enum QueueOptOutFeedback { pending, declined, approved, autoApproved }

/// A turn that was just completed on this phone. The student's next assignment
/// is offered for it (F-021).
typedef CompletedTurn = ({
  String studentId,
  String? studentName,
  String roundType,
  String? grade,
});

class QueueControllerState {
  const QueueControllerState({
    this.status = QueueControllerStatus.idle,
    this.queue,
    this.errorMessage,
    this.actionErrorMessage,
    this.isManager = false,
    this.optOutFeedback,
    this.preparedRoundNumber,
    this.isAnsweringOptOut = false,
    this.gradingEntryId,
    this.completedTurn,
    this.isAssignmentSaved = false,
  });

  final QueueControllerStatus status;
  final QueueState? queue;
  final String? errorMessage;
  final String? actionErrorMessage;
  final bool isManager;
  final QueueOptOutFeedback? optOutFeedback;

  /// The last round prepared to start after the displayed one.
  final int? preparedRoundNumber;

  /// A manager's answer to an opt-out request is being saved.
  final bool isAnsweringOptOut;

  /// The reciting turn whose grade the teacher opened in place.
  final String? gradingEntryId;

  /// The turn whose student's next assignment is offered now.
  final CompletedTurn? completedTurn;

  /// Whether that offer ended with a saved assignment, until the turn changes.
  final bool isAssignmentSaved;

  QueueControllerState copyWith({
    QueueControllerStatus? status,
    QueueState? queue,
    String? errorMessage,
    bool clearError = false,
    String? actionErrorMessage,
    bool clearActionError = false,
    bool? isManager,
    QueueOptOutFeedback? optOutFeedback,
    bool clearOptOutFeedback = false,
    int? preparedRoundNumber,
    bool clearPreparedRound = false,
    bool? isAnsweringOptOut,
    String? gradingEntryId,
    bool clearGrading = false,
    CompletedTurn? completedTurn,
    bool clearCompletedTurn = false,
    bool? isAssignmentSaved,
  }) =>
      QueueControllerState(
        status: status ?? this.status,
        queue: queue ?? this.queue,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        actionErrorMessage: clearActionError
            ? null
            : (actionErrorMessage ?? this.actionErrorMessage),
        isManager: isManager ?? this.isManager,
        optOutFeedback: clearOptOutFeedback
            ? null
            : (optOutFeedback ?? this.optOutFeedback),
        preparedRoundNumber: clearPreparedRound
            ? null
            : (preparedRoundNumber ?? this.preparedRoundNumber),
        isAnsweringOptOut: isAnsweringOptOut ?? this.isAnsweringOptOut,
        gradingEntryId:
            clearGrading ? null : (gradingEntryId ?? this.gradingEntryId),
        completedTurn:
            clearCompletedTurn ? null : (completedTurn ?? this.completedTurn),
        isAssignmentSaved: isAssignmentSaved ?? this.isAssignmentSaved,
      );
}

typedef QueueCredentials = Future<({String token, String sessionId})>
    Function();

class QueueController extends StateNotifier<QueueControllerState> {
  QueueController(
    this._api,
    this._credentials, {
    required RealtimeSessionClient realtime,
    bool isManager = false,
  })  : _realtime = realtime,
        super(QueueControllerState(isManager: isManager));

  final QueueApiClient _api;
  final QueueCredentials _credentials;
  final RealtimeSessionClient _realtime;
  final Set<String> _eventIds = {};
  StreamSubscription<RealtimeSessionEvent>? _subscription;
  String? _liveSessionId;

  /// The entry that the opt-out feedback is about.
  String? _optOutEntryId;
  int _refreshGeneration = 0;

  /// The key of a finish that may be retried: the same round at the same
  /// version reuses it, so a retry has one effect (FR-014).
  ({String roundId, int version, String key})? _finish;

  void setManager(bool isManager) {
    state = state.copyWith(isManager: isManager);
  }

  Future<void> connect(String liveSessionId,
      {bool listenRealtime = true}) async {
    await _subscription?.cancel();
    _subscription = null;
    _liveSessionId = liveSessionId;
    _optOutEntryId = null;
    _eventIds.clear();
    state = state.copyWith(
      status: QueueControllerStatus.loading,
      clearError: true,
      clearActionError: true,
      clearOptOutFeedback: true,
      clearPreparedRound: true,
    );
    await _refresh();
    if (!listenRealtime || _liveSessionId != liveSessionId) return;

    try {
      final credentials = await _credentials();
      _subscription = _realtime
          .sessionEvents(
            liveSessionId,
            token: credentials.token,
            backendSessionId: credentials.sessionId,
          )
          .listen(handleRealtimeEvent);
    } catch (error) {
      state = state.copyWith(
        status: QueueControllerStatus.error,
        errorMessage: error.toString(),
      );
    }
  }

  Future<void> leave() async {
    await _subscription?.cancel();
    _subscription = null;
    _liveSessionId = null;
    _optOutEntryId = null;
    _eventIds.clear();
    state = QueueControllerState(
      isManager: state.isManager,
      optOutFeedback: null,
    );
  }

  Future<void> end() async {
    state = state.copyWith(status: QueueControllerStatus.ended);
    await _subscription?.cancel();
    _subscription = null;
  }

  void handleRealtimeEvent(RealtimeSessionEvent event) {
    if (event is SessionEndedEvent) {
      unawaited(end());
      return;
    }
    if (state.status == QueueControllerStatus.ended) return;
    if (event is! QueueRealtimeEvent || !_eventIds.add(event.eventId)) return;

    final current = state.queue;
    if (event
        case QueueChangeEvent(type: SessionRealtimeTypes.queueRoundPrepared)) {
      // Its version is the prepared round's; read what teachers now see.
      unawaited(_refresh());
      return;
    }
    if (event case QueueStateEvent()) {
      if (current != null && event.queue.roundId != current.roundId) {
        // A prepared round, or an older one, never replaces the round shown.
        if (event.queue.roundNumber < current.roundNumber) return;
        if (event.queue.lifecycle == 'prepared' &&
            current.lifecycle == 'active') {
          unawaited(_refresh());
          return;
        }
      }
      if (current != null && event.queue.roundId == current.roundId) {
        // Opt-out requests do not raise the version.
        if (event.queue.version < current.version) return;
        if (event.queue.version > current.version + 1) {
          unawaited(_refresh());
          return;
        }
      }
      state = _showing(event.queue);
      return;
    }
    if (event is QueuePolicyChangedEvent || event is QueueVersionGapEvent) {
      unawaited(_refresh());
      return;
    }
    if (event.version == null ||
        (current != null && event.version! < current.version)) {
      return;
    }
    unawaited(_refresh());
  }

  Future<void> prepareRound({
    required String roundType,
    required RecitationRange range,
    required bool gradingRequired,
    List<String>? studentOrder,
  }) =>
      _runCommand((credentials) => _addRound(
          credentials,
          () => _api.prepareRound(
                token: credentials.token,
                sessionId: credentials.sessionId,
                liveSessionId: _liveSessionId!,
                roundType: roundType,
                range: range,
                gradingRequired: gradingRequired,
                studentOrder: studentOrder,
              )));

  Future<void> advance() => _runManager((credentials, queue) => _api.advance(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: _liveSessionId!,
        expectedVersion: queue.version,
      ));

  Future<void> requestOptOut() async {
    final queue = state.queue;
    if (state.isManager || queue == null || _liveSessionId == null) return;
    try {
      final credentials = await _credentials();
      final result = await _api.optOut(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: _liveSessionId!,
        idempotencyKey: _newIdempotencyKey(),
      );
      final feedback = _feedback(result.request.status, queue.policy.optOut);
      _optOutEntryId = result.entry.id;
      state = state.copyWith(
        optOutFeedback: feedback,
        clearActionError: true,
      );
      await _refresh();
    } catch (error) {
      state = state.copyWith(actionErrorMessage: error.toString());
    }
  }

  /// Accepts a student's opt-out, or keeps the turn.
  Future<void> answerOptOut(String entryId, {required bool approve}) async {
    if (state.isAnsweringOptOut) return;
    state = state.copyWith(isAnsweringOptOut: true);
    await _runManager((credentials, queue) async {
      final entry = _entry(queue, entryId);
      final request = entry.optOutRequest;
      if (request == null) throw StateError('Opt-out request is unavailable');
      await _api.decideOptOut(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: _liveSessionId!,
        requestId: request.id,
        decision: approve ? 'approved' : 'declined',
        expectedEntryVersion: entry.version,
      );
      return _queue(credentials);
    });
    if (mounted) state = state.copyWith(isAnsweringOptOut: false);
  }

  /// Orders a prepared round. [roundId] names the round waiting behind the
  /// running one, whose own [expectedVersion] is then required.
  Future<void> reorder(List<String> orderedIds,
          {int? expectedVersion, String? roundId}) =>
      _runManager((credentials, queue) async {
        final ordered = await _api.reorder(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: _liveSessionId!,
          orderedIds: orderedIds,
          expectedVersion: expectedVersion ?? queue.version,
          roundId: roundId,
        );
        // The answer is the prepared round; the running one stays shown.
        return roundId == null ? ordered : _queue(credentials);
      });

  Future<void> moveEntry(String entryId, int newPosition) =>
      _runManager((credentials, queue) => _api.moveEntry(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!,
            entryId: entryId,
            newPosition: newPosition,
            expectedVersion: queue.version,
          ));

  Future<void> startEntry(String entryId) =>
      _updateEntryStatus(entryId, 'reciting');

  Future<void> skipEntry(String entryId) =>
      _updateEntryStatus(entryId, 'skipped');

  Future<void> completeQueueEntry(
    String entryId, {
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
  }) async {
    final liveSessionId = _liveSessionId;
    CompletedTurn? completed;
    await _runManager((credentials, queue) async {
      final entry = _entry(queue, entryId);
      final updated = await _api.completeEntry(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: liveSessionId!,
        entryId: entryId,
        expectedEntryVersion: entry.version,
        grade: grade,
        notes: notes,
        recitedRange: recitedRange,
        idempotencyKey: _newIdempotencyKey(),
      );
      if (entry.studentId case final studentId?) {
        completed = (
          studentId: studentId,
          studentName: entry.studentName,
          roundType: queue.roundType,
          grade: grade,
        );
      }
      return updated;
    });
    // Nobody is asked after leaving the room.
    if (completed == null || !mounted || _liveSessionId != liveSessionId) {
      return;
    }
    state = state.copyWith(completedTurn: completed);
  }

  /// Ends the offer to set the next assignment. [isSaved] says so in the room.
  void closeCompletedTurn({bool isSaved = false}) {
    state =
        state.copyWith(clearCompletedTurn: true, isAssignmentSaved: isSaved);
  }

  Future<void> completeEntry({
    required String entryId,
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
  }) =>
      completeQueueEntry(entryId,
          grade: grade, notes: notes, recitedRange: recitedRange);

  Future<void> correctQueueEntry(
    String entryId, {
    String? grade,
    String? notes,
    bool clearNotes = false,
  }) async {
    final queue = state.queue;
    if (!state.isManager || queue == null || _liveSessionId == null) return;
    try {
      final credentials = await _credentials();
      await _api.correctEntry(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: _liveSessionId!,
        entryId: entryId,
        expectedEntryVersion: _entry(queue, entryId).version,
        grade: grade,
        notes: clearNotes ? null : notes,
        includeNotes: clearNotes || notes != null,
        idempotencyKey: _newIdempotencyKey(),
      );
      await _refresh();
      state = state.copyWith(clearActionError: true);
    } catch (error) {
      state = state.copyWith(actionErrorMessage: error.toString());
    }
  }

  Future<void> correctGrade({
    required String entryId,
    String? grade,
    String? notes,
    bool clearNotes = false,
  }) =>
      correctQueueEntry(
        entryId,
        grade: grade,
        notes: notes,
        clearNotes: clearNotes,
      );

  /// Finishes the round shown, at the version shown. The server starts the
  /// lowest prepared round in the same step, or creates none.
  Future<void> finishRound() => _runManager((credentials, queue) async {
        final pending = _finish;
        final finish = pending != null &&
                pending.roundId == queue.roundId &&
                pending.version == queue.version
            ? pending
            : (
                roundId: queue.roundId,
                version: queue.version,
                key: _newIdempotencyKey()
              );
        _finish = finish;
        try {
          final current = await _api.finishRound(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!,
            roundId: finish.roundId,
            expectedVersion: finish.version,
            idempotencyKey: finish.key,
          );
          _finish = null;
          return current;
        } on QueueApiException catch (error) {
          // The server answered; a new attempt is a new command. Without an
          // answer the finish may have run, so a retry keeps its key.
          if (error.statusCode != null) _finish = null;
          rethrow;
        }
      });

  /// Opens the grade of the reciting turn in place, after its recitation.
  void beginGrading(String entryId) {
    state = state.copyWith(gradingEntryId: entryId);
  }

  /// Back from grading, without finishing the turn.
  void cancelGrading() {
    state = state.copyWith(clearGrading: true);
  }

  Future<void> updatePolicy({
    int? expectedVersion,
    String? population,
    String? unfinishedFinalization,
    String? optOut,
    String? gradeVisibility,
    String? gradeCorrection,
  }) =>
      _runManager((credentials, queue) async {
        await _api.updatePolicy(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: _liveSessionId!,
          expectedVersion: expectedVersion ?? queue.policy.version,
          population: population,
          unfinishedFinalization: unfinishedFinalization,
          optOut: optOut,
          gradeVisibility: gradeVisibility,
          gradeCorrection: gradeCorrection,
        );
        return _queue(credentials);
      });

  Future<void> _updateEntryStatus(String entryId, String status) =>
      _runManager((credentials, queue) {
        final entry = _entry(queue, entryId);
        return _api.updateEntryStatus(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: _liveSessionId!,
          entryId: entryId,
          status: status,
          expectedEntryVersion: entry.version,
        );
      });

  QueueEntry _entry(QueueState queue, String entryId) {
    for (final entry in queue.entries) {
      if (entry.id == entryId) return entry;
    }
    throw StateError('Queue entry is unavailable');
  }

  Future<void> _runManager(
    Future<QueueState> Function(
      ({String token, String sessionId}) credentials,
      QueueState queue,
    ) mutation,
  ) async {
    final queue = state.queue;
    if (queue == null) return;
    await _runCommand((credentials) => mutation(credentials, queue));
  }

  /// Runs a manager command that needs no loaded round, such as preparing the
  /// first one.
  Future<void> _runCommand(
    Future<QueueState> Function(({String token, String sessionId}) credentials)
        mutation,
  ) async {
    if (!state.isManager || _liveSessionId == null) return;
    try {
      final updated = await mutation(await _credentials());
      state = _showing(updated).copyWith(clearActionError: true);
    } catch (error) {
      if (error is QueueApiException && error.statusCode == 409) {
        await _refresh();
      }
      state = state.copyWith(actionErrorMessage: error.toString());
    }
  }

  Future<void> _refresh() async {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null) return;
    final generation = ++_refreshGeneration;
    try {
      final queue = await _queue(await _credentials());
      if (_liveSessionId != liveSessionId || generation != _refreshGeneration) {
        return;
      }
      state = _showing(queue);
    } catch (error) {
      if (_liveSessionId != liveSessionId || generation != _refreshGeneration) {
        return;
      }
      if (state.queue == null &&
          error is QueueApiException &&
          error.statusCode == 404) {
        // The session has no round yet.
        state = state.copyWith(
            status: QueueControllerStatus.ready, clearError: true);
        return;
      }
      state = state.copyWith(
        status: QueueControllerStatus.error,
        errorMessage: error.toString(),
      );
    }
  }

  /// Adds a round and returns the one to display. The added round may wait
  /// behind another, and only the server knows which round is current.
  Future<QueueState> _addRound(
    ({String token, String sessionId}) credentials,
    Future<QueueState> Function() add,
  ) async {
    final added = await add();
    if (added.lifecycle != 'prepared') return added;
    QueueState displayed;
    try {
      displayed = await _queue(credentials);
    } catch (_) {
      // The round was added; repeating the command would add another.
      displayed = state.queue ?? added;
    }
    if (displayed.roundId != added.roundId) {
      state =
          _showing(displayed).copyWith(preparedRoundNumber: added.roundNumber);
    }
    return displayed;
  }

  /// The state that displays [queue]. What was said about another round or
  /// another round's entry does not carry over to it.
  QueueControllerState _showing(QueueState queue) {
    final asked = queue.entries.where((entry) => entry.id == _optOutEntryId);
    final isApproved = state.optOutFeedback == QueueOptOutFeedback.pending &&
        asked.any((entry) => entry.status == 'opted_out');
    final own = state.isManager
        ? const <QueueEntry>[]
        : queue.entries.where((entry) => entry.optOutRequest != null);
    if (own.isNotEmpty) _optOutEntryId = own.first.id;
    final grading = state.gradingEntryId;
    final stillReciting = grading != null &&
        queue.entries.any((e) => e.id == grading && e.status == 'reciting');
    return state.copyWith(
      status: QueueControllerStatus.ready,
      queue: queue,
      clearGrading: !stillReciting,
      isAssignmentSaved: state.isAssignmentSaved &&
          queue.roundId == state.queue?.roundId &&
          queue.selectedEntryId == state.queue?.selectedEntryId,
      optOutFeedback: own.isNotEmpty
          ? _feedback(own.first.optOutRequest!.status, queue.policy.optOut)
          : (isApproved ? QueueOptOutFeedback.approved : null),
      clearOptOutFeedback: asked.isEmpty,
      clearPreparedRound: queue.roundId != state.queue?.roundId,
      clearError: true,
    );
  }

  Future<QueueState> _queue(
    ({String token, String sessionId}) credentials,
  ) =>
      _api.getQueue(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: _liveSessionId!,
      );

  /// Null for a status that this version does not know.
  static QueueOptOutFeedback? _feedback(
    String requestStatus,
    String optOutPolicy,
  ) =>
      switch (requestStatus) {
        'pending' => QueueOptOutFeedback.pending,
        'declined' => QueueOptOutFeedback.declined,
        'approved' when optOutPolicy == 'auto_approve' =>
          QueueOptOutFeedback.autoApproved,
        'approved' => QueueOptOutFeedback.approved,
        _ => null,
      };

  static String _newIdempotencyKey() {
    final bytes = List<int>.generate(16, (_) => Random.secure().nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
  }

  @override
  void dispose() {
    _subscription?.cancel();
    super.dispose();
  }
}

final queueControllerProvider =
    StateNotifierProvider.family<QueueController, QueueControllerState, String>(
        (ref, _) {
  final auth = ref.watch(authControllerProvider);
  return QueueController(
    ref.watch(queueApiClientProvider),
    () async {
      final sessionId = auth.sessionId;
      final token = await ref.read(identityProvider).token();
      if (token == null ||
          token.isEmpty ||
          sessionId == null ||
          sessionId.isEmpty) {
        throw StateError('User not authenticated');
      }
      return (token: token, sessionId: sessionId);
    },
    realtime: ref.watch(realtimeSessionClientProvider),
  );
});
