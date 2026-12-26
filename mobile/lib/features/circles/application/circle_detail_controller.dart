import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

typedef CircleCredentials = ({String token, String sessionId});

/// Loads the credentials of one request. Call it for every request and never
/// keep what it returns: the token expires after an hour, and the server
/// answers an expired one with the 401 that signs the person out.
final circleCredentialsProvider =
    Provider<Future<CircleCredentials> Function()>((ref) {
  final (isAuthenticated, sessionId) = ref.watch(authControllerProvider
      .select((auth) => (auth.isAuthenticated, auth.sessionId)));
  return () async {
    if (!isAuthenticated || sessionId == null || sessionId.isEmpty) {
      throw StateError('User not authenticated');
    }
    final token =
        await ref.read(firebaseAuthProvider).currentUser?.getIdToken();
    if (token == null || token.isEmpty) {
      throw StateError('No auth token available');
    }
    return (token: token, sessionId: sessionId);
  };
});

final circleSessionLogoutProvider = Provider<Future<void> Function()>((ref) {
  return ref.read(authControllerProvider.notifier).logout;
});

Future<T> _loadCircleResource<T>(
  Ref ref,
  Future<T> Function(CircleApiClient, CircleCredentials) request,
) async {
  final credentials = await ref.watch(circleCredentialsProvider)();
  try {
    return await request(ref.watch(circleApiClientProvider), credentials);
  } on DioException catch (error) {
    if (error.response?.statusCode == 401) {
      await ref.read(circleSessionLogoutProvider)();
    }
    rethrow;
  }
}

final circleDetailProvider =
    FutureProvider.family<CircleResponse, String>((ref, circleId) async {
  return _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.getCircle(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
      circleId: circleId,
    ),
  );
});

final circleMembersProvider =
    FutureProvider.family<List<CircleMember>, String>((ref, circleId) async {
  return _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.listCircleMembers(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
      circleId: circleId,
    ),
  );
});

final circleInvitationsProvider =
    FutureProvider.family<List<CircleInvitation>, String>(
  (ref, circleId) => _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.listCircleInvitations(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
      circleId: circleId,
    ),
  ),
);

final myCircleInvitationsProvider = FutureProvider<List<CircleInvitation>>(
  (ref) => _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.listMyCircleInvitations(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
    ),
  ),
);

/// Requests to own a circle that wait for my answer, newest first.
final myOwnershipTransfersProvider =
    FutureProvider.autoDispose<List<OwnershipTransfer>>(
  (ref) => _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.listMyOwnershipTransfers(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
    ),
  ),
);

/// Requests to join a circle that wait for a teacher or supervisor (ADR-039),
/// oldest first.
final circleJoinRequestsProvider =
    FutureProvider.autoDispose.family<List<JoinRequest>, String>(
  (ref, circleId) => _loadCircleResource(
    ref,
    (apiClient, credentials) => apiClient.listJoinRequests(
      firebaseIdToken: credentials.token,
      sessionId: credentials.sessionId,
      circleId: circleId,
    ),
  ),
);
