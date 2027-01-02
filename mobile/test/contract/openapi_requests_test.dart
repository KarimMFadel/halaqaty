import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/data/excuse_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_api_client.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_media_api.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_realtime_client.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/home/data/home_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/data/moderation_api_client.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_realtime_client.dart';
import 'package:halaqaty_mobile/features/notifications/data/notification_repository.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/scheduling/data/calendar_api_client.dart';
import 'package:halaqaty_mobile/features/scheduling/data/schedule_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import '../helpers/openapi_contract.dart';

const _token = 'firebase-token';
const _session = 'backend-session';
const _id = '6f9619ff-8b86-4d01-b42d-00cf4fc964ff';
const _otherId = '7c9e6679-7425-40de-944b-e07fc1f90ae7';
const _key = 'idempotency-key';
const _credentials = (token: _token, sessionId: _session);
const _range = (surahId: 2, fromAyah: 1, toSurahId: 3, toAyah: 5);

/// Known places where the contract and the server disagree, and the app follows
/// the server. Remove each one when the contract is corrected.
const _contractMistakes = {
  // The server accepts no body.
  'POST /circles/{circleId}/sessions: missing body',
  // The server needs the length of a voice note.
  'POST /uploads/voice: unknown field body.duration_seconds',
};

typedef _Requests = List<Future<void> Function()>;

/// Every request the app can send, by area.
const _areas = <String, _Requests Function(RecordingDio)>{
  'sign-in, device, and profile': _accountRequests,
  'circle and invitation': _circleRequests,
  'session': _sessionRequests,
  // The phone run of 2026-12-21 found that a teacher could neither start nor
  // skip a turn, because the controller sent words the server refuses.
  'queue controller': _queueRequests,
  'realtime ticket': _ticketRequests,
  'chat': _chatRequests,
  'chat media': _chatMediaRequests,
  'chat report and block': _chatSafetyRequests,
  'schedule and calendar': _scheduleRequests,
  'attendance and excuse': _attendanceRequests,
  'home': _homeRequests,
  'progress': _progressRequests,
  'notification': _notificationRequests,
  'report review and warning': _moderationRequests,
};

/// The app reads a newer server value as `unknown`, and never sends that.
bool _isKnown(Enum value) => value.name != 'unknown';

void main() {
  final contract = OpenApiContract.load('../docs/contracts/openapi.yaml');

  for (final MapEntry(key: area, value: requests) in _areas.entries) {
    test('$area requests follow openapi.yaml', () async {
      final dio = await _send(requests);
      final problems = {
        for (final request in dio.requests)
          ...contract.problemsOf(request, token: _token, session: _session),
      };
      expect(problems.difference(_contractMistakes), isEmpty);
    });
  }

  test('no request of the app is missing from this file', () async {
    final sentFrom = {
      for (final requests in _areas.values)
        ...(await _send(requests)).callSites,
    };
    expect(requestCallSites().difference(sentFrom), isEmpty);
  });
}

Future<RecordingDio> _send(_Requests Function(RecordingDio) requests) async {
  final dio = RecordingDio();
  for (final send in requests(dio)) {
    final sentBefore = dio.requests.length;
    try {
      await send();
    } catch (_) {
      // The recorder answers almost nothing, so most calls fail after sending.
    }
    expect(dio.requests.length, greaterThan(sentBefore),
        reason: 'Case after request $sentBefore sent nothing');
  }
  return dio;
}

_Requests _homeRequests(RecordingDio dio) =>
    [() => HomeApiClient(dio).home(_credentials)];

_Requests _accountRequests(RecordingDio dio) {
  final auth = AuthApiClient(dio);
  final profile = ProfileApiClient(dio);
  return [
    () => auth.register(
        firebaseIdToken: _token,
        request: const RegisterRequest(
            displayName: 'Student', preferredLanguage: 'ar')),
    () => auth.createSession(
        firebaseIdToken: _token,
        request: const CreateSessionRequest(deviceName: 'Phone')),
    () => auth.reactivate(firebaseIdToken: _token),
    () => auth.deleteClosedAccount(firebaseIdToken: _token),
    () => auth.logout(firebaseIdToken: _token, sessionId: _session),
    () => auth.registerFcmToken(
        firebaseIdToken: _token,
        sessionId: _session,
        token: 'fcm',
        platform: 'android'),
    () => auth.unregisterFcmToken(
        firebaseIdToken: _token, sessionId: _session, token: 'fcm'),
    () => auth.getMe(firebaseIdToken: _token, sessionId: _session),
    () => auth.acceptTerms(
        firebaseIdToken: _token,
        sessionId: _session,
        version: currentTermsVersion),
    () => profile.getMe(firebaseIdToken: _token, sessionId: _session),
    () => profile.updateMe(
        firebaseIdToken: _token,
        sessionId: _session,
        request: const UpdateProfileRequest(
            fullName: 'Full name',
            displayName: 'Name',
            bio: 'Bio',
            country: 'EG',
            preferredLanguage: 'en',
            timezone: 'Africa/Cairo',
            phone: '+201000000000',
            birthDate: '2001-04-17')),
    for (final kind in AccountClosureKind.values)
      () => profile.closeAccount(kind,
          firebaseIdToken: _token,
          sessionId: _session,
          keepName: true,
          archiveCircleIds: [_id]),
    () => profile.closureStatus(firebaseIdToken: _token, sessionId: _session),
  ];
}

_Requests _moderationRequests(RecordingDio dio) {
  final api = ModerationApiClient(dio);
  return [
    for (final status in ReportListStatus.values)
      () => api.reports(_credentials, status: status, cursor: 'next'),
    () => api.report(_credentials, _id),
    () => api.dismiss(_credentials, _id),
    () => api.removeMessage(_credentials, _id),
    for (final decision in BreachDecision.values)
      for (final reason in ModerationReason.values.where(_isKnown))
        () => api.confirmBreach(
            _credentials,
            _id,
            ConfirmedBreach(
                decision: decision,
                reason: reason,
                explanation: 'Explanation',
                removesMessage: true)),
    () => api.reverse(_credentials, _id, note: 'Note'),
    () => api.myWarnings(_credentials),
    () => api.acknowledgeWarning(_credentials, _id),
  ];
}

_Requests _circleRequests(RecordingDio dio) {
  final circles = CircleApiClient(dio);
  return [
    () => circles.getCircle(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.listCircleMembers(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.createCircle(
        idempotencyKey: _id,
        firebaseIdToken: _token,
        sessionId: _session,
        request: const CreateCircleRequest(
            name: 'Circle',
            description: 'Description',
            rules: 'Rules',
            backupSupervisorUserId: _otherId)),
    () => circles.listCircles(firebaseIdToken: _token, sessionId: _session),
    () => circles.discoverCircles(
        firebaseIdToken: _token,
        sessionId: _session,
        query: 'name',
        cursor: 'next'),
    () => circles.joinPublicCircle(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.joinCircleByInvite(
        firebaseIdToken: _token,
        sessionId: _session,
        inviteCode: 'HLQ-7X2KABCDEFGH'),
    for (final role in CircleRole.values.where(_isKnown))
      () => circles.assignMemberRole(
          firebaseIdToken: _token,
          sessionId: _session,
          circleId: _id,
          userId: _otherId,
          request: AssignCircleRoleRequest(role: role)),
    for (final role in [CircleRole.teacher, CircleRole.student])
      () => circles.createCircleInvitation(
          firebaseIdToken: _token,
          sessionId: _session,
          circleId: _id,
          recipientUserId: _otherId,
          role: role),
    () => circles.listCircleInvitations(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.listMyCircleInvitations(
        firebaseIdToken: _token, sessionId: _session),
    () => circles.acceptCircleInvitation(
        firebaseIdToken: _token, sessionId: _session, invitationId: _id),
    () => circles.revokeCircleInvitation(
        firebaseIdToken: _token,
        sessionId: _session,
        circleId: _id,
        invitationId: _otherId),
    () => circles.createOwnershipTransfer(
        firebaseIdToken: _token,
        sessionId: _session,
        circleId: _id,
        recipientUserId: _otherId),
    () => circles.cancelOwnershipTransfer(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.listMyOwnershipTransfers(
        firebaseIdToken: _token, sessionId: _session),
    for (final accepts in [true, false])
      () => circles.answerOwnershipTransfer(
          firebaseIdToken: _token,
          sessionId: _session,
          transferId: _id,
          accepts: accepts),
    () => circles.removeMember(
        firebaseIdToken: _token,
        sessionId: _session,
        circleId: _id,
        userId: _otherId),
    () => circles.refreshInviteCode(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.archiveCircle(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.updateCircle(
        firebaseIdToken: _token,
        sessionId: _session,
        circleId: _id,
        request: const UpdateCircleRequest(
          name: 'Circle',
          description: null,
          rules: 'Rules',
          maxCapacity: 30,
          isPrivate: false,
          genderRestriction: 'unspecified',
          language: 'ar',
          joinPolicy: 'approval',
        )),
    () => circles.setJoinPolicy(
        firebaseIdToken: _token,
        sessionId: _session,
        circleId: _id,
        joinPolicy: 'open'),
    () => circles.listJoinRequests(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    for (final accept in [true, false])
      () => circles.answerJoinRequest(
          firebaseIdToken: _token,
          sessionId: _session,
          circleId: _id,
          requestId: _otherId,
          accept: accept),
    () => circles.listMyJoinRequests(
        firebaseIdToken: _token, sessionId: _session),
    () => circles.cancelMyJoinRequest(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.leaveCircle(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.takeOverCircle(
        firebaseIdToken: _token, sessionId: _session, circleId: _id),
    () => circles.searchUsers(
        firebaseIdToken: _token, sessionId: _session, query: 'name'),
  ];
}

_Requests _sessionRequests(RecordingDio dio) {
  final sessions = SessionApiClient(dio);
  return [
    () => sessions.create(
        idempotencyKey: _id, token: _token, sessionId: _session, circleId: _id),
    () =>
        sessions.start(token: _token, sessionId: _session, liveSessionId: _id),
    () => sessions.join(token: _token, sessionId: _session, liveSessionId: _id),
    () => sessions.list(token: _token, sessionId: _session, circleId: _id),
    () => sessions.participants(
        token: _token, sessionId: _session, liveSessionId: _id),
    () => sessions.setLock(
        token: _token, sessionId: _session, liveSessionId: _id, locked: true),
    () => sessions.end(token: _token, sessionId: _session, liveSessionId: _id),
    () => sessions.leave(
        token: _token,
        sessionId: _session,
        liveSessionId: _id,
        askIfLastManager: true),
    () => sessions.muteAll(
        token: _token, sessionId: _session, liveSessionId: _id),
    () => sessions.muteParticipant(
        token: _token,
        sessionId: _session,
        liveSessionId: _id,
        userId: _otherId),
    () => sessions.requestToSpeak(
        token: _token,
        sessionId: _session,
        liveSessionId: _id,
        userId: _otherId),
    () => sessions.removeParticipant(
        token: _token,
        sessionId: _session,
        liveSessionId: _id,
        userId: _otherId),
  ];
}

/// The words come from the real controller, never from this file.
_Requests _queueRequests(RecordingDio dio) {
  dio.answers['/queue'] = _queue;
  final realtime = WebSocketRealtimeSessionClient(dio);
  addTearDown(realtime.dispose);
  QueueController controller({required bool isManager}) {
    final queue = QueueController(QueueApiClient(dio), () async => _credentials,
        realtime: realtime, isManager: isManager);
    addTearDown(queue.dispose);
    return queue;
  }

  final teacher = controller(isManager: true);
  final student = controller(isManager: false);
  return [
    () => teacher.connect(_id, listenRealtime: false),
    () => student.connect(_id, listenRealtime: false),
    () => teacher.prepareRound(
        roundType: 'revision',
        range: _range,
        gradingRequired: true,
        studentOrder: [_otherId]),
    teacher.advance,
    () => teacher.startEntry(_id),
    () => teacher.skipEntry(_id),
    () => teacher.completeEntry(
        entryId: _id, grade: 'good', notes: 'Note', recitedRange: _range),
    () => teacher.correctGrade(entryId: _id, grade: 'good', notes: 'Note'),
    () => teacher.correctGrade(entryId: _id, clearNotes: true),
    for (final approve in [true, false])
      () => teacher.answerOptOut(_id, approve: approve),
    () => teacher.reorder([_otherId]),
    () => teacher.reorder([_otherId], expectedVersion: 2, roundId: _otherId),
    () => teacher.moveEntry(_id, 1),
    () => teacher.updatePolicy(
        population: 'all_active_students',
        unfinishedFinalization: 'preserve_last_state',
        optOut: 'auto_approve',
        gradeVisibility: 'all_participants',
        gradeCorrection: 'immutable'),
    teacher.finishRound,
    student.requestOptOut,
  ];
}

_Requests _ticketRequests(RecordingDio dio) {
  final session = WebSocketRealtimeSessionClient(dio);
  final chat = WebSocketChatRealtimeClient(dio);
  final notifications = WebSocketNotificationRealtimeClient(dio);
  addTearDown(session.dispose);
  addTearDown(chat.dispose);
  addTearDown(notifications.dispose);

  /// Opening a stream asks for its ticket.
  Future<void> open(Stream<Object?> events) async {
    final subscription = events.listen((_) {}, onError: (Object _) {});
    await pumpEventQueue();
    await subscription.cancel();
  }

  return [
    () => open(
        session.sessionEvents(_id, token: _token, backendSessionId: _session)),
    () => open(
        chat.circleChatEvents(_id, token: _token, backendSessionId: _session)),
    () => open(notifications.events(const NotificationCredentials(
        firebaseIdToken: _token, sessionId: _session))),
  ];
}

_Requests _chatRequests(RecordingDio dio) {
  final chat = ChatApiClient(dio);
  final discovery = DioChatDiscoveryApi(dio);
  return [
    () => chat.listMessages(
        token: _token,
        sessionId: _session,
        circleId: _id,
        limit: 20,
        before: _otherId),
    () => chat.listDirectMessages(
        token: _token,
        sessionId: _session,
        userId: _id,
        limit: 20,
        before: _otherId),
    () => chat.searchMessages(
        token: _token,
        sessionId: _session,
        circleId: _id,
        query: 'word',
        limit: 20,
        before: _otherId),
    () => chat.sendTextMessage(
        token: _token,
        sessionId: _session,
        circleId: _id,
        content: 'Text',
        idempotencyKey: _key),
    () => chat.sendDirectTextMessage(
        token: _token,
        sessionId: _session,
        userId: _id,
        content: 'Text',
        idempotencyKey: _key),
    () => chat.sendDirectReplyMessage(
        token: _token,
        sessionId: _session,
        userId: _id,
        content: 'Text',
        replyToId: _otherId,
        idempotencyKey: _key),
    () => chat.sendReplyMessage(
        token: _token,
        sessionId: _session,
        circleId: _id,
        content: 'Text',
        replyToId: _otherId,
        idempotencyKey: _key),
    for (final type in ChatMessageType.values.where(_isKnown)) ...[
      () => chat.sendMediaMessage(
          token: _token,
          sessionId: _session,
          circleId: _id,
          type: type,
          uploadId: _otherId,
          idempotencyKey: _key),
      () => chat.sendDirectMediaMessage(
          token: _token,
          sessionId: _session,
          userId: _id,
          type: type,
          uploadId: _otherId,
          idempotencyKey: _key),
    ],
    () => chat.markMessagesRead(
        token: _token,
        sessionId: _session,
        circleId: _id,
        messageIds: [_otherId],
        idempotencyKey: _key),
    () => chat.markDirectMessagesRead(
        token: _token,
        sessionId: _session,
        userId: _id,
        messageIds: [_otherId],
        idempotencyKey: _key),
    () => chat.deleteCircleMessage(
        token: _token, sessionId: _session, circleId: _id, messageId: _otherId),
    () => chat.deleteDirectMessage(
        token: _token, sessionId: _session, userId: _id, messageId: _otherId),
    () => discovery.searchMessages(
        token: _token, sessionId: _session, circleId: _id, query: 'word'),
    () => discovery.sendReply(
        token: _token,
        sessionId: _session,
        circleId: _id,
        content: 'Text',
        replyToId: _otherId),
    () => discovery.listPinnedMessages(
        token: _token, sessionId: _session, circleId: _id),
    () => discovery.pinMessage(
        token: _token, sessionId: _session, circleId: _id, messageId: _otherId),
    () => discovery.unpinMessage(
        token: _token, sessionId: _session, circleId: _id, messageId: _otherId),
  ];
}

_Requests _chatSafetyRequests(RecordingDio dio) {
  final chat = ChatApiClient(dio);
  return [
    () => chat.reportMessage(
        token: _token,
        sessionId: _session,
        messageId: _id,
        reason: ChatReportReason.harassment,
        note: 'note'),
    () => chat.reportPerson(
        token: _token,
        sessionId: _session,
        userId: _otherId,
        reason: ChatReportReason.spam),
    () => chat.listBlocks(token: _token, sessionId: _session),
    () => chat.blockUser(token: _token, sessionId: _session, userId: _otherId),
    () =>
        chat.unblockUser(token: _token, sessionId: _session, userId: _otherId),
  ];
}

_Requests _chatMediaRequests(RecordingDio dio) {
  final folder = Directory.systemTemp.createTempSync('openapi_requests');
  addTearDown(() => folder.deleteSync(recursive: true));
  final path = '${folder.path}/upload';
  File(path).writeAsStringSync('content');
  final media = ChatMediaApiClient(dio);
  return [
    () => media.uploadVoice(
        token: _token,
        sessionId: _session,
        filePath: path,
        durationSeconds: 3,
        circleId: _id),
    () => media.uploadImage(
        token: _token, sessionId: _session, filePath: path, dmPeerId: _id),
    () => media.uploadFile(
        token: _token, sessionId: _session, filePath: path, circleId: _id),
    () =>
        media.renewMediaUrl(token: _token, sessionId: _session, messageId: _id),
  ];
}

_Requests _scheduleRequests(RecordingDio dio) {
  final schedules = ScheduleApiClient(dio);
  final calendar = CalendarApiClient(dio);
  SchedulePlanInput plan(String mode) => SchedulePlanInput(
        mode: mode,
        anchorLocalDate: '2026-12-21',
        localStartTime: '18:00',
        localEndTime: '19:00',
        durationMinutes: 60,
        timezone: 'Africa/Cairo',
        title: 'Title',
        endLocalDate: '2027-01-21',
        weekCadence: 1,
        weekdays: const [1],
        intervalCount: 1,
        intervalUnit: 'week',
        selectedDates: const ['2026-12-21'],
      );
  return [
    () => schedules.listSchedules(
        token: _token, sessionId: _session, circleId: _id),
    for (final mode in [
      ScheduleModes.weekdayPattern,
      ScheduleModes.interval,
      ScheduleModes.selectedDates,
    ])
      () => schedules.createSchedule(
          token: _token,
          sessionId: _session,
          circleId: _id,
          plan: plan(mode),
          idempotencyKey: _key,
          confirmedWarningIDs: ['warning']),
    () => schedules.changeSchedule(
        token: _token,
        sessionId: _session,
        circleId: _id,
        scheduleId: _otherId,
        expectedVersion: 1,
        effectiveLocalDate: '2026-12-21',
        plan: plan(ScheduleModes.interval),
        idempotencyKey: _key),
    () => schedules.changeOccurrence(
        token: _token,
        sessionId: _session,
        circleId: _id,
        scheduleId: _otherId,
        localDate: '2026-12-21',
        expectedSeriesVersion: 1,
        replacementLocalDate: '2026-12-22',
        replacementLocalTime: '18:00',
        replacementEndLocalTime: '19:00',
        durationMinutes: 60,
        title: 'Title',
        idempotencyKey: _key),
    () => calendar.getMonth(
        token: _token, sessionId: _session, month: DateTime.utc(2026, 12)),
    () => calendar.createOneOff(
        token: _token,
        sessionId: _session,
        circleId: _id,
        plan: plan('one_off'),
        idempotencyKey: _key,
        confirmedWarningIDs: ['warning']),
    () => calendar.changeOneOff(
        token: _token,
        sessionId: _session,
        plannedSessionId: _otherId,
        expectedVersion: 1,
        idempotencyKey: _key,
        plan: plan('one_off'),
        confirmedWarningIDs: ['warning']),
    () => calendar.changeOneOff(
        token: _token,
        sessionId: _session,
        plannedSessionId: _otherId,
        expectedVersion: 1,
        idempotencyKey: _key,
        cancelled: true),
    () => calendar.startOccurrence(
        token: _token,
        sessionId: _session,
        circleId: _id,
        scheduleId: _otherId,
        localDate: '2026-12-01',
        idempotencyKey: _key),
    () => calendar.startOneOff(
        token: _token, sessionId: _session, plannedSessionId: _otherId),
  ];
}

_Requests _attendanceRequests(RecordingDio dio) {
  final attendance = AttendanceApiClient(dio);
  final excuses = ExcuseApiClient(dio);
  const occurrences = <ExcuseOccurrence>[
    (
      circleId: _id,
      sessionId: _otherId,
      scheduleId: null,
      originalLocalDate: null
    ),
    (
      circleId: _id,
      sessionId: null,
      scheduleId: _otherId,
      originalLocalDate: '2026-12-21'
    ),
  ];
  final request = ExcuseRequest(
    id: _id,
    circleId: _id,
    circleName: 'Circle',
    startsAt: null,
    isApplicable: true,
    attendanceStatus: null,
    studentId: _otherId,
    studentName: 'Student',
    reason: 'Reason',
    status: ExcuseStatus.pending,
    version: 1,
    submittedAt: DateTime.utc(2026, 12, 21),
    decisions: const [],
  );
  return [
    () =>
        attendance.list(token: _token, sessionId: _session, liveSessionId: _id),
    for (final status in AttendanceStatus.values.where(_isKnown))
      () => attendance.correct(
          token: _token,
          sessionId: _session,
          liveSessionId: _id,
          userId: _otherId,
          status: status,
          reason: 'Reason',
          idempotencyKey: _key),
    for (final status in ExcuseStatus.values.where(_isKnown))
      () => excuses.list(_credentials, _id, status: status, cursor: 'next'),
    () => excuses.hasAny(_credentials, _id),
    () => excuses.get(_credentials, _id),
    for (final occurrence in occurrences) ...[
      () => excuses.find(_credentials, occurrence, studentId: _otherId),
      () => excuses.submit(_credentials, occurrence, 'Reason'),
    ],
    () => excuses.edit(_credentials, request, 'New reason'),
    for (final decision in [ExcuseStatus.approved, ExcuseStatus.rejected])
      () => excuses.decide(_credentials, request, decision),
  ];
}

_Requests _progressRequests(RecordingDio dio) {
  dio.answers['/stats'] = _statistics;
  final progress = ProgressApiClient(dio);
  final container = ProviderContainer(overrides: [
    progressApiClientProvider.overrideWithValue(progress),
    signedInRequestProvider
        .overrideWith((_) => <T>(send) => send(_credentials)),
  ]);
  addTearDown(container.dispose);
  const own = (studentId: null, circleId: _id, allCircles: false);
  const staff = (studentId: _otherId, circleId: _id, allCircles: true);
  return [
    () => progress.myCircles(_credentials, cursor: 'next'),
    for (final scope in <ProgressScope>[own, staff]) ...[
      () => progress.sessions(_credentials, scope,
          practicedOnly: true, cursor: 'next'),
      () => progress.quranMap(_credentials, scope),
      for (final level in DivisionLevel.values)
        () => progress.divisionCoverage(_credentials, scope, level),
      () => progress.surah(_credentials, scope, surahId: 2, cursor: 'next'),
    ],
    // The provider chooses the words for the periods.
    () async {
      final loading = container.listen(statisticsProvider(own), (_, __) {});
      await pumpEventQueue();
      loading.close();
    },
    () => progress.quranDivisions(_credentials),
    () => progress.circleProgress(_credentials, _id),
    () => progress.surahInsights(_credentials, _id),
    () => progress.formerCircles(_credentials),
    for (final outcome in AssessmentOutcome.values)
      if (outcome != AssessmentOutcome.unknown)
        () => progress.assess(
            _credentials, (circleId: _id, studentId: _otherId),
            surahId: 2, outcome: outcome, idempotencyKey: _key),
    () => progress.myRecitation(_credentials, _id),
    () => progress.myAssignments(_credentials),
    () => progress.circleAssignments(_credentials, _id),
    () =>
        progress.sessionTurns(_credentials, circleId: _id, sessionId: _otherId),
    () => progress.updateAssignment(_credentials, (
          circleId: _id,
          studentId: _otherId
        ), {
          AssignmentPart.newMemorization: (
            surahId: 67,
            fromAyah: 1,
            toSurahId: 67,
            toAyah: 15
          ),
          AssignmentPart.nearRevision: (
            surahId: 78,
            fromAyah: 30,
            toSurahId: 79,
            toAyah: 20
          ),
          AssignmentPart.farRevision: null,
        }),
  ];
}

_Requests _notificationRequests(RecordingDio dio) {
  final notifications = DioNotificationRepository(dio);
  return [
    () => notifications.list(
        firebaseIdToken: _token, sessionId: _session, cursor: 'next'),
    () => notifications.markRead(
        firebaseIdToken: _token, sessionId: _session, notificationId: _id),
    () =>
        notifications.markAllRead(firebaseIdToken: _token, sessionId: _session),
    () => notifications.getPreferences(
        firebaseIdToken: _token, sessionId: _session),
    () => notifications.updatePreferences(
        firebaseIdToken: _token,
        sessionId: _session,
        request: const UpdateNotificationPreferencesRequest(
            types: [(type: 'group_message', enabled: false)],
            quietHours: NotificationQuietHours(
                enabled: true,
                startLocal: '22:00',
                endLocal: '06:00',
                timezone: 'Africa/Cairo'))),
  ];
}

const _queue = <String, dynamic>{
  'session_id': _id,
  'round_id': _id,
  'round_number': 1,
  'round_type': 'revision',
  'lifecycle': 'active',
  'surah_id': 2,
  'from_ayah': 1,
  'to_ayah': 5,
  'grading_required': true,
  'selected_entry_id': _id,
  'version': 1,
  'policy': <String, dynamic>{
    'population': 'present_at_activation',
    'unfinished_finalization': 'mark_unfinished_skipped',
    'opt_out': 'approval_required',
    'grade_visibility': 'managers_and_student',
    'grade_correction': 'audited_any_time',
    'version': 1,
  },
  'entries': [
    <String, dynamic>{
      'id': _id,
      'student_id': _otherId,
      'student_name': 'Student',
      'position': 1,
      'status': 'waiting',
      'opt_out_request': <String, dynamic>{'id': _otherId, 'status': 'pending'},
      'version': 1,
    },
  ],
};

const _statistics = <String, dynamic>{
  'from_date': '2026-12-15',
  'to_date': '2026-12-21',
  'totals': <String, dynamic>{
    'attendance': <String, dynamic>{'numerator': 0, 'denominator': 0},
    'practice': <String, dynamic>{'numerator': 0, 'denominator': 0},
    'attendance_counts': <String, dynamic>{
      'present': 0,
      'late': 0,
      'absent': 0,
      'excused_with_recitation': 0,
      'excused_without_recitation': 0,
    },
    'recited_ayahs': 0,
  },
};
