import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_routes.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/ownership_request_screen.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/application/warning_providers.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/profile/application/account_closure_controller.dart';
import 'package:halaqaty_mobile/features/profile/presentation/account_closure_screen.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';

/// Opens the screen [notification] is about.
///
/// The target screen loads its content through the normal API, which checks
/// access again. [invalidate] drops what an open screen loaded before the
/// notice, so that the target does not show it. The caller first leaves a live
/// room through [leaveLiveRoomForNotice]. Returns false when the notice has no
/// screen, so the caller chooses where to go.
bool openNotificationDestination(
  GoRouter router,
  NotificationItem notification, {
  required void Function(ProviderOrFamily provider) invalidate,
}) {
  if (notification.type == 'circle_invitation') {
    router.push('/my-invitations');
    return true;
  }
  // The answer to a join request: My circles shows the circle when it was
  // accepted, and no longer shows the request either way.
  if (notification.type == 'circle_join_resolved') {
    invalidate(myCirclesRefreshProvider);
    router.go('/circles');
    return true;
  }
  final path = _recordPath(notification);
  if (path == null) return false;
  switch (notification.type) {
    // The next assignment shows under the grade.
    case 'grade_posted':
      invalidate(myAssignmentsProvider);
    case 'ownership_transfer_requested':
      invalidate(myOwnershipTransfersProvider);
    case 'ownership_transfer_decided':
      invalidate(accountClosureStatusProvider);
    case 'circle_join_requested':
      invalidate(circleJoinRequestsProvider(notification.source.id));
    case 'circle_archived' || 'circle_takeover_available' || 'circle_reopened':
      invalidate(circleDetailProvider(notification.source.id));
    case 'report_received':
      invalidate(staffReportProvider(notification.source.id));
    case 'account_warning':
      invalidate(myWarningsProvider);
  }
  // Pushed, so Back returns to the notification list or whatever the push
  // notice interrupted.
  router.push(path);
  return true;
}

/// Asks to leave a live room before a tapped notice opens anything. Returns
/// false when the person stays, also because the notice is about that session.
Future<bool> leaveLiveRoomForNotice(
    Future<bool> Function({String? aboutSessionId}) leaveLiveRoom,
    NotificationItem? notification) {
  final source = notification?.source;
  return leaveLiveRoom(
      aboutSessionId: source?.type == 'session' ? source?.id : null);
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
    ('circle_join_requested', 'circle') => joinRequestsPath(source.id),
    // Archived circles are not in My circles, so the notice opens the circle,
    // where staff may take it over once its owner cannot manage it (T149).
    (
      'circle_archived' || 'circle_takeover_available' || 'circle_reopened',
      'circle'
    ) =>
      circleDetailPath(source.id),
    ('report_received', 'report') => staffReportPath(source.id),
    ('account_warning', 'account_action') => myWarningsPath,
    _ => null,
  };
}
