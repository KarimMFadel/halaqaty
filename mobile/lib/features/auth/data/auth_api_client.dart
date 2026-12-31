import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:halaqaty_mobile/core/error_text.dart';

/// The terms of use this app shows (OQ-078, ADR-043). It must equal the
/// server's `CurrentTermsVersion`; change both, and the text, together.
const currentTermsVersion = '2026-12-26';

class BackendUser {
  const BackendUser({
    required this.id,
    required this.firebaseUid,
    this.fullName,
    this.displayName,
    this.bio,
    this.country,
    required this.preferredLanguage,
    this.timezone = 'UTC',
    this.birthYear,
    this.termsVersion,
    required this.createdAt,
  });

  final String id;
  final String firebaseUid;
  final String? fullName;
  final String? displayName;
  final String? bio;
  final String? country;
  final String preferredLanguage;

  /// The stored IANA timezone (F-006 additive `/auth/me` field); old payloads
  /// without the key fall back to `UTC`.
  final String timezone;

  /// Null until the profile is completed with the date of birth. Until then
  /// the app shows only the completion screen and the server refuses every
  /// circle (OQ-069, ADR-040).
  final int? birthYear;

  /// The terms of use version the person accepted, or null before any.
  final String? termsVersion;
  final DateTime createdAt;

  /// Whether the person still has to complete the profile with the date of
  /// birth before using the app.
  bool get needsProfileCompletion => birthYear == null;

  /// Whether the person still has to accept the terms this app shows. Asked
  /// at sign-up and, once, of accounts made before the terms (OQ-078).
  bool get needsTermsAcceptance => termsVersion != currentTermsVersion;

  factory BackendUser.fromJson(Map<String, dynamic> json) => BackendUser(
        id: json['id'] as String,
        firebaseUid: json['firebase_uid'] as String,
        fullName: json['full_name'] as String?,
        displayName: json['display_name'] as String?,
        bio: json['bio'] as String?,
        country: json['country'] as String?,
        preferredLanguage: json['preferred_language'] as String,
        timezone: json['timezone'] as String? ?? 'UTC',
        birthYear: json['birth_year'] as int?,
        termsVersion: json['terms_version'] as String?,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class BackendSessionResponse {
  const BackendSessionResponse({
    required this.sessionId,
    required this.expiresAt,
    required this.user,
  });

  final String sessionId;
  final DateTime expiresAt;
  final BackendUser user;

  factory BackendSessionResponse.fromJson(Map<String, dynamic> json) =>
      BackendSessionResponse(
        sessionId: json['session_id'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String),
        user: BackendUser.fromJson(json['user'] as Map<String, dynamic>),
      );
}

class RegisterRequest {
  const RegisterRequest({
    required this.displayName,
    required this.preferredLanguage,
  });

  final String displayName;
  final String preferredLanguage;

  Map<String, dynamic> toJson() => {
        'display_name': displayName,
        'preferred_language': preferredLanguage,
      };
}

class CreateSessionRequest {
  const CreateSessionRequest({this.deviceName});

  final String? deviceName;

  Map<String, dynamic> toJson() => {
        if (deviceName != null) 'device_name': deviceName,
      };
}

/// Wraps HTTP calls to backend auth endpoints.
class AuthApiClient {
  AuthApiClient(this._dio);

  final Dio _dio;

  Future<BackendSessionResponse> register({
    required String firebaseIdToken,
    required RegisterRequest request,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/register',
      data: request.toJson(),
      options: Options(headers: _bearerHeader(firebaseIdToken)),
    );
    return BackendSessionResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<BackendSessionResponse> createSession({
    required String firebaseIdToken,
    CreateSessionRequest? request,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/sessions',
      data: (request ?? const CreateSessionRequest()).toJson(),
      options: Options(headers: _bearerHeader(firebaseIdToken)),
    );
    return BackendSessionResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  /// Cancels a pending deletion and starts a session. The person confirmed it.
  Future<BackendSessionResponse> reactivate({
    required String firebaseIdToken,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/reactivation',
      data: const {'confirm': true},
      options: Options(headers: _bearerHeader(firebaseIdToken)),
    );
    return BackendSessionResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  /// Starts the 30-day deletion of an account that app staff closed, and
  /// returns the erasure date. A repeat returns the same date.
  Future<DateTime> deleteClosedAccount({
    required String firebaseIdToken,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/auth/closed-account/deletion',
      data: const {'confirm': true},
      options: Options(headers: _bearerHeader(firebaseIdToken)),
    );
    return DateTime.parse(response.data!['erase_after'] as String);
  }

  Future<void> logout({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    await _dio.post<void>(
      '/auth/logout',
      options: Options(
        headers: {
          ..._bearerHeader(firebaseIdToken),
          'X-Halaqaty-Session-ID': sessionId,
        },
      ),
    );
  }

  Future<void> registerFcmToken({
    required String firebaseIdToken,
    required String sessionId,
    required String token,
    required String platform,
  }) async {
    await _dio.post<void>(
      '/auth/fcm-token',
      data: {'token': token, 'platform': platform},
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
  }

  Future<void> unregisterFcmToken({
    required String firebaseIdToken,
    required String sessionId,
    required String token,
  }) async {
    await _dio.delete<void>(
      '/auth/fcm-token',
      data: {'token': token},
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
  }

  /// Records that the person accepted [version] of the terms of use.
  Future<void> acceptTerms({
    required String firebaseIdToken,
    required String sessionId,
    required String version,
  }) async {
    await _dio.put<void>(
      '/auth/me/terms',
      data: {'version': version},
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
  }

  /// Loads the backend user for a persisted authenticated session.
  Future<BackendUser> getMe({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/auth/me',
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
    return BackendUser.fromJson(response.data as Map<String, dynamic>);
  }

  Map<String, String> _bearerHeader(String token) =>
      {'Authorization': 'Bearer $token'};
}

/// Dev default API base URL.
///
/// On Android this must be the emulator's host-loopback alias (`10.0.2.2`);
/// `localhost` on an emulator is the emulator itself and yields
/// connection-refused. An explicit `--dart-define=API_BASE_URL=...` always
/// wins (production builds and integration fixtures pass their own value).
String defaultApiBaseUrl({required bool isAndroid}) =>
    isAndroid ? 'http://10.0.2.2:8080/api/v1' : 'http://localhost:8080/api/v1';

final dioProvider = Provider<Dio>((ref) {
  const apiBaseUrlDefine = String.fromEnvironment('API_BASE_URL');
  return Dio(
    BaseOptions(
      baseUrl: apiBaseUrlDefine.isNotEmpty
          ? apiBaseUrlDefine
          : defaultApiBaseUrl(isAndroid: Platform.isAndroid),
      connectTimeout: const Duration(seconds: 10),
      // Longer than the server's 15 seconds, so its own answer arrives first.
      receiveTimeout: const Duration(seconds: 20),
    ),
  )..interceptors.add(InterceptorsWrapper(onError: _onServerTimeout));
});

/// Turns the server's timeout error into a request without an answer. The
/// server may have finished the work, so no screen may read it as a refusal.
void _onServerTimeout(DioException error, ErrorInterceptorHandler handler) =>
    handler.next(requestErrorKey(error) == requestTimeoutErrorKey
        ? DioException(
            requestOptions: error.requestOptions,
            type: DioExceptionType.receiveTimeout,
            message: requestTimeoutErrorKey,
          )
        : error);

final authApiClientProvider = Provider<AuthApiClient>((ref) {
  return AuthApiClient(ref.watch(dioProvider));
});
