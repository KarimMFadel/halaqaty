import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_controllers.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_reason.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';

/// Text shared by the student's and the staff's excuse screens.
extension ExcuseLabels on ProgressLabels {
  String excuseStatus(ExcuseStatus status) => switch (status) {
        ExcuseStatus.pending => text('قيد المراجعة', 'Under review'),
        ExcuseStatus.approved => text('مقبول', 'Accepted'),
        ExcuseStatus.rejected => text('غير مقبول', 'Not accepted'),
        ExcuseStatus.unknown => unknownValueLabel(rtl),
      };

  /// The status beside an attendance status, where it must name the excuse.
  String excuseBesideAttendance(ExcuseSummary excuse) => !excuse.isApplicable
      ? text('عذر مغلق', 'Excuse closed')
      : switch (excuse.status) {
          ExcuseStatus.pending =>
            text('عذر قيد المراجعة', 'Excuse under review'),
          ExcuseStatus.approved => text('عذر مقبول', 'Excuse accepted'),
          ExcuseStatus.rejected => text('عذر غير مقبول', 'Excuse not accepted'),
          ExcuseStatus.unknown =>
            text('حالة العذر غير معروفة', 'Excuse status unknown'),
        };

  /// A request about a cancelled or moved session is closed in any status.
  ({IconData icon, String label, bool isWaiting}) excuseChip(
          ExcuseSummary excuse) =>
      excuse.isApplicable
          ? (
              icon: switch (excuse.status) {
                ExcuseStatus.pending => Icons.hourglass_empty,
                ExcuseStatus.approved => Icons.check,
                ExcuseStatus.rejected => Icons.remove_circle_outline,
                ExcuseStatus.unknown => Icons.help_outline,
              },
              label: excuseStatus(excuse.status),
              isWaiting: excuse.status == ExcuseStatus.pending,
            )
          : (
              icon: Icons.event_busy_outlined,
              label: text('طلب مغلق', 'Closed'),
              isWaiting: false,
            );

  String sessionTime(DateTime? startsAt) => startsAt == null
      ? text('جلسة لم تبدأ بعد', 'A session that has not started')
      : dateTime(startsAt);

  String get reasonTitle => text('سبب العذر', 'Reason');

  String reasonOf(ExcuseRequest request) =>
      request.reason ??
      text('السبب لم يعد متاحًا', 'The reason is no longer available');

  String studentEffect(ExcuseRequest request) {
    if (!request.isApplicable) {
      return text('أُلغيت الجلسة أو تغيّر موعدها، فلم يعد الطلب مطلوبًا.',
          'The session was cancelled or moved, so this request no longer applies.');
    }
    return switch (request.status) {
      ExcuseStatus.pending => text('لا يتغير حضورك قبل القرار.',
          'Your attendance does not change before a decision.'),
      ExcuseStatus.rejected => text(
          'يمكنك إرسال توضيح جديد، وسيعود الطلب إلى المراجعة.',
          'You can send a new explanation, and the request returns to review.'),
      ExcuseStatus.approved => switch (request.attendanceStatus) {
          null => text('إذا غبت عن الجلسة، سيُسجَّل غيابك بعذر.',
              'If you miss the session, it will be recorded as excused.'),
          AttendanceStatus.excused =>
            text('سُجّل غيابك بعذر.', 'Your absence is recorded as excused.'),
          AttendanceStatus.present || AttendanceStatus.late => text(
              'حضرت الجلسة، فبقي حضورك كما هو.',
              'You attended, so your attendance stays as it is.'),
          final status => _recordedAttendance(status),
        },
      ExcuseStatus.unknown => _unknownRequest,
    };
  }

  /// What the decision in effect does to the attendance, for staff.
  String staffEffect(ExcuseRequest request) {
    if (request.status == ExcuseStatus.unknown) return _unknownRequest;
    final attendance = request.attendanceStatus;
    if (request.status != ExcuseStatus.approved) {
      return attendance == null
          ? text('لن يغيّر العذر تسجيل الحضور.',
              'The excuse will not change the attendance.')
          : _recordedAttendance(attendance);
    }
    return switch (attendance) {
      null => text('إذا غاب الطالب، سيُسجَّل غيابه بعذر.',
          'If the student is absent, it will be recorded as excused.'),
      AttendanceStatus.excused =>
        text('سُجّل الغياب بعذر.', 'The absence is recorded as excused.'),
      AttendanceStatus.present || AttendanceStatus.late => text(
          'حضر الطالب، فبقي حضوره كما هو.',
          'The student attended, so the attendance stays as it is.'),
      AttendanceStatus.absent ||
      AttendanceStatus.unknown =>
        _recordedAttendance(attendance),
    };
  }

  String get _unknownRequest => text(
      'حالة هذا الطلب غير معروفة في هذه النسخة. حدّث التطبيق لتراها.',
      'The state of this request is unknown to this version. Update the app to see it.');

  String _recordedAttendance(AttendanceStatus status) =>
      '${text('الحضور المسجل', 'Recorded attendance')}: '
      '${attendanceStatusLabel(status, rtl)}';

  /// Why the student's text was not saved. The text is still in the form.
  String sendFailure(ExcuseFailure failure) => switch (failure) {
        ExcuseFailure.network => text(
            'لم يتأكد إرسال العذر. النص محفوظ هنا ما دامت الشاشة مفتوحة. '
                'تحقق من الاتصال ثم أرسله مرة أخرى.',
            'Sending is not confirmed. Your text stays here while this screen '
                'is open. Check your connection, then send it again.'),
        ExcuseFailure.forbidden => text(
            'لا يمكنك إرسال عذر في هذه الحلقة الآن. قد تكون مؤرشفة، أو لم تعد '
                'طالبًا فيها.',
            'You cannot send an excuse in this circle now. It may be archived, '
                'or you may no longer be its student.'),
        ExcuseFailure.missing => text('لم تعد هذه الجلسة تقبل عذرًا.',
            'This session no longer accepts an excuse.'),
        ExcuseFailure.conflict => text(
            'تغيّر هذا الطلب منذ فتحته. راجع حالته قبل الإرسال.',
            'This request changed since you opened it. Check its status before '
                'sending.'),
        ExcuseFailure.closed => text(
            'لم يعد إرسال عذر أو تعديله ممكنًا. قد تكون الحلقة مؤرشفة.',
            'The excuse can no longer be sent or edited. The circle may be '
                'archived.'),
        ExcuseFailure.invalid => text(
            'لم يُقبل النص. اكتب سببًا لا يزيد على $maxExcuseReasonLength حرف.',
            'The text was not accepted. Write a reason of up to '
                '$maxExcuseReasonLength characters.'),
        ExcuseFailure.rateLimited => tooManyRequests,
        ExcuseFailure.unknown => text(
            'تعذر الإرسال. النص محفوظ هنا. حاول مرة أخرى.',
            'Could not send. Your text is still here. Try again.'),
      };

  /// Why the reviewer's decision was not saved.
  String decisionFailure(ExcuseFailure failure) => switch (failure) {
        ExcuseFailure.network => text(
            'لم يتأكد تسجيل القرار. تحقق من الاتصال ثم اختره مرة أخرى.',
            'The decision is not confirmed. Check your connection, then choose '
                'it again.'),
        ExcuseFailure.forbidden => text('لا يمكنك تسجيل قرار في هذا الطلب.',
            'You cannot record a decision on this request.'),
        ExcuseFailure.conflict => text(
            'تغيّر هذا الطلب منذ فتحته. راجعه ثم اختر القرار.',
            'This request changed since you opened it. Review it, then '
                'choose.'),
        ExcuseFailure.closed => text(
            'لم يعد تسجيل قرار ممكنًا. قد تكون الحلقة مؤرشفة.',
            'A decision can no longer be recorded. The circle may be '
                'archived.'),
        ExcuseFailure.rateLimited => tooManyRequests,
        ExcuseFailure.missing ||
        ExcuseFailure.invalid ||
        ExcuseFailure.unknown =>
          text('تعذر تسجيل القرار. حاول مرة أخرى.',
              'Could not record the decision. Try again.'),
      };
}
