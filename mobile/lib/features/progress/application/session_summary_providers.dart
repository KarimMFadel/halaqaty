import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

typedef SessionInCircle = ({String circleId, String sessionId});

/// The completed turns of an ended session, for the circle's current staff.
final sessionTurnsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<SessionTurn>>,
    ProgressLoadState<List<SessionTurn>>,
    SessionInCircle>((ref, session) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  return ProgressLoadController((_) async => (
        content: await request((credentials) => api.sessionTurns(credentials,
            circleId: session.circleId, sessionId: session.sessionId)),
        nextCursor: null,
      ));
});

/// A weekly plan that gives each kind its own day still finds them all.
const _roundHistory = 5;

/// The completed turns of the circle's latest ended sessions, newest session
/// first. The range picker of a new round starts from them.
final recentTurnsProvider = FutureProvider.autoDispose
    .family<List<List<SessionTurn>>, String>((ref, circleId) async {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  final sessionApi = ref.watch(sessionApiClientProvider);
  final sessions = await request((credentials) => sessionApi.list(
      token: credentials.token,
      sessionId: credentials.sessionId,
      circleId: circleId));
  // The server lists them by when they were planned, and in any state.
  final ended = [
    for (final session in sessions)
      if ((session.status, session.actualStart) case ('ended', final start?))
        (id: session.id, start: start),
  ]..sort((a, b) => b.start.compareTo(a.start));
  return Future.wait([
    for (final session in ended.take(_roundHistory))
      request((credentials) => api.sessionTurns(credentials,
          circleId: circleId, sessionId: session.id)),
  ]);
});

/// Students whose report was handed to the phone's share list, by session.
/// Forgotten when the summary closes: nobody knows whether it was sent.
final sharedReportsProvider =
    StateProvider.autoDispose.family<Set<String>, String>((ref, _) => const {});
