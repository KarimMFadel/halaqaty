import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_routes.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';

/// What happened to a tapped notification.
enum NotificationOpening {
  opened,

  /// Kept closed so that it does not cover a live room.
  heldByLiveRoom,

  /// It has no screen, so the caller chooses where to go.
  noDestination,
}

/// Opens the screen [notification] is about.
///
/// The target screen loads its content through the normal API, which checks
/// access again. [invalidate] drops what an open screen loaded before the
/// notice, so that the target does not show it.
NotificationOpening openNotificationDestination(
  GoRouter router,
  NotificationItem notification, {
  required bool isInLiveRoom,
  required void Function(ProviderOrFamily provider) invalidate,
}) {
  if (notification.type == 'circle_invitation') {
    router.go('/my-invitations');
    return NotificationOpening.opened;
  }
  final path = _recordPath(notification);
  if (path == null) return NotificationOpening.noDestination;
  // Covering a live room would close its microphone and hide a request to
  // speak until it expires. The notice stays in the notification list.
  if (isInLiveRoom) return NotificationOpening.heldByLiveRoom;
  switch (notification.type) {
    case 'ownership_transfer_requested':
      invalidate(myOwnershipTransfersProvider);
    case 'ownership_transfer_decided':
      invalidate(accountClosureStatusProvider);
  }
  // Pushed, so Back returns to the notification list or whatever the push
  // notice interrupted.
  router.push(path);
  return NotificationOpening.opened;
}

/// Where the one record named by [notification] is shown.
String? _recordPath(NotificationItem notification) {
  final source = notification.source;
  return switch ((notification.type, source.type)) {
    ('grade_posted', 'recitation_log') =>
      recitationPath(notificationProgressPath, source.id),
    ('excuse_requested', 'excuse_request') => excuseReviewPath(source.id),
    ('excuse_decided', 'excuse_request') => excusePath(source.id),
    ('ownership_transfer_requested', 'ownership_transfer') =>
      ownershipRequestPath(source.id),
    // The owner's own circles show what the answer was.
    ('ownership_transfer_decided', 'ownership_transfer') => accountClosurePath,
    _ => null,
  };
}
