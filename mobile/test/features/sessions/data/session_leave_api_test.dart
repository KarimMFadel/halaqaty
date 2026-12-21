import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

void main() {
  test('leave sends the question and reads the answer', () async {
    final adapter = _LeaveAdapter();
    final api = SessionApiClient(Dio(BaseOptions(baseUrl: 'https://api.test'))
      ..httpClientAdapter = adapter);

    final departure = await api.leave(
        token: 'token',
        sessionId: 'backend-session',
        liveSessionId: 'live-1',
        askIfLastManager: true);

    expect(departure, (left: false, othersPresent: 4));
    expect(adapter.request.method, 'POST');
    expect(adapter.request.path, '/sessions/live-1/leave');
    expect(adapter.request.data, {'ask_if_last_manager': true});
    expect(adapter.request.headers['Authorization'], 'Bearer token');
  });
}

class _LeaveAdapter implements HttpClientAdapter {
  late RequestOptions request;

  @override
  void close({bool force = false}) {}

  @override
  Future<ResponseBody> fetch(RequestOptions options,
      Stream<List<int>>? requestStream, Future<dynamic>? cancelFuture) async {
    request = options;
    return ResponseBody.fromString(
        jsonEncode({'left': false, 'others_present': 4}), 200,
        headers: {
          Headers.contentTypeHeader: ['application/json'],
        });
  }
}
