import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:halaqaty_mobile/firebase_options.dart';

import 'complete_profile.dart';

const useDisposableAndroidAccounts =
    bool.fromEnvironment('T024_DISPOSABLE_ANDROID');
const disposableWebApiKey = String.fromEnvironment('T024_FIREBASE_WEB_API_KEY');
const disposableApiBaseUrl = String.fromEnvironment(
  'T024_API_BASE_URL',
  defaultValue: 'http://10.0.2.2:8080/api/v1',
);

/// Local API addresses a disposable run may use: the emulator's host alias,
/// or the phone's loopback when `adb reverse tcp:8080 tcp:8080` forwards a
/// USB-connected phone to the same local API.
const localAndroidApiBaseUrls = {
  'http://10.0.2.2:8080/api/v1',
  'http://127.0.0.1:8080/api/v1',
};

Future<Map<String, String>> integrationFixtureEnvironment(
  String prefix,
  List<String> roles,
  Map<String, String> hostEnvironment,
  void Function(Future<void> Function()) registerCleanup, {
  bool enabled = useDisposableAndroidAccounts,
  String webApiKey = disposableWebApiKey,
  String apiBaseUrl = disposableApiBaseUrl,
}) async {
  final emulatorHost = hostEnvironment['FIREBASE_AUTH_EMULATOR_HOST'];
  if (!enabled && emulatorHost == null) return hostEnvironment;
  if (!enabled) {
    // The Firebase emulator accepts any key and keeps every account local.
    return _createAccounts(prefix, roles, hostEnvironment, registerCleanup,
        apiBaseUrl: 'http://localhost:8080/api/v1',
        identityBaseUrl: 'http://$emulatorHost/identitytoolkit.googleapis.com',
        webApiKey: 'emulator');
  }
  if (!localAndroidApiBaseUrls.contains(apiBaseUrl)) {
    throw StateError(
        'Disposable accounts require the local Android emulator backend');
  }
  if (webApiKey != DefaultFirebaseOptions.android.apiKey) {
    throw StateError(
        'Disposable accounts require the configured Android Firebase key');
  }
  if (!Platform.isAndroid) {
    throw StateError('Disposable accounts require Android');
  }
  return _createAccounts(prefix, roles, hostEnvironment, registerCleanup,
      apiBaseUrl: apiBaseUrl,
      identityBaseUrl: 'https://identitytoolkit.googleapis.com',
      webApiKey: webApiKey);
}

Future<Map<String, String>> _createAccounts(
  String prefix,
  List<String> roles,
  Map<String, String> hostEnvironment,
  void Function(Future<void> Function()) registerCleanup, {
  required String apiBaseUrl,
  required String identityBaseUrl,
  required String webApiKey,
}) async {
  final backend = Dio(BaseOptions(baseUrl: apiBaseUrl));
  final identity = Dio(BaseOptions(baseUrl: identityBaseUrl));
  registerCleanup(() async => backend.close());
  registerCleanup(() async => identity.close());
  final accounts = DisposableAccounts(
      backend: backend,
      identity: identity,
      webApiKey: webApiKey,
      registerCleanup: registerCleanup);
  final environment = Map<String, String>.of(hostEnvironment);
  environment['${prefix}_API_BASE_URL'] = apiBaseUrl;
  for (final role in roles) {
    final session =
        await accounts.create('${prefix.toLowerCase()}-${role.toLowerCase()}');
    environment['${prefix}_${role}_TOKEN'] = session.token;
    environment['${prefix}_${role}_SESSION'] = session.sessionId;
    environment['${prefix}_${role}_USER_ID'] = session.userId;
  }
  return environment;
}

class DisposableSession {
  const DisposableSession(this.token, this.sessionId, this.userId);
  final String token;
  final String sessionId;
  final String userId;
}

class DisposableAccounts {
  DisposableAccounts(
      {required this.backend,
      required this.identity,
      required this.webApiKey,
      required this.registerCleanup});
  final Dio backend;
  final Dio identity;
  final String webApiKey;
  final void Function(Future<void> Function()) registerCleanup;

  Future<DisposableSession> create(String role) async {
    final random = Random.secure();
    final id =
        base64UrlEncode(List<int>.generate(12, (_) => random.nextInt(256)))
            .replaceAll('=', '')
            .toLowerCase();
    final password =
        base64UrlEncode(List<int>.generate(32, (_) => random.nextInt(256)));
    final signup = await _request(
        'signup',
        () => identity.post<Map<String, dynamic>>('/v1/accounts:signUp',
                queryParameters: {
                  'key': webApiKey
                },
                data: {
                  'email': 't024-$role-$id@example.com',
                  'password': password,
                  'returnSecureToken': true
                }));
    final token = signup.data!['idToken'] as String;
    registerCleanup(() async {
      await _request(
          'account cleanup',
          () => identity.post<void>('/v1/accounts:delete',
              queryParameters: {'key': webApiKey}, data: {'idToken': token}));
    });
    final options = Options(headers: {'Authorization': 'Bearer $token'});
    final response = await _request(
        'backend registration',
        () => backend.post<Map<String, dynamic>>('/auth/register',
            data: {'display_name': 'T024 $role $id'}, options: options));
    final data = response.data!;
    final sessionId = data['session_id'] as String;
    await _request(
        'profile completion',
        () => completeFixtureProfile(backend,
            token: token, sessionId: sessionId, fullName: 'T024 $role'));
    return DisposableSession(token, sessionId,
        (data['user'] as Map<String, dynamic>)['id'] as String);
  }

  Future<T> _request<T>(String stage, Future<T> Function() request) async {
    try {
      return await request();
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      throw StateError(
          'Disposable account $stage failed${status == null ? '' : ' (HTTP $status)'}');
    } catch (_) {
      throw StateError('Disposable account $stage failed');
    }
  }
}
