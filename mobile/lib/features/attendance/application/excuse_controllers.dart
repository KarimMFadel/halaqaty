import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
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
      IdentityFailure(kind: IdentityFailureKind.offline) =>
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
class SessionExcuses {
  const SessionExcuses({this.known = const {}, this.hasFailure = false});

  /// By session. Null is a session without a request, and a missing key is one
  /// whose request is unknown: not looked up yet, or the look-up failed.
  final Map<String, ExcuseSummary?> known;

  /// Whether some look-ups wait for [SessionExcusesController.retry].
  final bool hasFailure;
}

class SessionExcusesController extends StateNotifier<SessionExcuses> {
  SessionExcusesController({
    required Future<bool> Function(String circleId) hasAny,
    required Future<ExcuseRequest?> Function(ExcuseOccurrence occurrence) find,
  })  : _hasAny = hasAny,
        _find = find,
        super(const SessionExcuses());

  final Future<bool> Function(String circleId) _hasAny;
  final Future<ExcuseRequest?> Function(ExcuseOccurrence occurrence) _find;
  final _requested = <String>{};
  final _hasAnyByCircle = <String, Future<bool>>{};

  /// Failed or postponed look-ups, by session.
  final _waiting = <String, ExcuseOccurrence>{};

  /// Set while the server cannot answer, so that new rows do not add requests.
  bool _isPaused = false;
  bool _isRetrying = false;

  /// Looks up a session the first time it is shown. Most students have no
  /// requests, so a circle without any costs one request, not one per session.
  Future<void> lookUpOnce(ExcuseOccurrence occurrence) async {
    if (!_requested.add(occurrence.sessionId!)) return;
    if (_isPaused) {
      _waiting[occurrence.sessionId!] = occurrence;
      return;
    }
    if (_stops(await _lookUp(occurrence))) _isPaused = true;
  }

  /// Looks up a session again after its excuse was open.
  Future<void> refresh(ExcuseOccurrence occurrence) async {
    // The student may just have sent their first request in the circle.
    _hasAnyByCircle.remove(occurrence.circleId);
    await _store(occurrence, () => _find(occurrence));
  }

  /// Repeats the failed look-ups one at a time, until the server stops
  /// answering again.
  Future<void> retry() async {
    if (_isRetrying) return;
    _isRetrying = true;
    for (final occurrence in [..._waiting.values]) {
      _isPaused = _stops(await _lookUp(occurrence));
      if (_isPaused || !mounted) break;
    }
    _isRetrying = false;
  }

  static bool _stops(ExcuseFailure? failure) =>
      failure == ExcuseFailure.network || failure == ExcuseFailure.rateLimited;

  Future<ExcuseFailure?> _lookUp(ExcuseOccurrence occurrence) => _store(
      occurrence,
      () async =>
          await _hasAnyIn(occurrence.circleId) ? _find(occurrence) : null);

  Future<bool> _hasAnyIn(String circleId) async {
    final answer = _hasAnyByCircle[circleId] ??= _hasAny(circleId);
    try {
      return await answer;
    } catch (_) {
      // Only an answer is worth keeping.
      if (identical(_hasAnyByCircle[circleId], answer)) {
        _hasAnyByCircle.remove(circleId);
      }
      rethrow;
    }
  }

  Future<ExcuseFailure?> _store(ExcuseOccurrence occurrence,
      Future<ExcuseRequest?> Function() lookUp) async {
    final sessionId = occurrence.sessionId!;
    ExcuseSummary? summary;
    ExcuseFailure? failure;
    try {
      summary = (await lookUp())?.summary;
    } catch (error) {
      failure = excuseFailureOf(error);
    }
    if (!mounted) return failure;
    final known = {...state.known};
    switch (failure) {
      case null:
        _waiting.remove(sessionId);
        known[sessionId] = summary;
      case ExcuseFailure.forbidden || ExcuseFailure.missing:
        // No access, so neither an old status nor a retry helps.
        _waiting.remove(sessionId);
        known.remove(sessionId);
      default:
        _waiting[sessionId] = occurrence;
        // A known request stays, but "none" may no longer be true.
        if (known[sessionId] == null) known.remove(sessionId);
    }
    state = SessionExcuses(known: known, hasFailure: _waiting.isNotEmpty);
    return failure;
  }
}
