import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';

/// The signed-in session whose account has no chosen time zone, with the
/// phone's zone to save for it; null when there is nothing to save. A profile
/// that is not complete yet sends its zone with the completion form.
final _zoneToSaveProvider = Provider<({String sessionId, String zone})?>((ref) {
  final sessionId = ref.watch(authControllerProvider.select((auth) =>
      auth.isAuthenticated &&
              auth.user?.timezone == unchosenTimeZone &&
              !auth.needsProfileCompletion
          ? auth.sessionId
          : null));
  final zone = ref.watch(phoneCityTimeZoneProvider);
  return sessionId == null || zone == null
      ? null
      : (sessionId: sessionId, zone: zone);
});

/// Saves the phone's time zone once for an account that never chose one, so
/// its quiet hours run on the person's own clock (OQ-062). It never replaces a
/// chosen zone. A failure is silent; the next app start tries again.
final phoneTimeZoneSaverProvider = Provider<void>((ref) {
  Future<void> save(({String sessionId, String zone}) wanted) async {
    try {
      final token =
          await ref.read(firebaseAuthProvider).currentUser?.getIdToken();
      // The person may have chosen a zone or signed out meanwhile.
      if (token == null || ref.read(_zoneToSaveProvider) != wanted) return;
      final profile = await ref.read(profileApiClientProvider).updateMe(
            firebaseIdToken: token,
            sessionId: wanted.sessionId,
            request: UpdateProfileRequest(timezone: wanted.zone),
          );
      if (ref.read(_zoneToSaveProvider) != wanted) return;
      ref
          .read(authControllerProvider.notifier)
          .applySavedProfile(timezone: profile.timezone);
    } catch (_) {
      // Nothing on screen depends on it: the calendar already uses the phone.
    }
  }

  ref.listen(_zoneToSaveProvider, (_, wanted) {
    if (wanted != null) unawaited(save(wanted));
  }, fireImmediately: true);
});
