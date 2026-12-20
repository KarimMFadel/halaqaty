import 'package:dio/dio.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_reason.dart';

/// Why an excuse or a decision was not saved.
enum ExcuseFailure {
  /// No answer: it may or may not be saved.
  network,

  /// The person may not do this, or the circle is archived.
  forbidden,

  /// The session or the request is gone.
  missing,

  /// Someone changed the request first. The new version is loaded.
  conflict,

  /// Refused although nothing changed, such as in an archived circle.
  closed,

  /// The server refused the text.
  invalid,

  /// Too many requests.
  rateLimited,

  unknown,
}

ExcuseFailure excuseFailureOf(Object error) => switch (error) {
      DioException(response: null) => ExcuseFailure.network,
      DioException(response: Response(:final statusCode)) => switch (
            statusCode) {
          403 => ExcuseFailure.forbidden,
          404 => ExcuseFailure.missing,
          409 => ExcuseFailure.conflict,
          422 => ExcuseFailure.invalid,
          429 => ExcuseFailure.rateLimited,
          _ => ExcuseFailure.unknown,
        },
      FirebaseException(code: 'network-request-failed') =>
        ExcuseFailure.network,
      _ => ExcuseFailure.unknown,
    };

/// The request a screen has loaded, which its writes replace.
abstract interface class LoadedExcuse {
  ExcuseRequest? get current;

  void replace(ExcuseRequest request);

  /// Loads the request again. Returns false when that failed.
  Future<bool> refresh();
}

/// Says whether a refused write lost to another change. [before] is the version
/// that was sent.
Future<ExcuseFailure> _explainConflict(LoadedExcuse loaded, int? before) async {
  final isFresh = await loaded.refresh();
  return isFresh && loaded.current?.version == before
      ? ExcuseFailure.closed
      : ExcuseFailure.conflict;
}

/// The student's text, from typing to sending.
class ExcuseFormState {
  const ExcuseFormState({
    this.isEditing = false,
    this.text = '',
    this.isSending = false,
    this.failure,
  });

  /// Whether the form is open over an existing request.
  final bool isEditing;
  final String text;
  final bool isSending;

  /// Why the latest attempt failed. The text stays.
  final ExcuseFailure? failure;
}

/// Sends the student's reason once per tap. Nothing is queued or stored on the
/// device: after a failure the text stays in the open form.
class ExcuseFormController extends StateNotifier<ExcuseFormState> {
  ExcuseFormController(this._loaded, this._send)
      : super(const ExcuseFormState());

  final LoadedExcuse _loaded;

  /// Submits a first reason when there is no request yet, or edits it.
  final Future<ExcuseRequest> Function(ExcuseRequest? request, String reason)
      _send;

  /// Opens the form with the pending reason, or empty after a rejection.
  void open() {
    final request = _loaded.current;
    state = ExcuseFormState(
      isEditing: true,
      text:
          request?.status == ExcuseStatus.pending ? request?.reason ?? '' : '',
    );
  }

  void write(String text) =>
      state = ExcuseFormState(isEditing: state.isEditing, text: text);

  void cancel() => state = const ExcuseFormState();

  Future<void> send() async {
    final ExcuseFormState(:text, :isEditing, :isSending) = state;
    if (isSending || !isValidExcuseReason(text)) return;
    final reason = trimExcuseReason(text);
    final request = _loaded.current;
    state = ExcuseFormState(isEditing: isEditing, text: text, isSending: true);
    try {
      final saved = await _send(request, reason);
      if (mounted) _finish(saved);
    } catch (error) {
      if (!mounted) return;
      var failure = excuseFailureOf(error);
      if (failure == ExcuseFailure.conflict) {
        failure = await _explainConflict(_loaded, request?.version);
        if (!mounted) return;
        if (_loaded.current case final current? when _holds(current, reason)) {
          _finish(current);
          return;
        }
      }
      state = ExcuseFormState(
        isEditing: _loaded.current != null,
        text: text,
        failure: failure,
      );
    }
  }

  /// Whether an earlier attempt without an answer had already saved [reason].
  static bool _holds(ExcuseRequest request, String reason) =>
      request.status == ExcuseStatus.pending && request.reason == reason;

  void _finish(ExcuseRequest saved) {
    _loaded.replace(saved);
    state = const ExcuseFormState();
  }
}

/// A reviewer's choice, from tapping to the recorded decision.
class ExcuseReviewState {
  const ExcuseReviewState({
    this.isChanging = false,
    this.sending,
    this.failure,
    this.recorded,
  });

  /// Whether the choices show again after a decision.
  final bool isChanging;

  /// The decision on its way to the server.
  final ExcuseStatus? sending;
  final ExcuseFailure? failure;

  /// The decision just recorded. Null when it was already in effect.
  final ExcuseStatus? recorded;
}

/// Records one decision per tap on the version the reviewer read.
class ExcuseReviewController extends StateNotifier<ExcuseReviewState> {
  ExcuseReviewController(this._loaded, this._send)
      : super(const ExcuseReviewState());

  final LoadedExcuse _loaded;
  final Future<ExcuseRequest> Function(
      ExcuseRequest request, ExcuseStatus decision) _send;

  void change() => state = const ExcuseReviewState(isChanging: true);

  void cancel() => state = const ExcuseReviewState();

  Future<void> decide(ExcuseStatus decision) async {
    final request = _loaded.current;
    final isChanging = state.isChanging;
    if (request == null || state.sending != null) return;
    state = ExcuseReviewState(isChanging: isChanging, sending: decision);
    try {
      final decided = await _send(request, decision);
      if (!mounted) return;
      _loaded.replace(decided);
      state = ExcuseReviewState(
          recorded: decided.version == request.version ? null : decision);
    } catch (error) {
      if (!mounted) return;
      var failure = excuseFailureOf(error);
      if (failure == ExcuseFailure.conflict) {
        failure = await _explainConflict(_loaded, request.version);
      } else if (failure == ExcuseFailure.missing) {
        // Lost access hides the reason too.
        await _loaded.refresh();
      }
      if (!mounted) return;
      state = ExcuseReviewState(
        // After someone else's decision, the reviewer reads it first.
        isChanging: isChanging && failure != ExcuseFailure.conflict,
        failure: failure,
      );
    }
  }
}

/// The student's requests for the sessions on screen, without their reasons.
///
/// A missing key is a session not looked up yet, and null is one without a
/// request. A failed look-up also counts as none, because the excuse screen
/// looks again before it offers the form.
class SessionExcusesController
    extends StateNotifier<Map<String, ExcuseSummary?>> {
  SessionExcusesController({
    required Future<bool> Function(String circleId) hasAny,
    required Future<ExcuseRequest?> Function(ExcuseOccurrence occurrence) find,
  })  : _hasAny = hasAny,
        _find = find,
        super(const {});

  final Future<bool> Function(String circleId) _hasAny;
  final Future<ExcuseRequest?> Function(ExcuseOccurrence occurrence) _find;
  final _requested = <String>{};
  final _hasAnyByCircle = <String, Future<bool>>{};

  /// Looks up a session the first time it is shown. Most students have no
  /// requests, so a circle without any costs one request, not one per session.
  Future<void> lookUpOnce(ExcuseOccurrence occurrence) async {
    if (!_requested.add(occurrence.sessionId!)) return;
    final circleId = occurrence.circleId;
    await _store(occurrence, () async {
      final hasAny = _hasAnyByCircle[circleId] ??= _hasAny(circleId);
      return await hasAny ? _find(occurrence) : null;
    });
  }

  /// Looks up a session again after its excuse was open.
  Future<void> refresh(ExcuseOccurrence occurrence) =>
      _store(occurrence, () => _find(occurrence));

  Future<void> _store(ExcuseOccurrence occurrence,
      Future<ExcuseRequest?> Function() lookUp) async {
    final sessionId = occurrence.sessionId!;
    ExcuseSummary? summary;
    try {
      summary = (await lookUp())?.summary;
    } catch (_) {
      // Quiet on purpose: see the class comment.
      if (mounted) summary = state[sessionId];
    }
    if (mounted) state = {...state, sessionId: summary};
  }
}
