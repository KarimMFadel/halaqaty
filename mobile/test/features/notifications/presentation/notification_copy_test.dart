import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_copy.dart';

void main() {
  const fallbackTitle = 'Server generic title';
  const fallbackBody = 'Server generic body';

  test('the full contract type matrix resolves Arabic-first copy', () {
    for (final type in const [
      'session_reminder',
      'group_message',
      'private_message',
      'grade_posted',
      'circle_invitation',
      'queue_next_soon',
      'queue_your_turn',
      'student_joined_circle',
      'circle_archived',
      'session_started',
      'session_ended',
      'excuse_requested',
      'excuse_decided',
      'ownership_transfer_requested',
      'ownership_transfer_decided',
      'circle_join_requested',
      'circle_join_resolved',
      'circle_takeover_available',
      'circle_reopened',
      'report_received',
      'account_warning',
    ]) {
      final copy = resolveNotificationCopy(
        type: type,
        sourceRefType: 'session',
        fallbackTitle: fallbackTitle,
        fallbackBody: fallbackBody,
        isArabic: true,
      );
      expect(copy.title, isNotEmpty, reason: 'type $type has Arabic copy');
      expect(copy.body, isNotEmpty);
      expect(copy.title, isNot(fallbackTitle),
          reason: 'Arabic display copy is primary, not the server fallback');
    }
  });

  test('the removed student_joined_session type has no copy (FR-013)', () {
    for (final isArabic in [true, false]) {
      final copy = resolveNotificationCopy(
        type: 'student_joined_session',
        sourceRefType: 'session',
        fallbackTitle: fallbackTitle,
        fallbackBody: fallbackBody,
        isArabic: isArabic,
      );
      expect(copy.title, fallbackTitle);
      expect(copy.body, fallbackBody);
    }
  });

  test('specific Arabic copy is keyed by type (sample values)', () {
    expect(
      resolveNotificationCopy(
        type: 'queue_your_turn',
        sourceRefType: 'queue',
        fallbackTitle: fallbackTitle,
        fallbackBody: fallbackBody,
        isArabic: true,
      ).title,
      'جاء دورك في التلاوة',
    );
    expect(
      resolveNotificationCopy(
        type: 'student_joined_circle',
        sourceRefType: 'circle',
        fallbackTitle: fallbackTitle,
        fallbackBody: fallbackBody,
        isArabic: true,
      ).title,
      'انضم عضو جديد إلى حلقتك',
    );
  });

  test('an excuse notice tells neither the name, the reason nor the decision',
      () {
    for (final (type, arabic, english) in [
      ('excuse_requested', 'طلب عذر جديد', 'An excuse was submitted'),
      (
        'excuse_decided',
        'هناك تحديث على طلب العذر',
        'Your excuse request was updated'
      ),
    ]) {
      for (final isArabic in [true, false]) {
        final copy = resolveNotificationCopy(
          type: type,
          sourceRefType: 'excuse_request',
          fallbackTitle: fallbackTitle,
          fallbackBody: fallbackBody,
          isArabic: isArabic,
        );
        expect(copy.title, isArabic ? arabic : english);
        expect('${copy.title} ${copy.body}',
            isNot(matches('مقبول|مرفوض|[Aa]ccepted|[Rr]ejected')));
      }
    }
  });

  test('English rendering uses the English fallback strings', () {
    final copy = resolveNotificationCopy(
      type: 'session_started',
      sourceRefType: 'session',
      fallbackTitle: fallbackTitle,
      fallbackBody: fallbackBody,
      isArabic: false,
    );
    expect(copy.title, 'The session started');
    expect(copy.body, 'The circle session has started; you can join.');
  });

  test(
    'unknown/future types fall back to the server title/body verbatim',
    () {
      final copy = resolveNotificationCopy(
        type: 'future_event',
        sourceRefType: 'session',
        fallbackTitle: fallbackTitle,
        fallbackBody: fallbackBody,
        isArabic: true,
      );
      expect(copy.title, fallbackTitle);
      expect(copy.body, fallbackBody);
    },
  );
}
