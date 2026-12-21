import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';

void main() {
  test('push token requests carry the session the server requires', () async {
    final headers = <String, Object?>{};
    final dio = Dio()
      ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
        headers[options.method] = options.headers['X-Halaqaty-Session-ID'];
        handler.resolve(Response(requestOptions: options, statusCode: 204));
      }));
    final client = AuthApiClient(dio);

    await client.registerFcmToken(
        firebaseIdToken: 'id-token',
        sessionId: 'session-1',
        token: 'push-token',
        platform: 'android');
    await client.unregisterFcmToken(
        firebaseIdToken: 'id-token',
        sessionId: 'session-1',
        token: 'push-token');

    expect(headers, {'POST': 'session-1', 'DELETE': 'session-1'});
  });
}
