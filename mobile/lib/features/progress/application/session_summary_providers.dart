import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';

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

/// Students whose report was handed to the phone's share list, by session.
/// Forgotten when the summary closes: nobody knows whether it was sent.
final sharedReportsProvider =
    StateProvider.autoDispose.family<Set<String>, String>((ref, _) => const {});
