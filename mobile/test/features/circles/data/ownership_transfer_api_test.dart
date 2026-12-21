import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

void main() {
  const transfer = {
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
  };
  late RequestOptions sent;
  late Object? answer;
  late CircleApiClient client;

  setUp(() {
    final dio = Dio(BaseOptions(baseUrl: 'http://localhost'));
    dio.interceptors.add(InterceptorsWrapper(onRequest: (options, handler) {
      sent = options;
      handler.resolve(Response<dynamic>(
          requestOptions: options, statusCode: 200, data: answer));
    }));
    client = CircleApiClient(dio);
  });

  void expectSent(String request, [Object? body]) {
    expect('${sent.method} ${sent.path}', request);
    expect(sent.data, body);
    expect(sent.headers['Authorization'], 'Bearer token');
    expect(sent.headers['X-Halaqaty-Session-ID'], 'session');
  }

  test('asks a person to take the circle', () async {
    answer = transfer;
    final created = await client.createOwnershipTransfer(
        firebaseIdToken: 'token',
        sessionId: 'session',
        circleId: 'circle-1',
        recipientUserId: 'sara');
    expectSent('POST /circles/circle-1/ownership-transfer',
        {'recipient_user_id': 'sara'});
    expect(created.state, OwnershipTransferState.pending);
  });

  test('cancels the request', () async {
    answer = null;
    await client.cancelOwnershipTransfer(
        firebaseIdToken: 'token', sessionId: 'session', circleId: 'circle-1');
    expectSent('DELETE /circles/circle-1/ownership-transfer');
  });

  test('lists the requests waiting for me', () async {
    answer = [transfer];
    final [received] = await client.listMyOwnershipTransfers(
        firebaseIdToken: 'token', sessionId: 'session');
    expectSent('GET /users/me/ownership-transfers');
    expect(received.fromDisplayName, 'Ahmed');
  });

  for (final accepts in [true, false]) {
    test(accepts ? 'accepts' : 'refuses', () async {
      answer = accepts ? transfer : null;
      await client.answerOwnershipTransfer(
          firebaseIdToken: 'token',
          sessionId: 'session',
          transferId: 'transfer-1',
          accepts: accepts);
      expectSent(
          'POST /ownership-transfers/transfer-1/${accepts ? 'accept' : 'refuse'}');
    });
  }
}
