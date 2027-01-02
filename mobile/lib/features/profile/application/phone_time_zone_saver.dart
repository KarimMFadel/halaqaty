import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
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
///
/// The signed-in user is left as it is: screens already use the phone's zone
/// for a person without one, and a new user object would rebuild an open live
/// room or calendar. The next profile read brings the saved zone.
final phoneTimeZoneSaverProvider = Provider<void>((ref) {
  Future<void> save(({String sessionId, String zone}) wanted) async {
    try {
      final token = await ref.read(identityProvider).token();
      if (token == null || ref.read(_zoneToSaveProvider) != wanted) return;
      final api = ref.read(profileApiClientProvider);
      final current =
          await api.getMe(firebaseIdToken: token, sessionId: wanted.sessionId);
      // A zone may have been chosen meanwhile, here or on another device.
      if (current.timezone != unchosenTimeZone ||
          ref.read(_zoneToSaveProvider) != wanted) {
        return;
      }
      await api.updateMe(
        firebaseIdToken: token,
        sessionId: wanted.sessionId,
        request: UpdateProfileRequest(timezone: wanted.zone),
      );
    } catch (_) {
      // Nothing on screen depends on it: the calendar already uses the phone.
    }
  }

  ref.listen(_zoneToSaveProvider, (_, wanted) {
    if (wanted != null) unawaited(save(wanted));
  }, fireImmediately: true);
});
