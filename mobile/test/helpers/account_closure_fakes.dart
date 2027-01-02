import 'dart:async';

import 'package:dio/dio.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

import 'stub_auth_notifier.dart';

typedef ClosureRequest = ({
  AccountClosureKind kind,
  String token,
  String sessionId,
  bool? keepName,
  List<String> archiveCircleIds,
});

class FakeClosureApi implements ProfileApiClient {
  AccountClosureStatus status = const AccountClosureStatus(
      isAvailable: true, isInLiveSession: false, askKeepName: false);
  Object? statusError;

  /// Answers for the next closures: an error to throw, or null to succeed.
  final answers = <Object?>[];
  final requests = <ClosureRequest>[];
  Completer<void>? hold;
  DateTime eraseAfter = DateTime(2027, 1, 19, 15, 5).toUtc();

  @override
  Future<AccountClosureStatus> closureStatus({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    if (statusError case final error?) throw error;
    return status;
  }

  @override
  Future<DateTime?> closeAccount(
    AccountClosureKind kind, {
    required String firebaseIdToken,
    required String sessionId,
    bool? keepName,
    List<String> archiveCircleIds = const [],
  }) async {
    requests.add((
      kind: kind,
      token: firebaseIdToken,
      sessionId: sessionId,
      keepName: keepName,
      archiveCircleIds: archiveCircleIds,
    ));
    await hold?.future;
    final answer = answers.isEmpty ? null : answers.removeAt(0);
    if (answer != null) throw answer;
    return kind == AccountClosureKind.deletion ? eraseAfter : null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// Signed in as `session-1`, and records how the session ended.
class ClosureAuthNotifier extends StubAuthNotifier {
  ClosureAuthNotifier()
      : super(
          initialState: const AuthState(
            status: AuthStatus.authenticated,
            sessionId: 'session-1',
          ),
        );

  final ended = <String>[];
  bool failCleanup = false;

  @override
  Future<void> clearClosedAccountSession(String sessionId) async {
    ended.add('closed $sessionId');
    if (failCleanup) {
      state = state.copyWith(errorMessage: authLocalCleanupError);
      return;
    }
    becomeUnauthenticated();
  }

  @override
  Future<void> logout() async {
    ended.add('logout');
    becomeUnauthenticated();
  }
}

DioException refusal(int status, String code, {Map<String, String>? fields}) {
  final request = RequestOptions(path: '/auth/me');
  return DioException(
    requestOptions: request,
    type: DioExceptionType.badResponse,
    response: Response(
      requestOptions: request,
      statusCode: status,
      data: {
        'error': {
          'code': code,
          'message': 'refused',
          if (fields != null) 'fields': fields,
        },
      },
    ),
  );
}

DioException connectionFailure(DioExceptionType type) =>
    DioException(requestOptions: RequestOptions(path: '/auth/me'), type: type);
