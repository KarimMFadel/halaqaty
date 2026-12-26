import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_controllers.dart';
import 'package:halaqaty_mobile/features/attendance/data/excuse_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

/// Names a request by its ID, or by the occurrence when the student may not
/// have one yet.
typedef ExcuseLookup = ({String? requestId, ExcuseOccurrence? occurrence});

/// Watched, because an app that starts offline learns it later; until then a
/// look-up cannot find the student's own request.
String? _watchMyId(Ref ref) =>
    ref.watch(authControllerProvider.select((auth) => auth.user?.id));

/// One request, or null when the student has none for the occurrence.
final excuseRequestProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<ExcuseRequest?>,
    ProgressLoadState<ExcuseRequest?>,
    ExcuseLookup>((ref, lookup) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(excuseApiClientProvider);
  // A request opened by its ID needs none, and would lose the open page.
  final myId = lookup.requestId == null ? _watchMyId(ref) : null;
  return ProgressLoadController((_) => request((credentials) async => (
        content: switch (lookup.requestId) {
          final id? => await api.get(credentials, id),
          null =>
            await api.find(credentials, lookup.occurrence!, studentId: myId),
        },
        nextCursor: null,
      )));
});

final excuseFormProvider = StateNotifierProvider.autoDispose
    .family<ExcuseFormController, ExcuseFormState, ExcuseLookup>((ref, lookup) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(excuseApiClientProvider);
  return ExcuseFormController(
    _LoadedExcuse(ref, lookup),
    (existing, reason) => request((credentials) => existing == null
        ? api.submit(credentials, lookup.occurrence!, reason)
        : api.edit(credentials, existing, reason)),
  );
});

final excuseReviewProvider = StateNotifierProvider.autoDispose
    .family<ExcuseReviewController, ExcuseReviewState, ExcuseLookup>(
        (ref, lookup) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(excuseApiClientProvider);
  return ExcuseReviewController(
    _LoadedExcuse(ref, lookup),
    (existing, decision) =>
        request((credentials) => api.decide(credentials, existing, decision)),
  );
});

/// Connects the writes to [excuseRequestProvider], which the screen watches.
class _LoadedExcuse implements LoadedExcuse {
  _LoadedExcuse(this._ref, this._lookup);

  final Ref _ref;
  final ExcuseLookup _lookup;

  @override
  ExcuseRequest? get current =>
      _ref.read(excuseRequestProvider(_lookup)).pages.lastOrNull;

  @override
  void replace(ExcuseRequest request) =>
      _ref.read(excuseRequestProvider(_lookup).notifier).replace(request);

  @override
  Future<bool> refresh() async {
    final controller = _ref.read(excuseRequestProvider(_lookup).notifier);
    await controller.reload();
    return controller.mounted &&
        _ref.read(excuseRequestProvider(_lookup)).failure == null;
  }
}

typedef CircleExcuses = ({String circleId, ExcuseStatus status});

/// A circle's requests in one state, for its current staff.
final circleExcusesProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<ExcuseRequest>>,
    ProgressLoadState<List<ExcuseRequest>>,
    CircleExcuses>((ref, excuses) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(excuseApiClientProvider);
  return ProgressLoadController((cursor) => request((credentials) => api.list(
      credentials, excuses.circleId,
      status: excuses.status, cursor: cursor)));
});

/// The state whose requests staff have open in a circle.
final excuseTabProvider =
    StateProvider.autoDispose.family<ExcuseStatus, String>((ref, circleId) {
  ref.watch(signedInRequestProvider);
  return ExcuseStatus.pending;
});

/// The student's requests for the sessions in My Progress, by session.
final sessionExcusesProvider =
    StateNotifierProvider.autoDispose<SessionExcusesController, SessionExcuses>(
        (ref) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(excuseApiClientProvider);
  final myId = _watchMyId(ref);
  return SessionExcusesController(
    hasAny: (circleId) =>
        request((credentials) => api.hasAny(credentials, circleId)),
    find: (occurrence) => request(
        (credentials) => api.find(credentials, occurrence, studentId: myId)),
  );
});
