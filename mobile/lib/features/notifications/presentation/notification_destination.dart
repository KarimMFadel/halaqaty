import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';

/// Opens the screen [notification] is about. Returns false when it has none,
/// so the caller chooses where to go.
///
/// The target screen loads its content through the normal API, which checks
/// access again.
bool openNotificationDestination(
  GoRouter router,
  NotificationItem notification, {
  required bool isInLiveRoom,
}) {
  final source = notification.source;
  switch (notification.type) {
    case 'circle_invitation':
      router.go('/my-invitations');
      return true;
    case 'grade_posted' when source.type == 'recitation_log':
      // Covering a live room would close its microphone and hide a request to
      // speak until it expires. The grade stays in the notification list.
      if (isInLiveRoom) return true;
      // Pushed, so Back returns to the notification list or whatever the push
      // notice interrupted.
      router.push(recitationPath(notificationProgressPath, source.id));
      return true;
    default:
      return false;
  }
}
