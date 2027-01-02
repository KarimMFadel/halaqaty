import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

import '../../../helpers/account_closure_fakes.dart';
import '../../../helpers/fake_identity.dart';

void main() {
  late FakeClosureApi api;
  late FakeIdentity identity;
  late ClosureAuthNotifier auth;
  late ProviderContainer container;

  setUp(() {
    api = FakeClosureApi();
    identity = FakeIdentity();
    auth = ClosureAuthNotifier();
    container = ProviderContainer(overrides: [
      authControllerProvider.overrideWith((_) => auth),
      identityProvider.overrideWithValue(identity),
      profileApiClientProvider.overrideWithValue(api),
    ]);
    addTearDown(container.dispose);
    container.listen(accountClosureControllerProvider, (_, __) {});
  });

  Future<ClosureProblem?> close({
    AccountClosureKind kind = AccountClosureKind.deletion,
    String password = 'secret',
    bool askKeepName = false,
  }) async {
    await container.read(accountClosureControllerProvider.notifier).close(
        kind: kind,
        password: password,
        askKeepName: askKeepName,
        archiveCircleIds: ['circle-1']);
    return container.read(accountClosureControllerProvider).problem;
  }

  test('closing uses a fresh token and publishes the date from the server',
      () async {
    ClosedAccount? whenSessionEnded;
    container.listen(authControllerProvider, (_, __) {
      whenSessionEnded = container.read(closedAccountProvider);
    });

    expect(await close(), isNull);

    final request = api.requests.single;
    expect(request.kind, AccountClosureKind.deletion);
    expect(request.token, 'fresh-token');
    expect(request.sessionId, 'session-1');
    expect(request.keepName, isNull);
    expect(request.archiveCircleIds, ['circle-1']);
    expect(whenSessionEnded?.eraseAfter, api.eraseAfter);
    expect(whenSessionEnded?.isCertain, isTrue);
    expect(auth.ended, ['closed session-1']);
  });

  test('the name answer is required, then sent as it was given', () async {
    expect(await close(askKeepName: true), ClosureProblem.nameAnswerMissing);
    expect(api.requests, isEmpty);

    container
        .read(accountClosureControllerProvider.notifier)
        .answerNameQuestion(false);
    expect(await close(askKeepName: true), isNull);
    expect(api.requests.single.keepName, isFalse);
  });

  test('a session switch during the password check closes nothing', () async {
    identity.onConfirm = () => auth.becomeAuthenticated('session-2');
    expect(await close(), ClosureProblem.notCompleted);
    expect(api.requests, isEmpty);
    expect(auth.ended, isEmpty);
  });

  group('a problem before sending never reaches the server', () {
    for (final (failure, problem) in [
      (IdentityFailureKind.wrongCredentials, ClosureProblem.wrongPassword),
      (IdentityFailureKind.offline, ClosureProblem.offline),
      (IdentityFailureKind.tooManyRequests, ClosureProblem.notCompleted),
    ]) {
      test(failure.name, () async {
        identity.onConfirm = () => throw IdentityFailure(failure);
        expect(await close(), problem);
        expect(api.requests, isEmpty);
      });
    }

    test('empty password', () async {
      expect(await close(password: ''), ClosureProblem.passwordMissing);
      expect(api.requests, isEmpty);
    });
  });

  group('a refusal keeps the account and the session', () {
    for (final (name, error, problem) in [
      (
        'sign-in too old',
        refusal(401, 'ERR_UNAUTHORIZED'),
        ClosureProblem.signInTooOld
      ),
      (
        'live session',
        refusal(409, 'ERR_ACCOUNT_IN_SESSION'),
        ClosureProblem.inLiveSession
      ),
      (
        'circles changed',
        refusal(409, 'ERR_CIRCLES_UNSETTLED'),
        ClosureProblem.circlesChanged
      ),
      (
        'not available',
        refusal(409, 'ERR_CONFLICT'),
        ClosureProblem.unavailable
      ),
      (
        'name answer missing',
        refusal(400, 'ERR_VALIDATION_FAILED',
            fields: const {'keep_name': 'is required'}),
        ClosureProblem.nameAnswerMissing
      ),
      (
        'server unavailable',
        refusal(503, 'ERR_SERVICE_UNAVAILABLE'),
        ClosureProblem.notCompleted
      ),
      (
        'could not connect',
        connectionFailure(DioExceptionType.connectionTimeout),
        ClosureProblem.notCompleted
      ),
      (
        'answer lost',
        connectionFailure(DioExceptionType.receiveTimeout),
        ClosureProblem.unknownOutcome
      ),
    ]) {
      test(name, () async {
        api.answers.add(error);
        expect(await close(), problem);
        expect(auth.ended, isEmpty);
        expect(container.read(closedAccountProvider), isNull);
      });
    }
  });

  test('a refused session after a lost answer means the account may be closed',
      () async {
    api.answers.addAll([
      connectionFailure(DioExceptionType.receiveTimeout),
      refusal(401, 'ERR_UNAUTHORIZED'),
    ]);
    await close(kind: AccountClosureKind.deactivation);
    await close(kind: AccountClosureKind.deactivation);

    final closed = container.read(closedAccountProvider);
    expect(closed?.kind, AccountClosureKind.deactivation);
    expect(closed?.isCertain, isFalse);
    expect(auth.ended, ['closed session-1']);
  });

  for (final (name, second) in [
    ('no connection', connectionFailure(DioExceptionType.connectionTimeout)),
    ('server unavailable', refusal(503, 'ERR_SERVICE_UNAVAILABLE')),
  ]) {
    test('after a lost answer, $name never says that nothing changed',
        () async {
      api.answers.addAll([
        connectionFailure(DioExceptionType.receiveTimeout),
        second,
      ]);
      await close();
      expect(await close(), ClosureProblem.unknownOutcome);
      expect(container.read(unansweredClosureProvider), isNotNull);
    });
  }

  test('a conflict proves that the account is still open', () async {
    api.answers.addAll([
      connectionFailure(DioExceptionType.receiveTimeout),
      refusal(409, 'ERR_ACCOUNT_IN_SESSION'),
      refusal(503, 'ERR_SERVICE_UNAVAILABLE'),
    ]);
    await close();
    expect(await close(), ClosureProblem.inLiveSession);
    expect(await close(), ClosureProblem.notCompleted);
  });

  test('a lost answer is remembered after leaving the screen', () async {
    api.answers.addAll([
      connectionFailure(DioExceptionType.receiveTimeout),
      refusal(401, 'ERR_UNAUTHORIZED'),
    ]);
    await close();
    container.invalidate(accountClosureControllerProvider);
    await close();
    expect(container.read(closedAccountProvider)?.isCertain, isFalse);
  });

  test('an ended session signs out and never claims a closure', () async {
    api.answers.add(refusal(401, 'ERR_SESSION_EXPIRED'));
    await close();
    expect(container.read(closedAccountProvider), isNull);
    expect(auth.ended, ['logout']);
  });

  group('requests follow the contract', () {
    late RequestOptions sent;
    late ProfileApiClient client;

    setUp(() {
      final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
      dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        sent = options;
        final isDeletion = options.method == 'DELETE';
        handler.resolve(Response<Map<String, dynamic>>(
          requestOptions: options,
          statusCode: isDeletion ? 202 : 204,
          data: isDeletion
              ? const {
                  'status': 'pending_deletion',
                  'erase_after': '2027-01-19T13:05:00Z',
                }
              : null,
        ));
      }));
      client = ProfileApiClient(dio);
    });

    test('delete', () async {
      final eraseAfter = await client.closeAccount(AccountClosureKind.deletion,
          firebaseIdToken: 'token',
          sessionId: 'session',
          archiveCircleIds: ['circle-1'],
          keepName: true);

      expect(eraseAfter, DateTime.utc(2027, 1, 19, 13, 5));
      expect('${sent.method} ${sent.path}', 'DELETE /auth/me');
      expect(sent.data, {
        'confirm': true,
        'archive_circle_ids': ['circle-1'],
        'keep_name': true,
      });
      expect(sent.headers['Authorization'], 'Bearer token');
      expect(sent.headers['X-Halaqaty-Session-ID'], 'session');
    });

    test('deactivate sends no name answer', () async {
      final eraseAfter = await client.closeAccount(
          AccountClosureKind.deactivation,
          firebaseIdToken: 'token',
          sessionId: 'session',
          archiveCircleIds: ['circle-1'],
          keepName: true);

      expect(eraseAfter, isNull);
      expect('${sent.method} ${sent.path}', 'POST /auth/me/deactivation');
      expect(sent.data, {
        'confirm': true,
        'archive_circle_ids': ['circle-1']
      });
    });

    test('the status names each circle and its last request', () {
      final status = AccountClosureStatus.fromJson(const {
        'available': true,
        'in_live_session': false,
        'ask_keep_name': false,
        'owned_circles': [
          {
            'circle_id': 'circle-1',
            'name': 'Al-Noor',
            'has_active_session': true,
            'transfer': {
              'id': 'transfer-1',
              'circle_id': 'circle-1',
              'circle_name': 'Al-Noor',
              'from_user_id': 'owner',
              'from_display_name': 'Ahmed',
              'to_user_id': 'sara',
              'to_display_name': 'Sara',
              'state': 'pending',
              'created_at': '2026-12-21T09:30:00Z',
              'expires_at': '2026-12-28T09:30:00Z',
            },
          },
          {
            'circle_id': 'circle-2',
            'name': 'Al-Huda',
            'has_active_session': false,
          },
        ],
      });
      final [first, second] = status.ownedCircles;
      expect(first.hasActiveSession, isTrue);
      expect(first.isWaiting, isTrue);
      expect(first.transfer!.expiresAt, DateTime.utc(2026, 12, 28, 9, 30));
      expect(second.isWaiting, isFalse);
    });
  });
}
