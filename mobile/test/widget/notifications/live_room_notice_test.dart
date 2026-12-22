import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_destination.dart';

void main() {
  NotificationItem notice(String sourceType) => NotificationItem(
        id: 'notice-1',
        type: 'queue_your_turn',
        title: '',
        body: '',
        source: NotificationSourceRef(type: sourceType, id: 'session-1'),
        createdAt: DateTime.utc(2026),
        isRead: false,
      );

  for (final (name, item, about) in [
    ('a notice about a session names it', notice('session'), 'session-1'),
    ('a notice about anything else names none', notice('recitation_log'), null),
    ('a notice that could not be read names none', null, null),
  ]) {
    test(name, () async {
      String? asked = 'not asked';
      final result = await leaveLiveRoomForNotice(({aboutSessionId}) async {
        asked = aboutSessionId;
        return false;
      }, item);
      expect(asked, about);
      expect(result, isFalse, reason: 'the answer is passed on');
    });
  }
}
