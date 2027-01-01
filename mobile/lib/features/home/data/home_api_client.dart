import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

/// Reads the signed-in person's Home.
class HomeApiClient {
  HomeApiClient(this._dio);

  final Dio _dio;

  Future<Home> home(ProgressCredentials credentials) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/me/home',
      options: Options(
          headers:
              sessionRequestHeaders(credentials.token, credentials.sessionId)),
    );
    return Home.fromJson(response.data!);
  }
}

final homeApiClientProvider =
    Provider<HomeApiClient>((ref) => HomeApiClient(ref.watch(dioProvider)));
