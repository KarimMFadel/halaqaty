import 'dart:async';

import 'package:dio/dio.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

import 'fake_session_media.dart';

const roomSessionId = 'session-1';

SessionRoomController fakeRoomController({
  required FakeRoomApi api,
  required FakeMicrophoneMedia media,
  required FakeMicrophonePermission permission,
  required FakeRoomRealtime realtime,
  bool isModerator = false,
  String currentUserId = 'me',
}) =>
    SessionRoomController(
      api,
      () async => (token: 'token', sessionId: 'backend-session'),
      media,
      realtime: realtime,
      microphonePermission: permission,
      isModerator: isModerator,
      currentUserId: currentUserId,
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
  List<SessionParticipant> participantsList = const [];
  final List<String> speakRequests = [];
  int speakRequestStatus = 204;

  @override
  Future<SessionConnection> join({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async {
    await joinGate?.future;
    final error = joinError;
    if (error != null) throw error;
    return SessionConnection(
      session: _session('active'),
      mediaConnection: MediaConnection(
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
  }) async =>
      participantsList;

  @override
  Future<SessionModel> end({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      _session('ended');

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

  static SessionModel _session(String status) => SessionModel(
        id: roomSessionId,
        circleId: 'circle-1',
        status: status,
        mediaMode: 'audio',
        participantCount: 1,
        isLocked: false,
      );
}

class FakeRoomRealtime implements RealtimeSessionClient {
  // Synchronous, so an event is applied as soon as emit returns.
  StreamController<RealtimeSessionEvent> _events =
      StreamController<RealtimeSessionEvent>.broadcast(sync: true);

  void emit(RealtimeSessionEvent event) => _events.add(event);

  /// Loses the socket while media stays connected.
  Future<void> drop() => _events.close();

  @override
  Stream<RealtimeSessionEvent> sessionEvents(String liveSessionId,
      {required String token, required String backendSessionId}) {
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
