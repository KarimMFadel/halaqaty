import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/firebase_options.dart';

import '../../integration_test/helpers/disposable_accounts.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  for (final baseUrl in [
    'https://example.com/api/v1',
    'http://10.0.2.2:8081/api/v1',
    'http://10.0.2.2:8080/api/v1?redirect=example.com',
  ]) {
    test('opt-in rejects untrusted backend before setup: $baseUrl', () async {
      var cleanups = 0;
      await expectLater(
          integrationFixtureEnvironment(
              'T062', ['TEACHER'], {}, (_) => cleanups++,
              enabled: true,
              apiBaseUrl: baseUrl,
              webApiKey: DefaultFirebaseOptions.android.apiKey),
          throwsStateError);
      expect(cleanups, 0);
    });
  }

  test('opt-in rejects non-Android hosts before setup', () async {
    var cleanups = 0;
    await expectLater(
      integrationFixtureEnvironment('T062', ['TEACHER'], {}, (_) => cleanups++,
          enabled: true, webApiKey: DefaultFirebaseOptions.android.apiKey),
      throwsA(isA<StateError>().having((error) => error.message, 'message',
          'Disposable accounts require Android')),
    );
    expect(cleanups, 0);
  });

  test('opt-in rejects an unrelated Firebase key before setup', () async {
    var cleanups = 0;
    await expectLater(
        integrationFixtureEnvironment(
            'T062', ['TEACHER'], {}, (_) => cleanups++,
            enabled: true, webApiKey: 'wrong-key'),
        throwsStateError);
    expect(cleanups, 0);
  });

  test('without opt-in the host fixture environment is unchanged', () async {
    final host = {'T062_TEACHER_TOKEN': 'host-fixture'};
    final result = await integrationFixtureEnvironment(
        'T062', ['TEACHER'], host, (_) => fail('unexpected cleanup'));
    expect(result, same(host));
  });

  test('signup failure reports only the stage and status', () async {
    final identity = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.reject(DioException(
            requestOptions: request,
            response: Response(
                requestOptions: request,
                statusCode: 429,
                data: 'private body')));
      }));
    final backend = Dio();
    final fixture = DisposableAccounts(
        backend: backend,
        identity: identity,
        webApiKey: 'private-key',
        registerCleanup: (_) => fail('unexpected cleanup'));
    await expectLater(
        fixture.create('student'),
        throwsA(isA<StateError>().having((error) => error.message,
            'safe failure', 'Disposable account signup failed (HTTP 429)')));
    identity.close();
    backend.close();
  });

  test('signup registers a session and deletes that identity', () async {
    final cleanup = <Future<void> Function()>[];
    final identityPaths = <String>[];
    final backendPaths = <String>[];
    Map<String, dynamic>? completion;
    final identity = Dio()
      ..interceptors.add(InterceptorsWrapper(
        onRequest: (request, handler) {
          identityPaths.add(request.path);
          if (request.path.endsWith(':delete')) {
            expect((request.data as Map)['idToken'], 'fixture-token');
            handler.resolve(Response<void>(requestOptions: request));
          } else {
            handler.resolve(Response(
                requestOptions: request, data: {'idToken': 'fixture-token'}));
          }
        },
      ));
    final backend = Dio()
      ..interceptors.add(InterceptorsWrapper(
        onRequest: (request, handler) {
          backendPaths.add(request.path);
          expect(request.headers['Authorization'], 'Bearer fixture-token');
          if (request.path == '/auth/me') {
            expect(request.method, 'PUT');
            expect(request.headers['X-Halaqaty-Session-ID'], 'session');
            completion = request.data as Map<String, dynamic>;
          }
          handler.resolve(Response(requestOptions: request, data: {
            'session_id': 'session',
            'user': {'id': 'user'},
          }));
        },
      ));
    final fixture = DisposableAccounts(
        backend: backend,
        identity: identity,
        webApiKey: 'fixture-key',
        registerCleanup: cleanup.add);
    final session = await fixture.create('student');
    expect((session.token, session.sessionId, session.userId),
        ('fixture-token', 'session', 'user'));
    // The account completes its profile so circles accept it (ADR-040).
    expect(backendPaths, ['/auth/register', '/auth/me']);
    expect(completion?['birth_date'], '1990-01-01');
    expect(completion?['country'], 'EG');
    await cleanup.single();
    expect(identityPaths, ['/v1/accounts:signUp', '/v1/accounts:delete']);
    identity.close();
    backend.close();
  });

  test('signup registers cleanup before backend registration fails', () async {
    final cleanup = <Future<void> Function()>[];
    final identity = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.resolve(Response(
            requestOptions: request, data: {'idToken': 'fixture-token'}));
      }));
    final backend = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
        handler.reject(DioException(requestOptions: request));
      }));
    final fixture = DisposableAccounts(
        backend: backend,
        identity: identity,
        webApiKey: 'fixture-key',
        registerCleanup: cleanup.add);
    await expectLater(fixture.create('teacher'), throwsStateError);
    expect(cleanup, hasLength(1));
    await cleanup.single();
    identity.close();
    backend.close();
  });
}
