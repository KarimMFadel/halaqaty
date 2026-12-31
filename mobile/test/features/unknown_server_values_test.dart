import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_labels.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

import '../helpers/fake_moderation_server.dart';

/// A value that only a newer version of the app would know.
const _new = 'added_later';
const _date = '2026-12-31T10:00:00Z';

void main() {
  group('a value this version does not know is read as unknown:', () {
    test('the role of a member, an invitation, a change and a participant', () {
      expect(
          CircleMember.fromJson(const {
            'user_id': 'u',
            'display_name': 'Ali',
            'role': _new,
            'joined_at': _date,
          }).role,
          CircleRole.unknown);
      expect(
          CircleInvitation.fromJson(const {
            'id': 'i',
            'circle_id': 'c',
            'inviter_user_id': 'u',
            'recipient_user_id': 'r',
            'role': _new,
            'state': 'pending',
            'created_at': _date,
          }).role,
          CircleRole.unknown);
      expect(
          CircleRoleAssignmentResponse.fromJson(
              const {'circle_id': 'c', 'user_id': 'u', 'role': _new}).role,
          CircleRole.unknown);
      expect(
          SessionParticipant.fromJson(const {
            'user_id': 'u',
            'display_name': 'Ali',
            'role': _new,
          }).role,
          CircleRole.unknown);
    });

    test('the state of an ownership request', () {
      expect(
          OwnershipTransfer.fromJson(const {
            'id': 't',
            'circle_id': 'c',
            'circle_name': 'Fajr',
            'from_user_id': 'a',
            'from_display_name': 'A',
            'to_user_id': 'b',
            'to_display_name': 'B',
            'state': _new,
            'expires_at': _date,
          }).state,
          OwnershipTransferState.unknown);
    });

    test('an attendance status', () {
      final record = AttendanceRecord.fromJson(const {
        'session_id': 's',
        'user_id': 'u',
        'display_name': 'Ali',
        'status': _new,
        'source': 'system',
      });
      expect(record.status, AttendanceStatus.unknown);
      expect(attendanceStatusLabel(record.status, true), 'غير معروف');
      expect(attendanceStatusLabel(record.status, false), 'Unknown');
    });

    test('an excuse, its decision and its attendance', () {
      final request = ExcuseRequest.fromJson(_excuse(status: _new));
      expect(request.status, ExcuseStatus.unknown);
      expect(request.attendanceStatus, AttendanceStatus.unknown);
      expect(request.decisions.single.decision, ExcuseStatus.unknown);
      expect(request.canEdit, isFalse);
      for (final (rtl, word) in [(true, 'غير معروفة'), (false, 'unknown')]) {
        final labels = _labels(rtl: rtl);
        expect(labels.excuseChip(request.summary).isWaiting, isFalse);
        // Nothing is promised about a state this version cannot read.
        expect(labels.studentEffect(request), contains(word));
        expect(labels.staffEffect(request), contains(word));
      }
    });

    test('the excuse in one calendar item, without losing the month', () {
      final item = CalendarItem.fromJson(const {
        'occurrence_key': 'k',
        'circle_id': 'c',
        'circle_name': 'Fajr',
        'title': 'Review',
        'starts_at': _date,
        'ends_at': _date,
        'planning_timezone': 'Africa/Cairo',
        'state': _new,
        'viewer_role': _new,
        'excuse_request': {'id': 'e', 'status': _new},
      });
      expect(item.excuse!.status, ExcuseStatus.unknown);
    });

    test('a message type, without losing the page around it', () {
      final page = ChatMessagePage.fromJson({
        'data': [
          _message('1', type: _new),
          _message('2', type: 'text', delivery: _new),
          _message('3', type: 'text'),
        ],
        'has_more': false,
      });
      expect(page.messages.map((m) => m.type), [
        ChatMessageType.unknown,
        ChatMessageType.text,
        ChatMessageType.text,
      ]);
      // The server has it, so it was delivered at least.
      expect(page.messages[1].deliveryStatus, ChatDeliveryStatus.delivered);
    });

    test('everything in a report about a person', () {
      final report = StaffReport.fromJson({
        ...reportJson('r1'),
        'target': _new,
        'reporter_role': _new,
        'outcome': _new,
        'message': {'type': _new, 'sent_at': _date, 'deleted': false},
        'history': [
          {
            'id': 'a',
            'kind': _new,
            'reason': _new,
            'explanation': 'why',
            'created_at': _date,
            'counts': true,
            'from_this_report': false,
          }
        ],
      });
      expect(report.target, ReportTarget.unknown);
      expect(report.reporterRole, ReporterRole.unknown);
      expect(report.outcome, ReportOutcome.unknown);
      expect(report.message!.type, ReportedMessageType.unknown);
      expect(report.history.single.kind, AccountActionKind.unknown);
      const words = ModerationLabels(false);
      expect({
        words.target(report.target),
        words.reporterRole(report.reporterRole),
        words.sentBy(report.reporterRole!),
        words.outcome(report.outcome!),
        words.actionKind(report.history.single.kind),
        words.reason(report.history.single.reason),
      }, {
        'Unknown'
      });
    });
  });

  test('only a known teacher or supervisor counts as staff', () {
    expect(CircleRole.values.where((role) => role.isStaff),
        [CircleRole.supervisor, CircleRole.teacher]);
    expect(ReporterRole.values.where((role) => role.isStaffOfCircle),
        [ReporterRole.teacher, ReporterRole.supervisor]);
  });

  test('plain values are never shown as the server wrote them', () {
    for (final (rtl, word) in [(true, 'غير معروف'), (false, 'Unknown')]) {
      expect({
        SessionUiLabels.roundTypeLabel(_new, rtl),
        SessionUiLabels.entryStatus(_new, rtl),
        SessionUiLabels.gradeLabel(_new, rtl),
        circleAudienceLabel(_new, rtl),
        circleLanguageLabel(_new, rtl),
      }, {
        word
      });
    }
  });

  test('a request to speak from an unknown role names nobody', () {
    String words(bool rtl) =>
        SessionUiLabels.speakRequest(CircleRole.unknown, rtl,
            isMicrophoneOn: false);
    expect(words(true), 'مطلوب منك التحدث');
    expect(words(false), 'You are asked to speak');
  });
}

ProgressLabels _labels({required bool rtl}) =>
    ProgressLabels(rtl: rtl, timezone: 'UTC');

Map<String, dynamic> _message(String id,
        {required String type, String delivery = 'delivered'}) =>
    {
      'id': id,
      'sender_id': 'u',
      'circle_id': 'c',
      'content': 'hello',
      'message_type': type,
      'sent_at': _date,
      'delivery_status': delivery,
    };

Map<String, dynamic> _excuse({required String status}) => {
      'id': 'e',
      'circle_id': 'c',
      'circle_name': 'Fajr',
      'starts_at': _date,
      'is_applicable': true,
      'attendance_status': status,
      'student_id': 'u',
      'student_name': 'Ali',
      'reason': 'ill',
      'status': status,
      'version': 1,
      'submitted_at': _date,
      'decisions': [
        {'decision': status, 'decided_at': _date, 'decided_by_name': 'T'}
      ],
    };
