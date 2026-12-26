import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_leave_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

class _UnauthorizedCircleApiClient extends CircleApiClient {
  _UnauthorizedCircleApiClient() : super(Dio());

  @override
  Future<CircleResponse> getCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) {
    final request = RequestOptions(path: '/circles/$circleId');
    throw DioException(
      requestOptions: request,
      response: Response<void>(requestOptions: request, statusCode: 401),
    );
  }
}

/// Hands out [token], as Firebase does: the caller must ask again to get the
/// one that replaced an expired token.
class _FirebaseUser extends Fake implements User {
  String token = 'token-of-hour-1';

  @override
  Future<String> getIdToken([bool forceRefresh = false]) async => token;
}

class _FirebaseAuth extends Fake implements FirebaseAuth {
  _FirebaseAuth(this.currentUser);

  @override
  final User currentUser;
}

class _SignedInAuth extends StateNotifier<AuthState> implements AuthController {
  _SignedInAuth()
      : super(const AuthState(
            status: AuthStatus.authenticated, sessionId: 'session-id'));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Answers 401 to every token but [validToken], as the server does.
class _ExpiringCircleApiClient extends CircleApiClient {
  _ExpiringCircleApiClient() : super(Dio());

  String validToken = 'token-of-hour-1';
  final leftCircles = <String>[];

  void _check(String token) {
    if (token == validToken) return;
    final request = RequestOptions(path: '/circles');
    throw DioException(
      requestOptions: request,
      response: Response<void>(requestOptions: request, statusCode: 401),
    );
  }

  @override
  Future<List<CircleMember>> listCircleMembers({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    _check(firebaseIdToken);
    return const [];
  }

  @override
  Future<void> leaveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    _check(firebaseIdToken);
    leftCircles.add(circleId);
  }
}

void main() {
  test('a request after the first hour carries the new token', () async {
    var logouts = 0;
    final user = _FirebaseUser();
    final api = _ExpiringCircleApiClient();
    final container = ProviderContainer(overrides: [
      firebaseAuthProvider.overrideWithValue(_FirebaseAuth(user)),
      authControllerProvider.overrideWith((_) => _SignedInAuth()),
      circleApiClientProvider.overrideWithValue(api),
      circleSessionLogoutProvider.overrideWithValue(() async => logouts++),
    ]);
    addTearDown(container.dispose);
    await container.read(circleMembersProvider('first-hour').future);

    user.token = api.validToken = 'token-of-hour-2';
    await container.read(circleMembersProvider('second-hour').future);
    final left = await container
        .read(circleLeaveControllerProvider)
        .leave('second-hour');

    expect(left, CircleLeaveResult.left);
    expect(api.leftCircles, ['second-hour']);
    expect(logouts, 0);
  });

  test('circleDetailProvider: logs out after an expired backend session',
      () async {
    var loggedOut = false;
    final container = ProviderContainer(
      overrides: [
        circleApiClientProvider.overrideWithValue(
          _UnauthorizedCircleApiClient(),
        ),
        circleCredentialsProvider.overrideWith(
          (_) => () async => (token: 'firebase-token', sessionId: 'session-id'),
        ),
        circleSessionLogoutProvider.overrideWithValue(() async {
          loggedOut = true;
        }),
      ],
    );
    addTearDown(container.dispose);

    await expectLater(
      container.read(circleDetailProvider('circle-1').future),
      throwsA(isA<DioException>()),
    );
    expect(loggedOut, isTrue);
  });
}
