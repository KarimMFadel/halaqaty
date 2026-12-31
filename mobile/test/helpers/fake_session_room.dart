import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/audio/audio_interruptions.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_disclosure.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import 'fake_session_media.dart';

const roomSessionId = 'session-1';

/// Waits through the quick automatic reconnects (OQ-052), until the room
/// offers "Try again" beside the reconnects that go on.
Future<void> outlastRealtimeRetries(WidgetTester tester) async {
  for (var second = 0; second < 8; second++) {
    await tester.pump(const Duration(seconds: 1));
  }
  await tester.pump();
}

SessionRoomController fakeRoomController({
  required FakeRoomApi api,
  required FakeMicrophoneMedia media,
  required FakeMicrophonePermission permission,
  required FakeRoomRealtime realtime,
  bool isModerator = false,
  String currentUserId = 'me',
  QueueController? queue,
  DateTime Function()? now,
  FakeLiveRoomService? service,
  MicrophoneDisclosure? disclosure,
  AudioInterruptions? interruptions,
  bool Function()? isAppHidden,
  double Function()? random,
}) =>
    SessionRoomController(
      api,
      () async => (token: 'token', sessionId: 'backend-session'),
      media,
      realtime: realtime,
      microphonePermission: permission,
      microphoneDisclosure: disclosure,
      isModerator: isModerator,
      currentUserId: currentUserId,
      queue: queue,
      now: now ?? DateTime.now,
      liveRoomService: service,
      interruptions: interruptions,
      isAppHidden: isAppHidden ?? () => false,
      // No random part, so that tests know when each attempt runs.
      random: random ?? () => 0,
    );

SpeakRequestedEvent speakRequest(String eventId,
        {CircleRole role = CircleRole.teacher}) =>
    SpeakRequestedEvent(
        sessionId: roomSessionId, eventId: eventId, requestedByRole: role);

class FakeRoomApi extends SessionApiClient {
  FakeRoomApi() : super(Dio());

  /// Holds the next join open when set.
  Completer<void>? joinGate;
  Object? joinError;
  int joins = 0;
  int participantReads = 0;

  /// Thrown by every participants read while set.
  Object? participantsError;

  /// Holds the participants reads made while set.
  Completer<void>? participantsGate;

  /// The media connections later joins return, in order; the default one
  /// once these run out.
  final List<MediaConnection> mediaConnections = [];

  /// What the server says about this person's role on each join.
  bool joinsAsModerator = false;

  /// Thrown by the next lock change when set.
  Object? lockError;
  List<SessionParticipant> participantsList = const [];
  final List<String> speakRequests = [];
  int speakRequestStatus = 204;

  /// Every departure sent, by whether the server was asked to check first.
  final List<bool> departures = [];

  /// Set when this person is the last manager: how many others are present.
  int? othersWithoutManager;

  /// Holds departures open when set.
  Completer<void>? leaveGate;
  Object? leaveError;
  Object? endError;

  /// Holds an ending open when set.
  Completer<void>? endGate;
  int ends = 0;
  String listedStatus = 'active';

  @override
  Future<({bool left, int othersPresent})> leave({
    required String token,
    required String sessionId,
    required String liveSessionId,
    bool askIfLastManager = false,
  }) async {
    departures.add(askIfLastManager);
    await leaveGate?.future;
    final error = leaveError;
    if (error != null) throw error;
    final others = othersWithoutManager;
    return (
      left: !askIfLastManager || others == null,
      othersPresent: others ?? 0
    );
  }

  @override
  Future<List<SessionModel>> list({
    required String token,
    required String sessionId,
    required String circleId,
  }) async =>
      [_session(listedStatus)];

  @override
  Future<SessionModel> setLock({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required bool locked,
  }) async {
    final error = lockError;
    if (error != null) throw error;
    return _session('active');
  }

  /// A refusal, as the server sends to someone who no longer manages.
  static DioException forbidden() => refusal(403);

  static DioException conflict() => refusal(409);

  static DioException refusal(int status) {
    final options = RequestOptions();
    return DioException.badResponse(
        statusCode: status,
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: status));
  }

  /// Starts are answered as joins.
  int starts = 0;

  @override
  Future<SessionConnection> start({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) {
    starts++;
    return join(
        token: token, sessionId: sessionId, liveSessionId: liveSessionId);
  }

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    joins++;
    await joinGate?.future;
    final error = joinError;
    if (error != null) throw error;
    return SessionConnection(
      isModerator: joinsAsModerator,
      session: _session('active'),
      mediaConnection: mediaConnections.isNotEmpty
          ? mediaConnections.removeAt(0)
          : MediaConnection(
              endpoint: 'wss://media.example',
              credential: 'credential',
              expiresAt: DateTime.utc(2026, 12, 19),
            ),
    );
  }

  @override
  Future<List<SessionParticipant>> participants({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    participantReads++;
    await participantsGate?.future;
    final error = participantsError;
    if (error != null) throw error;
    return participantsList;
  }

  @override
  Future<SessionModel> end({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    ends++;
    await endGate?.future;
    final error = endError;
    if (error != null) throw error;
    return _session('ended');
  }

  @override
  Future<void> requestToSpeak({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String userId,
  }) async {
    speakRequests.add(userId);
    if (speakRequestStatus == 204) return;
    final options = RequestOptions();
    throw DioException.badResponse(
      statusCode: speakRequestStatus,
      requestOptions: options,
      response:
          Response(requestOptions: options, statusCode: speakRequestStatus),
    );
  }

  String circleId = 'circle-1';
  DateTime? actualStart;

  SessionModel _session(String status) => SessionModel(
        id: roomSessionId,
        circleId: circleId,
        actualStart: actualStart,
        status: status,
        mediaMode: 'audio',
        participantCount: 1,
        isLocked: false,
      );
}

/// A round with one student reciting Al-Baqarah 1–5.
class FakeRecitingQueueApi extends QueueApiClient {
  /// Commands go to [dio]; only the state below is answered here.
  FakeRecitingQueueApi([Dio? dio]) : super(dio ?? Dio());

  String entryStatus = 'reciting';

  /// A graded round opens the grading panel after the recitation.
  bool gradingRequired = false;

  @override
  Future<QueueState> getQueue({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      QueueState.fromJson({
        'session_id': liveSessionId,
        'round_id': 'round-1',
        'round_number': 1,
        'round_type': 'revision',
        'lifecycle': 'active',
        'surah_id': 2,
        'from_ayah': 1,
        'to_ayah': 5,
        'grading_required': gradingRequired,
        'selected_entry_id': entryStatus == 'reciting' ? 'entry-1' : null,
        'version': 1,
        'policy': const {
          'population': 'present_at_activation',
          'unfinished_finalization': 'mark_unfinished_skipped',
          'opt_out': 'approval_required',
          'grade_visibility': 'managers_and_student',
          'grade_correction': 'audited_any_time',
          'version': 1,
        },
        'preorder': const <Object>[],
        'entries': [
          {
            'id': 'entry-1',
            'student_id': 'student-1',
            'student_name': 'Student',
            'position': 1,
            'status': entryStatus,
            'version': 1,
          },
        ],
      });
}

class FakeRoomRealtime implements RealtimeSessionClient {
  // Synchronous, so an event is applied as soon as emit returns.
  StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast(sync: true);

  void emit(RealtimeSessionEvent event) => _events.add(event);

  /// While true, every new connection closes at once.
  bool offline = false;

  /// Loses the socket while media stays connected. With [offline], the
  /// automatic reconnects fail too, until [offline] is set back.
  Future<void> drop({bool offline = false}) {
    this.offline = offline;
    return _events.close();
  }

  @override
  Stream<RealtimeSessionEvent> sessionEvents(String liveSessionId,
      {required String token, required String backendSessionId}) {
    if (offline) return const Stream.empty();
    if (_events.isClosed) {
      _events = StreamController<RealtimeSessionEvent>.broadcast(sync: true);
    }
    return _events.stream;
  }

  @override
  Future<void> raiseHand(String liveSessionId) async {}
  @override
  Future<void> lowerHand(String liveSessionId) async {}
  @override
  Future<void> dispose() => _events.close();
}
