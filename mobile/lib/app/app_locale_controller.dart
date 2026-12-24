import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';

/// Platform locale as a provider so widget tests can pin it.
final platformLocaleProvider = Provider<Locale>((ref) {
  return WidgetsBinding.instance.platformDispatcher.locale;
});

/// The languages the app speaks, Arabic first.
const appSupportedLocales = [Locale('ar'), Locale('en')];

/// Owns the normalized `ar`/`en` UI locale (FR-029). Registration selection
/// applies immediately; profile load/save replaces it; logout restores the
/// platform fallback. Unsupported or missing values normalize to `ar`.
///
/// The profile language is kept on the device until logout, so a signed-in
/// person sees their own language from the start, also while offline.
class AppLocaleController extends StateNotifier<Locale> {
  AppLocaleController({
    required Locale Function() readPlatformLocale,
    required FlutterSecureStorage storage,
  })  : _readPlatformLocale = readPlatformLocale,
        _storage = storage,
        super(normalize(readPlatformLocale())) {
    unawaited(_restoreRemembered());
  }

  static const _storageKey = 'halaqaty_profile_language';

  final Locale Function() _readPlatformLocale;
  final FlutterSecureStorage _storage;
  bool _isDecided = false;

  Future<void> _restoreRemembered() async {
    try {
      final language = await _storage.read(key: _storageKey);
      if (language != null && !_isDecided && mounted) {
        state = normalize(Locale(language));
      }
    } catch (_) {
      // Without the remembered value the platform language stays until the
      // profile loads.
    }
  }

  Future<void> _remember(String? language) async {
    try {
      // A null value deletes the key.
      await _storage.write(key: _storageKey, value: language);
    } catch (_) {
      // Only the language of the next start depends on it.
    }
  }

  /// Normalizes any locale to `ar` or `en`; unsupported/missing → `ar`.
  static Locale normalize(Locale? locale) {
    return switch (locale?.languageCode) {
      'en' => const Locale('en'),
      _ => const Locale('ar'),
    };
  }

  /// Applies the registration language choice immediately.
  void selectLanguage(String languageCode) {
    _isDecided = true;
    state = normalize(Locale(languageCode));
  }

  /// Applies a loaded/saved profile `preferred_language` (null-safe).
  void applyProfileLanguage(String? preferredLanguage) {
    state = normalize(
      preferredLanguage == null ? null : Locale(preferredLanguage),
    );
    _isDecided = true;
    unawaited(_remember(state.languageCode));
  }

  /// Restores the platform-derived fallback after logout.
  void restorePlatformFallback() {
    _isDecided = true;
    state = normalize(_readPlatformLocale());
    unawaited(_remember(null));
  }
}

final appLocaleControllerProvider =
    StateNotifierProvider<AppLocaleController, Locale>((ref) {
  final platformLocale = ref.watch(platformLocaleProvider);
  return AppLocaleController(
    readPlatformLocale: () => platformLocale,
    storage: ref.watch(flutterSecureStorageProvider),
  );
});
