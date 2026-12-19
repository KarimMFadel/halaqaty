import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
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
/// access again.
NotificationOpening openNotificationDestination(
  GoRouter router,
  NotificationItem notification, {
  required bool isInLiveRoom,
}) {
  final source = notification.source;
  switch (notification.type) {
    case 'circle_invitation':
      router.go('/my-invitations');
      return NotificationOpening.opened;
    case 'grade_posted' when source.type == 'recitation_log':
      // Covering a live room would close its microphone and hide a request to
      // speak until it expires. The grade stays in the notification list.
      if (isInLiveRoom) return NotificationOpening.heldByLiveRoom;
      // Pushed, so Back returns to the notification list or whatever the push
      // notice interrupted.
      router.push(recitationPath(notificationProgressPath, source.id));
      return NotificationOpening.opened;
    default:
      return NotificationOpening.noDestination;
  }
}
