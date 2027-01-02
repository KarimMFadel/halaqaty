import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/home/data/home_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';

import 'home_examples.dart';

/// The body of one shared example, to change before serving it.
Map<String, dynamic> homeExample(String name) =>
    jsonDecode(homeExamples[name]!) as Map<String, dynamic>;

/// Lets [server] answer Home, and only Home, in a test of the whole app.
List<Override> homeOverrides(HomeServer server) => [
      homeApiClientProvider.overrideWithValue(HomeApiClient(server.dio)),
      progressCredentialsProvider.overrideWithValue(
          () async => (token: 'token', sessionId: 'session-1')),
    ];

/// Serves `GET /users/me/home` to the real client.
class HomeServer {
  HomeServer(this.answer);

  /// The next answer, or null to fail like a phone without a connection.
  Map<String, dynamic>? answer;
  int reads = 0;

  Completer<void>? gate;

  /// Keeps requests waiting until [release].
  void hold() => gate = Completer<void>();

  void release() {
    gate?.complete();
    gate = null;
  }

  late final dio = Dio()
    ..interceptors.add(InterceptorsWrapper(onRequest: (options, handler) async {
      if (options.path != '/users/me/home') {
        handler.reject(DioException.connectionError(
            requestOptions: options, reason: 'not served here'));
        return;
      }
      reads++;
      // What the server knew when the request arrived.
      final body = answer;
      await gate?.future;
      if (body == null) {
        handler.reject(DioException.connectionError(
            requestOptions: options, reason: 'offline'));
        return;
      }
      handler.resolve(
          Response(requestOptions: options, statusCode: 200, data: body));
    }));
}
