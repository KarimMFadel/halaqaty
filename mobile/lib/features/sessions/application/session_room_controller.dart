import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart' show FirebaseAuthException;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/audio/audio_interruptions.dart';
import 'package:halaqaty_mobile/core/audio/live_room_service.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/live_room_notice.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session.dart';
import 'package:halaqaty_mobile/features/sessions/application/media_session_provider.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_disclosure.dart';
import 'package:halaqaty_mobile/features/sessions/application/microphone_permission.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';

enum SessionRoomStatus { idle, loading, connected, error, ended }

/// Recovery affordance exposed to the room UI after a failed connection. While
/// the room is still trying by itself, [retryable] offers to try at once.
enum SessionRoomRecovery { none, retryable, terminal }

/// Why the microphone is off, when the person needs to be told.
enum MicrophoneNotice {
  /// Turned off by someone or something other than this person.
  muted,
  openFailed,
  permissionDenied,
  permissionPermanentlyDenied,

  /// A voice message is recording or playing; it opens again after (FR-017).
  voiceMessage,

  /// A call or another app took the phone's audio (FR-017).
  interrupted,

  /// Opening after a press on the notification (FR-017a).
  opening,

  /// Closed by a press on the notification; it goes away by itself.
  closed,

  /// Not opened, because the connection was lost (FR-019).
  refusedOffline,

  /// Not opened, because a voice message is recording or playing (FR-017).
  refusedVoiceMessage,

  /// Not opened, because a call or another app holds the audio (FR-017).
  refusedAudioInUse,
}

/// Thrown for credentials when nobody is signed in any more.
class SignedOutException implements Exception {
  const SignedOutException();
}

class SessionRoomState {
  const SessionRoomState(
      {this.status = SessionRoomStatus.idle,
      this.connection,
      this.errorMessage,
      this.participants = const [],
      this.isLocked = false,
      this.isModerator = false,
      this.actionErrorMessage,
      this.recovery = SessionRoomRecovery.none,
      this.queueState,
      this.currentUserId,
      this.isAudioLive = false,
      this.isMicrophoneOn = false,
      this.isMicrophonePending = false,
      this.asksMicrophoneDisclosure = false,
      this.isVoiceBusy = false,
      this.microphoneNotice,
      this.speakRequest,
      this.askedToSpeakUserIds = const {},
      this.isDeparting = false,
      this.isRemoved = false,
      this.isTooEarly = false,
      this.isEntryTimedOut = false});
  final SessionRoomStatus status;
  final SessionConnection? connection;
  final String? errorMessage;
  final List<SessionParticipant> participants;
  final bool isLocked;
  final bool isModerator;
  final String? actionErrorMessage;
  final SessionRoomRecovery recovery;
  final QueueControllerState? queueState;
  final String? currentUserId;

  /// Whether media is connected. It can outlive the realtime socket, so the
  /// microphone button follows this and not [status].
  final bool isAudioLive;
  final bool isMicrophoneOn;
  final bool isMicrophonePending;

  /// The person pressed the microphone and must first agree to what it does
  /// (FR-076).
  final bool asksMicrophoneDisclosure;

  /// A voice message holds the sound, so the microphone cannot open.
  final bool isVoiceBusy;
  final MicrophoneNotice? microphoneNotice;

  /// The manager request currently shown to this person.
  final SpeakRequestedEvent? speakRequest;

  /// People this manager asked recently, while asking again is limited.
  final Set<String> askedToSpeakUserIds;

  /// Whether leaving or ending is waiting for the server.
  final bool isDeparting;

  /// Whether a teacher removed this person from the session.
  final bool isRemoved;

  /// Whether the server refused the start because the session's planned
  /// start time has not come yet.
  final bool isTooEarly;

  /// Whether the last attempt to enter took too long, for a reason not known.
  final bool isEntryTimedOut;

  /// See [SessionRoomController.asksBeforeLeaving].
  bool get asksBeforeLeaving =>
      connection != null &&
      switch (status) {
        SessionRoomStatus.connected || SessionRoomStatus.loading => true,
        SessionRoomStatus.error => recovery == SessionRoomRecovery.retryable,
        SessionRoomStatus.idle || SessionRoomStatus.ended => false,
      };

  SessionRoomState copyWith(
          {SessionRoomStatus? status,
          SessionConnection? connection,
          String? errorMessage,
          bool clearError = false,
          List<SessionParticipant>? participants,
          bool? isLocked,
          bool? isModerator,
          String? actionErrorMessage,
          bool clearActionError = false,
          SessionRoomRecovery? recovery,
          QueueControllerState? queueState,
          String? currentUserId,
          bool? isAudioLive,
          bool? isMicrophoneOn,
          bool? isMicrophonePending,
          bool? asksMicrophoneDisclosure,
          bool? isVoiceBusy,
          MicrophoneNotice? microphoneNotice,
          bool clearMicrophoneNotice = false,
          SpeakRequestedEvent? speakRequest,
          bool clearSpeakRequest = false,
          Set<String>? askedToSpeakUserIds,
          bool? isDeparting,
          bool? isRemoved,
          bool? isTooEarly,
          bool? isEntryTimedOut}) =>
      SessionRoomState(
        status: status ?? this.status,
        connection: connection ?? this.connection,
        errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
        participants: participants ?? this.participants,
        isLocked: isLocked ?? this.isLocked,
        isModerator: isModerator ?? this.isModerator,
        actionErrorMessage: clearActionError
            ? null
            : (actionErrorMessage ?? this.actionErrorMessage),
        recovery: recovery ?? this.recovery,
        queueState: queueState ?? this.queueState,
        currentUserId: currentUserId ?? this.currentUserId,
        isAudioLive: isAudioLive ?? this.isAudioLive,
        isMicrophoneOn: isMicrophoneOn ?? this.isMicrophoneOn,
        isMicrophonePending: isMicrophonePending ?? this.isMicrophonePending,
        asksMicrophoneDisclosure:
            asksMicrophoneDisclosure ?? this.asksMicrophoneDisclosure,
        isVoiceBusy: isVoiceBusy ?? this.isVoiceBusy,
        microphoneNotice: clearMicrophoneNotice
            ? null
            : (microphoneNotice ?? this.microphoneNotice),
        speakRequest:
            clearSpeakRequest ? null : (speakRequest ?? this.speakRequest),
        askedToSpeakUserIds: askedToSpeakUserIds ?? this.askedToSpeakUserIds,
        isDeparting: isDeparting ?? this.isDeparting,
        isRemoved: isRemoved ?? this.isRemoved,
        isTooEarly: isTooEarly ?? this.isTooEarly,
        isEntryTimedOut: isEntryTimedOut ?? this.isEntryTimedOut,
      );
}

class SessionRoomController extends StateNotifier<SessionRoomState> {
  SessionRoomController(
    this._api,
    this._credentials,
    this._mediaSession, {
    required RealtimeSessionClient realtime,
    bool isModerator = false,
    QueueController? queue,
    String? currentUserId,
    MicrophonePermission microphonePermission = const MicrophonePermission(),
    MicrophoneDisclosure? microphoneDisclosure,
    AudioInterruptions? interruptions,
    LiveRoomService? liveRoomService,
    bool Function() isAppHidden = _isAppHidden,
    @visibleForTesting DateTime Function() now = DateTime.now,
    @visibleForTesting double Function()? random,
  })  : _realtime = realtime,
        _now = now,
        _random = random ?? Random().nextDouble,
        _moderatorFloor = isModerator,
        _microphonePermission = microphonePermission,
        _microphoneDisclosure = microphoneDisclosure,
        _interruptions = interruptions,
        _liveRoomService = liveRoomService,
        _appIsHidden = isAppHidden,
        _queue = queue,
        super(SessionRoomState(
          isModerator: isModerator,
          queueState: queue?.state,
          currentUserId: currentUserId,
        )) {
    _queueListener = queue?.addListener(_applyQueueState);
    _serviceListener =
        addListener(_followRoomInService, fireImmediately: false);
    _mediaSession.microphoneEnabled.addListener(_applyMicrophoneState);
    _mediaSession.connected.addListener(_applyMediaConnection);
    _mediaSession.participantChanges.addListener(_scheduleParticipantRefresh);
  }

  /// Arrivals often come together, so the list is read once they settle.
  static const participantRefreshDelay = Duration(seconds: 1);
  Timer? _participantRefresh;

  void _scheduleParticipantRefresh() {
    _participantRefresh?.cancel();
    _participantRefresh = Timer(participantRefreshDelay, () async {
      final liveSessionId = _liveSessionId;
      if (liveSessionId == null ||
          state.status != SessionRoomStatus.connected) {
        return;
      }
      try {
        final participants = await _loadParticipants(liveSessionId);
        if (mounted && _liveSessionId == liveSessionId) {
          state = state.copyWith(participants: participants);
        }
      } catch (error) {
        debugPrint('Reading who is present failed: ${error.runtimeType}');
      }
    });
  }

  /// How long a request to speak stays on screen, counted from its arrival so
  /// a wrong phone clock cannot hide or keep it.
  static const speakRequestLifetime = Duration(seconds: 20);

  /// Matches the server's limit of one request per participant.
  static const askToSpeakCooldown = Duration(seconds: 15);

  /// The longest a person waits for the server when leaving or coming back.
  static const departureWait = Duration(seconds: 3);

  /// The longest one attempt to enter the room may take (F-019 FR-040).
  static const enterLimit = Duration(seconds: 30);

  final SessionApiClient _api;
  final Future<({String token, String sessionId})> Function() _credentials;
  final MediaSession _mediaSession;
  final RealtimeSessionClient _realtime;
  final MicrophonePermission _microphonePermission;

  /// Null only in tests and previews, where nothing is asked first.
  final MicrophoneDisclosure? _microphoneDisclosure;

  /// A role given before the server answers, by tests and previews; the app
  /// passes none, so the server's answer alone decides (T007a).
  final bool _moderatorFloor;
  final AudioInterruptions? _interruptions;
  final LiveRoomService? _liveRoomService;
  final bool Function() _appIsHidden;
  RemoveListener? _serviceListener;
  StreamSubscription<LiveRoomPress>? _presses;
  final _noticePresses = StreamController<LiveRoomCommand>.broadcast();

  /// What the lasting notification says, or null while there is none.
  LiveRoomNotice? _shownNotice;
  bool _phoneKeepsService = false;

  /// Counts the notifications shown, so an older room's end cannot remove a
  /// newer one.
  int _serviceRun = 0;

  static bool _isAppHidden() =>
      switch (WidgetsBinding.instance.lifecycleState) {
        AppLifecycleState.hidden ||
        AppLifecycleState.paused ||
        AppLifecycleState.detached =>
          true,
        _ => false,
      };
  final DateTime Function() _now;

  /// From 0 up to 1.
  final double Function() _random;
  StreamSubscription<void>? _interruptionWatch;
  final QueueController? _queue;
  RemoveListener? _queueListener;
  StreamSubscription<RealtimeSessionEvent>? _subscription;
  String? _liveSessionId;
  String? _lastEventKey;

  /// Bumped to invalidate a connect or an opening microphone still in flight.
  int _connectAttempt = 0;
  int _microphoneAttempt = 0;

  /// The last departure still being reported, which never fails.
  Future<void>? _departure;
  final _seenSpeakRequestIds = <String>{};
  Timer? _speakRequestTimer;
  final _askedToSpeakTimers = <String, Timer>{};

  Future<void> start(String sessionId) => _connect(sessionId, true);
  Future<void> join(String sessionId) => _connect(sessionId, false);

  /// Re-authorizes the current participant and obtains a fresh media ticket.
  /// The server still selects join versus eligible reconnect from durable state.
  Future<void> retry() async {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null ||
        state.recovery == SessionRoomRecovery.terminal) {
      return;
    }
    await _connect(liveSessionId, false);
  }

  /// Whether leaving asks first: the person is in the room, also while it
  /// reconnects. Entering for the first time, a failed entry, a removal and an
  /// ended session do not.
  bool get asksBeforeLeaving => state.asksBeforeLeaving;

  bool get isModerator => state.isModerator;

  int get presentStudents => state.participants
      .where((p) => p.isCurrentlyPresent && p.role == CircleRole.student)
      .length;

  /// How many people would stay without a teacher or supervisor if this person
  /// left now, or null when they are not known to be the last one. Reads the
  /// current list, because nothing announces who came and went, and changes
  /// nothing on the server.
  Future<int?> othersIfLastManager() async {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null || !state.isModerator || state.isDeparting) {
      return null;
    }
    state = state.copyWith(isDeparting: true);
    try {
      final participants =
          await _loadParticipants(liveSessionId).timeout(departureWait);
      if (mounted && _liveSessionId == liveSessionId) {
        state = state.copyWith(participants: participants);
      }
    } catch (error) {
      debugPrint('Reading who is present failed: ${error.runtimeType}');
    }
    if (!mounted) return null;
    state = state.copyWith(isDeparting: false);
    _applyMediaConnection();
    final present = state.participants.where((p) => p.isCurrentlyPresent);
    final others = present.where((p) => p.userId != state.currentUserId);
    final isKnownPresent = others.length < present.length;
    final hasOtherManager = others.any((p) => p.role.isStaff);
    return isKnownPresent && !hasOtherManager ? others.length : null;
  }

  Future<List<SessionParticipant>> _loadParticipants(
      String liveSessionId) async {
    final credentials = await _credentials();
    return _api.participants(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: liveSessionId);
  }

  /// Tells the server this person is leaving, after they said yes. Returns how
  /// many would stay without a teacher or supervisor if that makes them the
  /// last one after all, or null when they have left. A failure, a slow answer
  /// or a second tap never blocks leaving.
  Future<int?> othersLeftWithoutManager() async {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null || state.isDeparting) return null;
    state = state.copyWith(isDeparting: true);
    int? others;
    try {
      final departure = await _postLeave(liveSessionId, askIfLastManager: true)
          .timeout(departureWait);
      // Nothing is left to ask once the room was left or ended meanwhile.
      final isInside = mounted &&
          _liveSessionId == liveSessionId &&
          state.status != SessionRoomStatus.ended;
      if (isInside && !departure.left) others = departure.othersPresent;
    } catch (error) {
      debugPrint('Departure check failed: ${error.runtimeType}');
    }
    if (mounted) state = state.copyWith(isDeparting: false);
    if (others != null) _applyMediaConnection();
    return others;
  }

  Future<({bool left, int othersPresent})> _postLeave(String liveSessionId,
      {bool askIfLastManager = false}) async {
    final credentials = await _credentials();
    return _api.leave(
        token: credentials.token,
        sessionId: credentials.sessionId,
        liveSessionId: liveSessionId,
        askIfLastManager: askIfLastManager);
  }

  /// Best effort: the server also notices departures on its own.
  Future<void> _reportDeparture(String liveSessionId) async {
    try {
      await _postLeave(liveSessionId);
    } catch (error) {
      debugPrint('Reporting the departure failed: ${error.runtimeType}');
    }
  }

  /// Waits for a departure still being reported, at most [departureWait].
  Future<void> departureReported() async =>
      _departure?.timeout(departureWait, onTimeout: () {});

  /// Leaves the room without attempting another REST retry. Safe to repeat.
  Future<void> leave() async {
    final liveSessionId = _liveSessionId;
    if (!mounted || liveSessionId == null) return;
    _liveSessionId = null;
    _hasEntered = false;
    if (state.status != SessionRoomStatus.ended) {
      _departure = _reportDeparture(liveSessionId);
    }
    final subscription = _subscription;
    _subscription = null;
    for (final timer in _askedToSpeakTimers.values) {
      timer.cancel();
    }
    _askedToSpeakTimers.clear();
    final stopped = _stopMedia();
    state = state.copyWith(
        status: state.status == SessionRoomStatus.ended
            ? SessionRoomStatus.ended
            : SessionRoomStatus.idle,
        clearError: true,
        recovery: SessionRoomRecovery.none,
        askedToSpeakUserIds: const {});
    await Future.wait([
      stopped,
      if (subscription != null) subscription.cancel(),
      if (_queue != null) _queue.leave(),
    ]);
  }

  /// Stops sending and receiving audio, and abandons any connect or opening
  /// microphone still in flight.
  Future<void> _stopMedia() async {
    _connectAttempt++;
    _reconnectTimer?.cancel();
    _entersWhenShown = false;
    _microphoneAttempt++;
    unawaited(_interruptionWatch?.cancel());
    _interruptionWatch = null;
    final wasMicrophoneActive = isMicrophoneActive;
    _speakRequestTimer?.cancel();
    state = state.copyWith(
        isAudioLive: false,
        isMicrophoneOn: false,
        isMicrophonePending: false,
        asksMicrophoneDisclosure: false,
        clearMicrophoneNotice: true,
        clearSpeakRequest: true);
    try {
      await _disconnectMedia(wasMicrophoneActive);
    } catch (error) {
      // The type only: provider messages can carry the endpoint.
      debugPrint('Media disconnect failed: ${error.runtimeType}');
    }
  }

  /// Removes the notification at once, or, for an open microphone, as soon as
  /// it stops: never before it, and without waiting for a dead network.
  Future<void> _disconnectMedia(bool wasMicrophoneActive) async {
    if (!wasMicrophoneActive) {
      _stopService();
      return _mediaSession.disconnect();
    }
    final run = _serviceRun;
    final microphone = _mediaSession.microphoneEnabled;
    void stopService() {
      if (run == _serviceRun) _stopService();
    }

    void onMicrophone() {
      if (!microphone.value) stopService();
    }

    microphone.addListener(onMicrophone);
    try {
      await _mediaSession.disconnect();
    } finally {
      microphone.removeListener(onMicrophone);
      stopService();
    }
  }

  /// [isAutomatic] when nobody pressed anything: Try again then stays offered,
  /// and the waits between attempts go on growing.
  Future<void> _connect(String liveSessionId, bool start,
      {bool isAutomatic = false}) async {
    // Remember the attempted room so the Retry affordance works even when
    // the very first connect fails.
    _liveSessionId = liveSessionId;
    final attempt = ++_connectAttempt;
    _reconnectTimer?.cancel();
    _entersWhenShown = false;
    bool isAbandoned() => !mounted || attempt != _connectAttempt;
    // The microphone cannot open while reconnecting, so neither can a request.
    _speakRequestTimer?.cancel();
    state = state.copyWith(
        status: SessionRoomStatus.loading,
        clearError: true,
        clearMicrophoneNotice: !isAutomatic,
        clearSpeakRequest: true,
        isTooEarly: false,
        isEntryTimedOut: false,
        recovery: isAutomatic ? null : SessionRoomRecovery.none);
    final limit = Timer(enterLimit, () {
      if (!isAbandoned()) unawaited(_giveUpEntering());
    });
    try {
      // Retry and rejoin start with the microphone off, while the earlier
      // audio keeps playing until its replacement is ready.
      if (isMicrophoneActive) {
        await closeMicrophone();
        if (isAbandoned()) return;
      }
      // A departure that arrives after this join would undo it.
      if (_departure != null) {
        await departureReported();
        if (isAbandoned()) return;
        _departure = null;
      }
      final credentials = await _credentials();
      if (isAbandoned()) return;
      final connection = start
          ? await _api.start(
              token: credentials.token,
              sessionId: credentials.sessionId,
              liveSessionId: liveSessionId)
          : await _api.join(
              token: credentials.token,
              sessionId: credentials.sessionId,
              liveSessionId: liveSessionId);
      if (isAbandoned()) return;
      state = state.copyWith(isAudioLive: false);
      await _mediaSession.connect(connection.mediaConnection);
      if (isAbandoned()) {
        // Left while connecting: nobody is on the screen to hear or stop it.
        // While only waiting for the next attempt, none replaces it yet.
        if (!mounted ||
            state.status != SessionRoomStatus.loading ||
            (_reconnectTimer?.isActive ?? false)) {
          await _mediaSession.disconnect();
        }
        return;
      }
      state = state.copyWith(isAudioLive: true);
      _watchInterruptions();
      unawaited(_showInService(microphoneOpen: false));
      // REST snapshot stays the source of truth; realtime events refine it.
      final participants = await _api.participants(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: liveSessionId);
      if (isAbandoned()) return;
      _lastEventKey = null;
      // The server decides the role on every entry, so a changed role is
      // followed on reconnect (T007a).
      final isModerator = _moderatorFloor || connection.isModerator;
      // Inside now: what loads next must not end a working room.
      limit.cancel();
      _hasEntered = true;
      state = state.copyWith(
          status: SessionRoomStatus.connected,
          connection: connection,
          participants: participants,
          isLocked: connection.session.isLocked,
          isModerator: isModerator,
          recovery: SessionRoomRecovery.none,
          clearMicrophoneNotice:
              state.microphoneNotice == MicrophoneNotice.refusedOffline,
          clearActionError: true);
      _queue?.setManager(isModerator);
      await _queue?.connect(liveSessionId, listenRealtime: false);
      if (isAbandoned()) return;
      if (!isAutomatic) _failedReconnects = 0;
      _listenRealtime(liveSessionId, credentials);
    } catch (error) {
      if (isAbandoned()) return;
      if (_isTooEarly(error)) {
        state = state.copyWith(
            status: SessionRoomStatus.error,
            errorMessage: error.toString(),
            isTooEarly: true,
            recovery: SessionRoomRecovery.terminal);
        return;
      }
      if (_isConflict(error) && await _hasEnded(liveSessionId)) {
        if (!isAbandoned()) await _showEnded();
        return;
      }
      if (isAbandoned()) return;
      final terminal = _isTerminal(error);
      final keepsTrying = !terminal && _hasEntered;
      if (!keepsTrying) {
        state = state.copyWith(
            status: SessionRoomStatus.error,
            errorMessage: error.toString(),
            recovery: terminal
                ? SessionRoomRecovery.terminal
                : SessionRoomRecovery.retryable);
      }
      // Audio from before a refused Retry must not outlive the access to it.
      // Nor may the notification outlive the audio.
      final stopped = terminal || !_isHeardFromInside ? _stopMedia() : null;
      if (keepsTrying) _scheduleReconnect(afterEntering: true);
      await stopped;
    } finally {
      limit.cancel();
    }
  }

  /// Whether live audio belongs to a room this person has already entered.
  /// Before that, a failure shows a page with no room behind it, so it must
  /// have no sound either.
  bool get _isHeardFromInside => state.isAudioLive && _hasEntered;

  /// Ends an attempt that took too long, as leaving while connecting does, and
  /// offers Retry (F-019 FR-040). Someone who was inside also keeps trying.
  Future<void> _giveUpEntering() async {
    if (_hasEntered) {
      final stopped =
          _isHeardFromInside && !isMicrophoneActive ? null : _stopMedia();
      _scheduleReconnect(afterEntering: true);
      await stopped;
      return;
    }
    state = state.copyWith(
        status: SessionRoomStatus.error,
        errorMessage: 'Entering the room took too long',
        isEntryTimedOut: true,
        recovery: SessionRoomRecovery.retryable);
    await _stopMedia();
  }

  /// Opens this person's own microphone, once, or says why not. Only their tap
  /// may call this: in the room, or on the notification ([fromNotification]),
  /// where the room also says that it is opening.
  Future<void> openMicrophone({bool fromNotification = false}) async {
    if (state.isMicrophoneOn || state.isMicrophonePending) return;
    if (!_canUseMicrophone || state.isVoiceBusy) {
      state = state.copyWith(
          microphoneNotice: _canUseMicrophone
              ? MicrophoneNotice.refusedVoiceMessage
              : MicrophoneNotice.refusedOffline);
      return;
    }
    final attempt = ++_microphoneAttempt;
    bool isAbandoned() => !mounted || attempt != _microphoneAttempt;
    state = state.copyWith(
        isMicrophonePending: true,
        clearMicrophoneNotice: !fromNotification,
        microphoneNotice: MicrophoneNotice.opening);
    MicrophoneNotice? notice;
    try {
      final agreed = await _microphoneDisclosure?.isAgreed() ?? true;
      if (isAbandoned()) return;
      if (!agreed) {
        state = state.copyWith(
            isMicrophonePending: false,
            clearMicrophoneNotice: true,
            asksMicrophoneDisclosure: true);
        return;
      }
      final access = await _microphonePermission.request();
      // The room can close or be covered while the system prompt is open.
      if (isAbandoned()) return;
      switch (access) {
        case MicrophoneAccess.granted:
          final isTaken = await _interruptions?.isTaken() ?? false;
          if (isAbandoned()) return;
          // The connection can drop while the system prompt is open.
          if (!_canUseMicrophone) {
            notice = MicrophoneNotice.refusedOffline;
            break;
          }
          if (isTaken) {
            notice = MicrophoneNotice.refusedAudioInUse;
            break;
          }
          // Before the capture, because Android gives a hidden app no
          // microphone it did not hold while on screen.
          await _showInService(microphoneOpen: true);
          if (isAbandoned()) return;
          await _mediaSession.setMicrophoneEnabled(true);
          if (!_mediaSession.microphoneEnabled.value) {
            notice = MicrophoneNotice.openFailed;
          }
        case MicrophoneAccess.denied:
          unawaited(_microphoneDisclosure?.forget());
          notice = MicrophoneNotice.permissionDenied;
        case MicrophoneAccess.permanentlyDenied:
          notice = MicrophoneNotice.permissionPermanentlyDenied;
      }
    } catch (error) {
      debugPrint('Microphone open failed: ${error.runtimeType}');
      notice = MicrophoneNotice.openFailed;
    }
    if (isAbandoned()) return;
    state = state.copyWith(
        isMicrophonePending: false,
        isMicrophoneOn: _mediaSession.microphoneEnabled.value,
        clearMicrophoneNotice: notice == null,
        microphoneNotice: notice);
    if (state.isMicrophoneOn) {
      dismissSpeakRequest();
      // Opening may have moved the audio to the media library, so this also
      // asks for it again. A call that came meanwhile closes the microphone.
      if (await _interruptions?.isTaken() ?? false) {
        if (!isAbandoned()) await _closeForInterruption();
      }
    }
  }

  /// The person's answer to the microphone disclosure. Agreeing opens the
  /// microphone they had pressed; anything else leaves them listening.
  Future<void> answerMicrophoneDisclosure({required bool agreed}) async {
    if (!state.asksMicrophoneDisclosure) return;
    state = state.copyWith(asksMicrophoneDisclosure: false);
    if (!agreed) return;
    // Not awaited: the answer counts at once, and a wait here would leave a
    // moment in which nothing says that the microphone is opening.
    unawaited(_microphoneDisclosure?.agree());
    await openMicrophone();
  }

  /// FR-019: opening needs the room connected; closing never does.
  bool get _canUseMicrophone =>
      state.isAudioLive && state.status == SessionRoomStatus.connected;

  /// Whether this person is in the session, or entering it.
  bool get isInLiveSession =>
      state.isAudioLive ||
      state.status == SessionRoomStatus.loading ||
      state.status == SessionRoomStatus.connected;

  /// Whether the microphone is open or about to open.
  bool get isMicrophoneActive =>
      state.isMicrophoneOn || state.isMicrophonePending;

  /// Whether an open microphone survives the phone being locked or another app
  /// being on screen (FR-017a). Where the phone refuses, it closes instead.
  bool get keepsMicrophoneWhenHidden =>
      state.isMicrophoneOn &&
      _shownNotice?.microphoneOpen == true &&
      _phoneKeepsService;

  /// Asks again for what the phone refused while the app was hidden.
  void appShown() {
    // A sign-in that ended while the app was hidden has closed this room.
    if (!mounted) return;
    if (_entersWhenShown && _liveSessionId != null) {
      unawaited(_connect(_liveSessionId!, false, isAutomatic: true));
      return;
    }
    final shown = _shownNotice;
    if (shown == null || _phoneKeepsService || !state.isAudioLive) return;
    unawaited(_showInService(microphoneOpen: shown.microphoneOpen));
  }

  /// What the person pressed on this session's notification, once the phone is
  /// unlocked. The room goes on screen first, then acts (FR-017a).
  Stream<LiveRoomCommand> get noticePresses => _noticePresses.stream;

  void _applyPress(LiveRoomPress press) {
    if (press.sessionId != _liveSessionId || _appIsHidden()) return;
    _noticePresses.add(press.command);
  }

  Future<void> _showInService({required bool microphoneOpen}) async {
    final service = _liveRoomService;
    final notice = _noticeOf(state, microphoneOpen: microphoneOpen);
    if (service == null || notice == null) return;
    _presses ??= service.presses.listen(_applyPress);
    _shownNotice = notice;
    _phoneKeepsService = false;
    final run = ++_serviceRun;
    final kept = await service.show(notice);
    if (run != _serviceRun) return;
    _phoneKeepsService = kept;
    // A phone that refuses would cut the microphone off without saying so.
    if (microphoneOpen && !kept && mounted && _appIsHidden()) {
      await closeMicrophone();
    }
  }

  LiveRoomNotice? _noticeOf(SessionRoomState room,
      {required bool microphoneOpen}) {
    final sessionId = _liveSessionId;
    return sessionId == null
        ? null
        : liveRoomNotice(room,
            sessionId: sessionId, microphoneOpen: microphoneOpen);
  }

  /// However the microphone opens or closes, such as a manager's mute or the
  /// media library reconnecting, the notification says so, and so it does when
  /// the person's turn or connection changes. While the microphone is changing,
  /// the outcome is not known yet.
  void _followRoomInService(SessionRoomState room) {
    final shown = _shownNotice;
    if (shown == null || !room.isAudioLive || room.isMicrophonePending) return;
    if (room.isMicrophoneOn != shown.microphoneOpen) {
      unawaited(_showInService(microphoneOpen: room.isMicrophoneOn));
      return;
    }
    final notice = _noticeOf(room, microphoneOpen: room.isMicrophoneOn);
    if (notice == null || notice == shown) return;
    // Only the words: asking for the microphone again while the phone is
    // locked could lose it.
    _shownNotice = notice;
    unawaited(_liveRoomService?.update(notice));
  }

  void _stopService() {
    if (_shownNotice == null) return;
    _shownNotice = null;
    _phoneKeepsService = false;
    unawaited(_presses?.cancel());
    _presses = null;
    unawaited(_liveRoomService?.stop());
  }

  /// Closes the microphone, or cancels one that is still opening. If it cannot
  /// be closed, audio is disconnected instead of staying open. After a press
  /// on the notification ([fromNotification]) the room says that it closed.
  Future<void> closeMicrophone({bool fromNotification = false}) async {
    if (!isMicrophoneActive) return;
    final attempt = ++_microphoneAttempt;
    state =
        state.copyWith(isMicrophonePending: true, clearMicrophoneNotice: true);
    try {
      await _mediaSession.setMicrophoneEnabled(false);
    } catch (error) {
      if (!mounted || attempt != _microphoneAttempt) return;
      if (_hasEntered) {
        final stopped = _stopMedia();
        _scheduleReconnect(afterEntering: true);
        await stopped;
        return;
      }
      state = state.copyWith(
          status: SessionRoomStatus.error,
          errorMessage: 'Microphone could not be closed',
          recovery: SessionRoomRecovery.retryable);
      await _stopMedia();
      return;
    }
    if (!mounted || attempt != _microphoneAttempt) return;
    state = state.copyWith(
        isMicrophonePending: false,
        isMicrophoneOn: _mediaSession.microphoneEnabled.value,
        microphoneNotice: fromNotification ? MicrophoneNotice.closed : null);
    if (fromNotification) {
      _closedNoticeTimer?.cancel();
      _closedNoticeTimer = Timer(closedNoticeShownFor, _hideClosedNotice);
    }
  }

  /// Long enough to read with large text or to hear from a screen reader.
  static const closedNoticeShownFor = Duration(seconds: 8);
  Timer? _closedNoticeTimer;

  void _hideClosedNotice() {
    if (state.microphoneNotice != MicrophoneNotice.closed) return;
    state = state.copyWith(clearMicrophoneNotice: true);
  }

  /// Closes the microphone for a voice message and says why. Returns whether
  /// it is confirmed closed; a microphone that cannot close disconnects the
  /// audio instead, which also counts (FR-017).
  Future<bool> closeMicrophoneForVoice() async {
    if (!mounted) return true;
    await closeMicrophone();
    if (!mounted) return true;
    if (state.isVoiceBusy) {
      state = state.copyWith(microphoneNotice: MicrophoneNotice.voiceMessage);
    }
    return !isMicrophoneActive;
  }

  /// Watches for calls while audio is live, once per connection.
  void _watchInterruptions() {
    final interruptions = _interruptions;
    if (interruptions == null || _interruptionWatch != null) return;
    _interruptionWatch =
        interruptions.taken.listen((_) => unawaited(_closeForInterruption()));
  }

  /// Closes the microphone once, says why, and never reopens it. Our own
  /// voice messages take the audio too, and are ignored (FR-017).
  Future<void> _closeForInterruption() async {
    // While opening, the media library may take the audio itself.
    if (!mounted ||
        state.isVoiceBusy ||
        state.isMicrophonePending ||
        !state.isMicrophoneOn) {
      return;
    }
    await closeMicrophone();
    if (!mounted || isMicrophoneActive) return;
    state = state.copyWith(microphoneNotice: MicrophoneNotice.interrupted);
  }

  /// Follows the voice-message gate: while it is busy the microphone cannot
  /// open, and the notice says why.
  void setVoiceBusy(bool busy) {
    if (!mounted || busy == state.isVoiceBusy) return;
    // Our own voice message took the audio; ask for it back.
    if (!busy && state.isAudioLive) unawaited(_interruptions?.reclaim());
    final showsVoice = switch (state.microphoneNotice) {
      MicrophoneNotice.voiceMessage ||
      MicrophoneNotice.refusedVoiceMessage =>
        true,
      _ => false,
    };
    state = busy
        ? state.copyWith(
            isVoiceBusy: true, microphoneNotice: MicrophoneNotice.voiceMessage)
        : state.copyWith(isVoiceBusy: false, clearMicrophoneNotice: showsVoice);
  }

  Future<void> openMicrophoneSettings() async {
    try {
      await _microphonePermission.openSettings();
    } on PlatformException catch (error) {
      // The notice already says where to go by hand.
      debugPrint('Opening app settings failed: ${error.code}');
    }
  }

  void dismissSpeakRequest() {
    _speakRequestTimer?.cancel();
    state = state.copyWith(clearSpeakRequest: true);
  }

  /// Audio lost for good must not keep showing a connected room. Our own
  /// disconnects clear [SessionRoomState.isAudioLive] first.
  void _applyMediaConnection() {
    // The server drops the audio of someone who left or ended the session.
    if (state.isDeparting) return;
    if (_mediaSession.connected.value || !state.isAudioLive) return;
    if (_mediaSession.wasRemoved) {
      state = state.copyWith(
          status: SessionRoomStatus.error,
          errorMessage: 'Removed from the session',
          recovery: SessionRoomRecovery.terminal,
          isRemoved: true);
      unawaited(_stopMedia());
      return;
    }
    if (_hasEntered && !_mediaSession.isOnOtherDevice) {
      _forgetFailuresIfSteady();
      unawaited(_stopMedia());
      _scheduleReconnect();
      return;
    }
    state = state.copyWith(
        status: SessionRoomStatus.error,
        errorMessage: 'Session audio was lost',
        recovery: SessionRoomRecovery.retryable);
    unawaited(_stopMedia());
  }

  /// Follows the real microphone, so a manager's mute shows immediately.
  void _applyMicrophoneState() {
    final isOn = state.isAudioLive && _mediaSession.microphoneEnabled.value;
    if (isOn == state.isMicrophoneOn) return;
    state = state.copyWith(
        isMicrophoneOn: isOn,
        clearMicrophoneNotice: isOn,
        microphoneNotice: !isOn && !state.isMicrophonePending
            ? MicrophoneNotice.muted
            : null);
  }

  static bool _isConflict(Object error) =>
      error is DioException && error.response?.statusCode == 409;

  /// Whether the server refused a start before the planned start time.
  static bool _isTooEarly(Object error) {
    if (!_isConflict(error)) return false;
    final body = (error as DioException).response?.data;
    final envelope = body is Map ? body['error'] : null;
    return envelope is Map && envelope['code'] == 'ERR_SESSION_TOO_EARLY';
  }

  /// Whether the room this person was in has ended, for someone who was offline
  /// when that was announced. A conflict alone can also mean locked or full.
  Future<bool> _hasEnded(String liveSessionId) async {
    final circleId = state.connection?.session.circleId;
    if (circleId == null) return false;
    try {
      final credentials = await _credentials();
      final sessions = await _api.list(
          token: credentials.token,
          sessionId: credentials.sessionId,
          circleId: circleId);
      return sessions.any((s) => s.id == liveSessionId && s.status == 'ended');
    } catch (error) {
      debugPrint('Checking the session failed: ${error.runtimeType}');
      return false;
    }
  }

  Future<void> _showEnded() async {
    final stopped = _stopMedia();
    state = state.copyWith(
        status: SessionRoomStatus.ended,
        recovery: SessionRoomRecovery.terminal);
    await Future.wait([stopped, if (_queue != null) _queue.end()]);
  }

  /// Whether trying again cannot help. Everything else can pass, also a 429 or
  /// a server error.
  static bool _isTerminal(Object error) => switch (error) {
        SignedOutException() => true,
        FirebaseAuthException(:final code) => _endedSignIn.contains(code),
        DioException(:final response) =>
          const {401, 403, 404}.contains(response?.statusCode),
        _ => false,
      };

  /// What Firebase answers when this sign-in will never work again.
  static const _endedSignIn = {
    'user-disabled',
    'user-not-found',
    'user-token-expired',
    'invalid-user-token',
  };

  /// The waits before each automatic return to the room (OQ-052); the last one
  /// repeats until the person is back, leaves, or is refused for good. Up to
  /// half of each is added at random, so that a class whose connection dropped
  /// together does not return together. The longest is 30 seconds.
  static const reconnectDelays = [
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 16),
    Duration(seconds: 20),
  ];

  /// After this many failed attempts the room also offers Try again.
  static const quickReconnects = 3;

  /// A connection that still works this long after its first event counts as
  /// recovered, so the waits after a later drop start short again. Events alone
  /// prove nothing: each return of anyone is announced to everyone.
  static const realtimeSteadyAfter = Duration(seconds: 10);
  int _failedReconnects = 0;

  /// When the present connection brought its first event, the snapshot.
  DateTime? _realtimeOpenedAt;

  /// Whether this person was inside since they last left. Only then does the
  /// room come back by itself.
  bool _hasEntered = false;

  /// Whether the next automatic entry waits for the app to be on screen.
  bool _entersWhenShown = false;

  /// The wait for the next attempt, or the limit of the one that runs.
  Timer? _reconnectTimer;

  void _listenRealtime(
      String liveSessionId, ({String token, String sessionId}) credentials) {
    unawaited(_subscription?.cancel());
    _realtimeOpenedAt = null;
    _subscription = _realtime
        .sessionEvents(liveSessionId,
            token: credentials.token, backendSessionId: credentials.sessionId)
        .listen((event) {
      _realtimeOpenedAt ??= _now();
      _applyEvent(event);
    }, onDone: _handleRealtimeDisconnect);
  }

  void _handleRealtimeDisconnect() {
    if (!mounted || state.status != SessionRoomStatus.connected) return;
    _subscription = null;
    _forgetFailuresIfSteady();
    _scheduleReconnect();
  }

  void _forgetFailuresIfSteady() {
    final openedAt = _realtimeOpenedAt;
    // Only the socket that just dropped counts: a reconnect that fails
    // before a new one opens must not shorten the waits.
    _realtimeOpenedAt = null;
    if (openedAt != null &&
        _now().difference(openedAt) >= realtimeSteadyAfter) {
      _failedReconnects = 0;
    }
  }

  /// Waits, then tries to return to the room, again and again. With the audio
  /// still there only the realtime connection has to return; without it the
  /// person enters again, with the microphone off. [afterEntering] when Try
  /// again, or an automatic entry, has just failed.
  void _scheduleReconnect({bool afterEntering = false}) {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null) return;
    final attempt = ++_connectAttempt;
    _speakRequestTimer?.cancel();
    // Lost audio already outlasted the media library's own attempts.
    final offersRetry = afterEntering ||
        !state.isAudioLive ||
        _failedReconnects >= quickReconnects;
    state = state.copyWith(
        status: SessionRoomStatus.loading,
        clearError: true,
        clearSpeakRequest: true,
        recovery: offersRetry
            ? SessionRoomRecovery.retryable
            : SessionRoomRecovery.none);
    final delay =
        reconnectDelays[min(_failedReconnects++, reconnectDelays.length - 1)];
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay * (1 + _random() / 2), () {
      if (!mounted || attempt != _connectAttempt) return;
      if (state.isDeparting) {
        // Entering now could undo the departure.
        _scheduleReconnect(afterEntering: offersRetry);
      } else if (state.isAudioLive) {
        unawaited(_reconnectRealtime(liveSessionId));
      } else if (_appIsHidden()) {
        // Android refuses the notification to a hidden app, and sound must not
        // play without it. Nor may a phone left in a pocket end the session on
        // the device that the person uses now.
        _entersWhenShown = true;
      } else {
        unawaited(_connect(liveSessionId, false, isAutomatic: true));
      }
    });
  }

  /// Reconnects the realtime connection with fresh credentials and reads
  /// what changed meanwhile. The microphone stays as it was (XF-005): it can
  /// close, and cannot open until this ends.
  Future<void> _reconnectRealtime(String liveSessionId) async {
    final attempt = ++_connectAttempt;
    bool isAbandoned() => !mounted || attempt != _connectAttempt;
    // An attempt that never gets an answer must not be the last one.
    _reconnectTimer = Timer(enterLimit, () {
      if (!isAbandoned()) _scheduleReconnect();
    });
    try {
      final credentials = await _credentials();
      if (isAbandoned()) return;
      final participants = await _api.participants(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: liveSessionId);
      if (isAbandoned()) return;
      // The server sends no events to someone it does not count as present. It
      // counts them again once it sees their audio, unless the session ended.
      if (_isCountedAway(participants)) {
        final hasEnded = await _hasEnded(liveSessionId);
        if (isAbandoned()) return;
        if (hasEnded) {
          await _showEnded();
        } else {
          _scheduleReconnect();
        }
        return;
      }
      _followRole(participants);
      await _queue?.connect(liveSessionId, listenRealtime: false);
      if (isAbandoned()) return;
      _reconnectTimer?.cancel();
      _lastEventKey = null;
      state = state.copyWith(
          status: SessionRoomStatus.connected,
          recovery: SessionRoomRecovery.none,
          participants: participants,
          clearMicrophoneNotice:
              state.microphoneNotice == MicrophoneNotice.refusedOffline);
      _listenRealtime(liveSessionId, credentials);
    } catch (error) {
      if (isAbandoned()) return;
      if (_isTerminal(error)) {
        state = state.copyWith(
            status: SessionRoomStatus.error,
            errorMessage: error.toString(),
            recovery: SessionRoomRecovery.terminal);
        await _stopMedia();
        return;
      }
      _scheduleReconnect();
    }
  }

  bool _isCountedAway(List<SessionParticipant> participants) =>
      participants.any((person) =>
          person.userId == state.currentUserId && !person.isCurrentlyPresent);

  /// Hand commands are WS-only per `ws_events.md` (`cmd.raise_hand`).
  Future<void> raiseHand() => _sendHandCommand(_realtime.raiseHand);
  Future<void> lowerHand() => _sendHandCommand(_realtime.lowerHand);

  Future<void> advanceQueue() => _queue?.advance() ?? Future.value();

  Future<void> requestQueueOptOut() =>
      _queue?.requestOptOut() ?? Future.value();

  Future<void> answerQueueOptOut(String entryId, {required bool approve}) =>
      _queue?.answerOptOut(entryId, approve: approve) ?? Future.value();

  Future<void> prepareQueueRound({
    required String roundType,
    required RecitationRange range,
    required bool gradingRequired,
  }) =>
      _queue?.prepareRound(
        roundType: roundType,
        range: range,
        gradingRequired: gradingRequired,
      ) ??
      Future.value();

  Future<void> moveQueueEntry(String entryId, int newPosition) =>
      _queue?.moveEntry(entryId, newPosition) ?? Future.value();

  Future<void> reorderQueue(List<String> orderedStudentIds,
          {int? expectedVersion, String? roundId}) =>
      _queue?.reorder(orderedStudentIds,
          expectedVersion: expectedVersion, roundId: roundId) ??
      Future.value();

  Future<void> updateQueuePolicy({
    int? expectedVersion,
    String? population,
    String? unfinishedFinalization,
    String? optOut,
    String? gradeVisibility,
    String? gradeCorrection,
  }) =>
      _queue?.updatePolicy(
        expectedVersion: expectedVersion,
        population: population,
        unfinishedFinalization: unfinishedFinalization,
        optOut: optOut,
        gradeVisibility: gradeVisibility,
        gradeCorrection: gradeCorrection,
      ) ??
      Future.value();

  /// Finishes the round shown; a prepared round starts in the same step.
  Future<void> finishQueueRound() => _queue?.finishRound() ?? Future.value();

  /// Opens the grade of the reciting turn in place.
  void beginQueueGrading(String entryId) => _queue?.beginGrading(entryId);

  /// Back from grading, without finishing the turn.
  void cancelQueueGrading() => _queue?.cancelGrading();

  /// Ends the offer to set the next assignment after a turn.
  void closeCompletedTurn({bool isSaved = false}) =>
      _queue?.closeCompletedTurn(isSaved: isSaved);

  Future<void> startSelectedQueueEntry() {
    final queue = state.queueState?.queue;
    final selectedEntryId = queue?.selectedEntryId;
    if (queue == null || selectedEntryId == null) return Future.value();
    return _queue?.startEntry(selectedEntryId) ?? Future.value();
  }

  Future<void> skipSelectedQueueEntry() {
    final queue = state.queueState?.queue;
    final selectedEntryId = queue?.selectedEntryId;
    if (queue == null || selectedEntryId == null) return Future.value();
    return _queue?.skipEntry(selectedEntryId) ?? Future.value();
  }

  Future<void> completeQueueEntry({
    required String entryId,
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
  }) =>
      _queue?.completeEntry(
          entryId: entryId,
          grade: grade,
          notes: notes,
          recitedRange: recitedRange) ??
      Future.value();

  Future<void> correctQueueGrade({
    required String entryId,
    String? grade,
    String? notes,
    bool clearNotes = false,
  }) =>
      _queue?.correctGrade(
        entryId: entryId,
        grade: grade,
        notes: notes,
        clearNotes: clearNotes,
      ) ??
      Future.value();

  void _applyQueueState(QueueControllerState queueState) {
    state = state.copyWith(queueState: queueState);
  }

  Future<void> _sendHandCommand(
      Future<void> Function(String liveSessionId) send) async {
    final liveSessionId = _liveSessionId;
    if (liveSessionId == null) return;
    try {
      await send(liveSessionId);
    } catch (error) {
      state = state.copyWith(actionErrorMessage: error.toString());
    }
  }

  /// Moderation actions are teacher/supervisor only. The UI hides the
  /// controls for members and the backend still enforces 403.
  Future<void> setLock(bool locked) => _runModeration(() async {
        final credentials = await _credentials();
        final session = await _api.setLock(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!,
            locked: locked);
        state = state.copyWith(isLocked: session.isLocked);
      });

  Future<void> muteAll() => _runModeration(() async {
        final credentials = await _credentials();
        await _api.muteAll(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!);
      });

  Future<void> muteParticipant(String userId) => _runModeration(() async {
        final credentials = await _credentials();
        await _api.muteParticipant(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!,
            userId: userId);
      });

  /// Asks [userId] to speak. The server limits repeats, so "too soon" means
  /// someone has just asked and is reported like a sent request.
  Future<void> askToSpeak(String userId) => _runModeration(() async {
        final credentials = await _credentials();
        try {
          await _api.requestToSpeak(
              token: credentials.token,
              sessionId: credentials.sessionId,
              liveSessionId: _liveSessionId!,
              userId: userId);
        } on DioException catch (error) {
          if (error.response?.statusCode != 429) rethrow;
        }
        if (!mounted || _liveSessionId == null) return;
        _askedToSpeakTimers[userId]?.cancel();
        _askedToSpeakTimers[userId] = Timer(askToSpeakCooldown, () {
          _askedToSpeakTimers.remove(userId);
          state = state.copyWith(
              askedToSpeakUserIds: {...state.askedToSpeakUserIds}
                ..remove(userId));
        });
        state = state.copyWith(
            askedToSpeakUserIds: {...state.askedToSpeakUserIds, userId});
      });

  Future<void> removeParticipant(String userId) => _runModeration(() async {
        final credentials = await _credentials();
        await _api.removeParticipant(
            token: credentials.token,
            sessionId: credentials.sessionId,
            liveSessionId: _liveSessionId!,
            userId: userId);
      });

  Future<void> endSession() => _runModeration(() async {
        state = state.copyWith(isDeparting: true);
        try {
          final credentials = await _credentials();
          await _api.end(
              token: credentials.token,
              sessionId: credentials.sessionId,
              liveSessionId: _liveSessionId!);
        } catch (error) {
          // Someone else, or a time limit, ended it first.
          if (!_isConflict(error)) {
            if (mounted) {
              state = state.copyWith(isDeparting: false);
              _applyMediaConnection();
            }
            rethrow;
          }
        }
        if (!mounted) return;
        state = state.copyWith(isDeparting: false);
        await _showEnded();
      });

  Future<void> _runModeration(Future<void> Function() action) async {
    final liveSessionId = _liveSessionId;
    if (!state.isModerator || liveSessionId == null) return;
    try {
      await action();
      state = state.copyWith(clearActionError: true);
    } catch (error) {
      // The room stays connected; only the failed action is reported.
      state = state.copyWith(actionErrorMessage: error.toString());
      // A refusal may mean the role changed: read it again (T007a).
      if (error is DioException && error.response?.statusCode == 403) {
        await _refreshRole(liveSessionId);
      }
    }
  }

  Future<void> _refreshRole(String liveSessionId) async {
    try {
      final credentials = await _credentials();
      final participants = await _api.participants(
          token: credentials.token,
          sessionId: credentials.sessionId,
          liveSessionId: liveSessionId);
      if (!mounted || _liveSessionId != liveSessionId) return;
      state = state.copyWith(participants: participants);
      _followRole(participants);
    } catch (error) {
      debugPrint('Reading the role again failed: ${error.runtimeType}');
    }
  }

  /// Follows the role the server shows for this person in [participants]:
  /// teachers and supervisors manage the room (the server's moderator rule).
  void _followRole(List<SessionParticipant> participants) {
    final me = state.currentUserId;
    if (me == null || _moderatorFloor) return;
    for (final participant in participants) {
      if (participant.userId != me) continue;
      final isModerator = participant.role.isStaff;
      if (isModerator == state.isModerator) return;
      state = state.copyWith(isModerator: isModerator);
      _queue?.setManager(isModerator);
      return;
    }
  }

  void _applyEvent(RealtimeSessionEvent event) {
    _queue?.handleRealtimeEvent(event);
    switch (event) {
      // Snapshots are authoritative and never deduplicated.
      case SessionSnapshotEvent():
        _lastEventKey = null;
        state = state.copyWith(
            participants: event.participants, isLocked: event.isLocked);
      case ParticipantJoinedEvent():
        if (_skipDuplicate('joined:${event.userId}')) return;
        final participants = [...state.participants];
        final index = participants.indexWhere((p) => p.userId == event.userId);
        final joined = SessionParticipant(
            userId: event.userId,
            displayName: event.displayName,
            role: event.role,
            isCurrentlyPresent: true);
        if (index == -1) {
          participants.add(joined);
        } else {
          participants[index] = joined;
        }
        state = state.copyWith(participants: participants);
      case ParticipantLeftEvent():
        if (_skipDuplicate('left:${event.userId}')) return;
        state = state.copyWith(
            participants: _markAbsent(state.participants, event.userId));
      case ParticipantRemovedEvent():
        if (_skipDuplicate('removed:${event.userId}')) return;
        state = state.copyWith(
            participants: _markAbsent(state.participants, event.userId));
      case HandRaisedEvent():
        if (_skipDuplicate('raised:${event.participantId}')) return;
        state = state.copyWith(
            participants: _withHand(state.participants, event.participantId,
                event.at ?? DateTime.fromMillisecondsSinceEpoch(0)));
      case HandLoweredEvent():
        if (_skipDuplicate('lowered:${event.participantId}')) return;
        state = state.copyWith(
            participants: _lowerHand(state.participants, event.participantId));
      case LockChangedEvent():
        if (_skipDuplicate('lock:${event.locked}')) return;
        state = state.copyWith(isLocked: event.locked);
      case SessionEndedEvent():
        if (_skipDuplicate('ended:${event.endReason ?? ''}')) return;
        state = state.copyWith(
            status: SessionRoomStatus.ended,
            recovery: SessionRoomRecovery.terminal);
        unawaited(_stopMedia());
      case SpeakRequestedEvent():
        if (!state.isAudioLive || !_seenSpeakRequestIds.add(event.eventId)) {
          return;
        }
        _speakRequestTimer?.cancel();
        _speakRequestTimer = Timer(speakRequestLifetime, dismissSpeakRequest);
        state = state.copyWith(speakRequest: event);
    }
  }

  /// At-least-once delivery: skip an identical consecutive event
  /// (type + affected participant) per `ws_events.md` dedup guidance.
  bool _skipDuplicate(String key) {
    if (key == _lastEventKey) return true;
    _lastEventKey = key;
    return false;
  }

  static List<SessionParticipant> _markAbsent(
      List<SessionParticipant> participants, String userId) {
    return participants
        .map((p) =>
            p.userId == userId ? p.copyWith(isCurrentlyPresent: false) : p)
        .toList(growable: false);
  }

  /// Hand events for participants outside the current snapshot are ignored;
  /// the next authoritative snapshot reconciles them.
  static List<SessionParticipant> _withHand(
      List<SessionParticipant> participants,
      String participantId,
      DateTime raisedAt) {
    return participants
        .map((p) =>
            p.userId == participantId ? p.copyWith(handRaisedAt: raisedAt) : p)
        .toList(growable: false);
  }

  static List<SessionParticipant> _lowerHand(
      List<SessionParticipant> participants, String participantId) {
    return participants
        .map((p) =>
            p.userId == participantId ? p.copyWith(handLowered: true) : p)
        .toList(growable: false);
  }

  @override
  void dispose() {
    final wasMicrophoneActive = isMicrophoneActive;
    _queueListener?.call();
    _serviceListener?.call();
    _subscription?.cancel();
    _interruptionWatch?.cancel();
    _speakRequestTimer?.cancel();
    for (final timer in _askedToSpeakTimers.values) {
      timer.cancel();
    }
    _mediaSession.microphoneEnabled.removeListener(_applyMicrophoneState);
    _mediaSession.connected.removeListener(_applyMediaConnection);
    _mediaSession.participantChanges
        .removeListener(_scheduleParticipantRefresh);
    _participantRefresh?.cancel();
    _reconnectTimer?.cancel();
    unawaited(_realtime.dispose());
    _closedNoticeTimer?.cancel();
    unawaited(_noticePresses.close());
    unawaited(_disconnectMedia(wasMicrophoneActive));
    super.dispose();
  }
}

final sessionRoomControllerProvider = StateNotifierProvider.family<
    SessionRoomController, SessionRoomState, String>((ref, liveSessionId) {
  final auth = ref.watch(authControllerProvider);
  return SessionRoomController(ref.watch(sessionApiClientProvider), () async {
    final user = ref.read(firebaseAuthProvider).currentUser;
    final sessionId = auth.sessionId;
    final token = await user?.getIdToken();
    if (token == null ||
        token.isEmpty ||
        sessionId == null ||
        sessionId.isEmpty) {
      throw const SignedOutException();
    }
    final tokenValue = token;
    final sessionValue = sessionId;
    return (token: tokenValue, sessionId: sessionValue);
  }, ref.watch(mediaSessionProvider),
      realtime: ref.watch(realtimeSessionClientProvider),
      queue: ref.watch(queueControllerProvider(liveSessionId).notifier),
      currentUserId: auth.user?.id,
      microphonePermission: ref.watch(microphonePermissionProvider),
      microphoneDisclosure: ref.watch(microphoneDisclosureProvider),
      interruptions: ref.watch(audioInterruptionsProvider),
      liveRoomService: ref.watch(liveRoomServiceProvider));
});
