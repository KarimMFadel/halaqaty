import 'package:dio/dio.dart';

/// Completes a fixture account's profile with an adult date of birth, as the
/// completion screen does right after sign-up. Until then the server refuses
/// every circle with ERR_PROFILE_INCOMPLETE (OQ-069, ADR-040).
Future<void> completeFixtureProfile(
  Dio backend, {
  required String token,
  required String sessionId,
  required String fullName,
}) async {
  await backend.put<void>(
    '/auth/me',
    data: {
      'full_name': fullName,
      'country': 'EG',
      'birth_date': '1990-01-01',
    },
    options: Options(headers: {
      'Authorization': 'Bearer $token',
      'X-Halaqaty-Session-ID': sessionId,
    }),
  );
}
