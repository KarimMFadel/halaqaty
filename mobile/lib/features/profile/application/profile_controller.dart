import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/app/app_locale_controller.dart';
import 'package:halaqaty_mobile/core/error_text.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

class ProfileState {
  const ProfileState({
    this.profile,
    this.isLoading = false,
    this.isSaving = false,
    this.errorMessage,
    this.fieldErrors = const {},
    this.isBelowMinimumAge = false,
  });

  final ProfileUser? profile;
  final bool isLoading;
  final bool isSaving;
  final String? errorMessage;
  final Map<String, String> fieldErrors;

  /// The last save was refused because the person is under 13 (OQ-069).
  final bool isBelowMinimumAge;

  ProfileState copyWith({
    ProfileUser? profile,
    bool? isLoading,
    bool? isSaving,
    String? errorMessage,
    Map<String, String>? fieldErrors,
    bool? isBelowMinimumAge,
    bool clearErrorMessage = false,
    bool clearFieldErrors = false,
  }) {
    return ProfileState(
      profile: profile ?? this.profile,
      isLoading: isLoading ?? this.isLoading,
      isSaving: isSaving ?? this.isSaving,
      errorMessage:
          clearErrorMessage ? null : (errorMessage ?? this.errorMessage),
      fieldErrors:
          clearFieldErrors ? const {} : (fieldErrors ?? this.fieldErrors),
      isBelowMinimumAge: isBelowMinimumAge ?? this.isBelowMinimumAge,
    );
  }
}

/// The server's refusal of a date of birth under 13 (OQ-069, ADR-040).
const belowMinimumAgeCode = 'ERR_BELOW_MINIMUM_AGE';

typedef ReadAuthState = AuthState Function();
typedef Logout = Future<void> Function();

class ProfileController extends StateNotifier<ProfileState> {
  ProfileController({
    required ProfileApiClient apiClient,
    required FirebaseAuth firebaseAuth,
    required ReadAuthState readAuthState,
    required Logout logout,
    void Function(ProfileUser)? onProfileSaved,
  })  : _apiClient = apiClient,
        _firebaseAuth = firebaseAuth,
        _readAuthState = readAuthState,
        _logout = logout,
        _onProfileSaved = onProfileSaved,
        super(const ProfileState());

  final ProfileApiClient _apiClient;
  final FirebaseAuth _firebaseAuth;
  final ReadAuthState _readAuthState;
  final Logout _logout;
  final void Function(ProfileUser)? _onProfileSaved;

  Future<void> loadProfile() async {
    final sessionId = _readAuthState().sessionId;
    state = state.copyWith(
      isLoading: true,
      clearErrorMessage: true,
      clearFieldErrors: true,
    );

    try {
      final credentials = await _loadCredentials();
      if (!mounted) return;
      if (credentials == null) {
        state = state.copyWith(
          isLoading: false,
          errorMessage: sessionMissingErrorKey,
        );
        return;
      }

      final profile = await _apiClient.getMe(
        firebaseIdToken: credentials.token,
        sessionId: credentials.sessionId,
      );
      if (!mounted) return;
      state = state.copyWith(profile: profile, isLoading: false);
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        if (_isStillIn(sessionId)) await _logout();
        if (!mounted) return;
        state = state.copyWith(
          isLoading: false,
          errorMessage: sessionMissingErrorKey,
        );
        return;
      }
      if (!mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: requestErrorKey(e),
      );
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: e.code);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(isLoading: false, errorMessage: unknownErrorKey);
    }
  }

  /// Saves [request]. The reply is applied even when the person has already
  /// left the screen.
  Future<bool> updateProfile({
    required UpdateProfileRequest request,
  }) async {
    final sessionId = _readAuthState().sessionId;
    state = state.copyWith(
      isSaving: true,
      clearErrorMessage: true,
      clearFieldErrors: true,
      isBelowMinimumAge: false,
    );

    try {
      final credentials = await _loadCredentials();
      if (credentials == null) {
        if (!mounted) return false;
        state = state.copyWith(
          isSaving: false,
          errorMessage: sessionMissingErrorKey,
        );
        return false;
      }

      final profile = await _apiClient.updateMe(
        firebaseIdToken: credentials.token,
        sessionId: credentials.sessionId,
        request: request,
      );
      if (_isStillIn(sessionId)) _onProfileSaved?.call(profile);
      if (!mounted) return true;
      state = state.copyWith(
        profile: profile,
        isSaving: false,
        clearErrorMessage: true,
        clearFieldErrors: true,
      );
      return true;
    } on DioException catch (e) {
      if (e.response?.statusCode == 401) {
        if (_isStillIn(sessionId)) await _logout();
        if (!mounted) return false;
        state = state.copyWith(
          isSaving: false,
          errorMessage: sessionMissingErrorKey,
        );
        return false;
      }
      if (!mounted) return false;
      if (e.response?.statusCode == 422 &&
          _extractErrorCode(e) == belowMinimumAgeCode) {
        // The screen says it gently; nothing was stored.
        state = state.copyWith(isSaving: false, isBelowMinimumAge: true);
        return false;
      }
      final fieldErrors = _extractFieldErrors(e);
      state = state.copyWith(
        isSaving: false,
        errorMessage: requestErrorKey(e),
        fieldErrors: fieldErrors,
      );
      return false;
    } on FirebaseAuthException catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: e.code);
      return false;
    } catch (e) {
      if (!mounted) return false;
      state = state.copyWith(isSaving: false, errorMessage: unknownErrorKey);
      return false;
    }
  }

  /// A late reply must not touch the session of whoever signed in next.
  bool _isStillIn(String? sessionId) => _readAuthState().sessionId == sessionId;

  Future<_ProfileCredentials?> _loadCredentials() async {
    final firebaseUser = _firebaseAuth.currentUser;
    final sessionId = _readAuthState().sessionId;
    if (firebaseUser == null || sessionId == null) {
      return null;
    }
    final token = await firebaseUser.getIdToken();
    if (token == null || token.isEmpty) {
      return null;
    }
    return _ProfileCredentials(token: token, sessionId: sessionId);
  }

  String? _extractErrorCode(DioException e) =>
      _errorBody(e)?['code'] as String?;

  Map<String, dynamic>? _errorBody(DioException e) {
    final data = e.response?.data;
    if (data is! Map<String, dynamic>) {
      return null;
    }
    final error = data['error'];
    return error is Map<String, dynamic> ? error : null;
  }

  Map<String, String> _extractFieldErrors(DioException e) {
    final data = e.response?.data;
    if (data is! Map<String, dynamic>) {
      return const {};
    }
    final error = data['error'];
    if (error is! Map<String, dynamic>) {
      return const {};
    }
    final fields = error['fields'];
    if (fields is! Map) {
      return const {};
    }
    final mapped = <String, String>{};
    for (final entry in fields.entries) {
      final key = entry.key;
      final value = entry.value;
      if (key is String && value is String) {
        mapped[key] = value;
      }
    }
    return mapped;
  }
}

class _ProfileCredentials {
  const _ProfileCredentials({
    required this.token,
    required this.sessionId,
  });

  final String token;
  final String sessionId;
}

final profileControllerProvider =
    StateNotifierProvider.autoDispose<ProfileController, ProfileState>((ref) {
  // A reply can arrive after the screen, and this provider, are gone.
  final container = ref.container;
  return ProfileController(
    apiClient: ref.watch(profileApiClientProvider),
    firebaseAuth: ref.watch(firebaseAuthProvider),
    readAuthState: () => container.read(authControllerProvider),
    logout: () => container.read(authControllerProvider.notifier).logout(),
    onProfileSaved: (profile) {
      container.read(authControllerProvider.notifier).applySavedProfile(
            timezone: profile.timezone,
            birthYear: profile.birthYear,
          );
      container
          .read(appLocaleControllerProvider.notifier)
          .applyProfileLanguage(profile.preferredLanguage);
    },
  );
});
