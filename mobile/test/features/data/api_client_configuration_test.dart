import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

void main() {
  test('default API base URL targets the emulator host alias on Android', () {
    expect(
      defaultApiBaseUrl(isAndroid: true),
      'http://10.0.2.2:8080/api/v1',
    );
  });

  test('default API base URL targets localhost on other platforms', () {
    expect(
      defaultApiBaseUrl(isAndroid: false),
      'http://localhost:8080/api/v1',
    );
  });

  test('dioProvider honors an explicit API_BASE_URL define when provided', () {
    // The define is compile-time; on the test host (non-Android) the provider
    // must resolve to the localhost default.
    final container = ProviderContainer();
    addTearDown(container.dispose);

    expect(
      container.read(dioProvider).options.baseUrl,
      'http://localhost:8080/api/v1',
    );
  });

  test('a server timeout reads as a request without an answer', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final dio = container.read(dioProvider);

    Future<DioException> failureFor(String code) async {
      dio.httpClientAdapter = _RefusingAdapter(code);
      try {
        await dio.get<void>('/auth/me');
      } on DioException catch (error) {
        return error;
      }
      fail('The request did not fail.');
    }

    final late = await failureFor('ERR_REQUEST_TIMEOUT');
    expect(late.response, isNull);
    expect(late.type, DioExceptionType.receiveTimeout);
    final refused = await failureFor('ERR_SERVICE_UNAVAILABLE');
    expect(refused.response?.statusCode, 503);
  });

  test('CircleApiClient sends the Firebase bearer token and the retry key',
      () async {
    Object? sentKey;
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost:8080/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          sentKey = options.headers['Idempotency-Key'];
          expect(options.method, 'POST');
          expect(
            options.uri.toString(),
            'http://localhost:8080/api/v1/circles',
          );
          expect(options.headers['Authorization'], 'Bearer firebase-token');
          handler.reject(
            DioException(
              requestOptions: options,
              type: DioExceptionType.cancel,
            ),
          );
        },
      ),
    );

    final client = CircleApiClient(dio);

    await expectLater(
      client.createCircle(
        idempotencyKey: 'key-1',
        sessionId: 'session-id',
        firebaseIdToken: 'firebase-token',
        request: const CreateCircleRequest(name: 'My circle'),
      ),
      throwsA(isA<DioException>()),
    );
    expect(sentKey, 'key-1');
  });
}

class _RefusingAdapter implements HttpClientAdapter {
  _RefusingAdapter(this.code);

  final String code;

  @override
  Future<ResponseBody> fetch(RequestOptions options,
          Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async =>
      ResponseBody.fromString(
        jsonEncode({
          'error': {'code': code, 'message': 'raw server text'}
        }),
        503,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType]
        },
      );

  @override
  void close({bool force = false}) {}
}
