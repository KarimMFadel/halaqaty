import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

enum CircleJoinFailure {
  invalidInvite,
  unavailable,
  alreadyMember,
  full,
  archived,
  membershipLimit,
  privateCircle,
  askedTooSoon,
  sessionExpired,
  network,
  unknown,
}

/// How a join attempt ended: the person [joined], or the circle needs
/// approval and their request now waits ([requested]), or it [failed].
enum CircleJoinAttempt { joined, requested, failed }

/// How withdrawing a join request ended.
enum JoinRequestWithdrawal { withdrawn, alreadyAnswered, failed }

class CircleDiscoveryState {
  const CircleDiscoveryState({
    this.myCircles = const [],
    this.publicCircles = const [],
    this.myJoinRequests = const [],
    this.nextCursor,
    this.isLoading = false,
    this.joiningCircleId,
    this.failure,
    this.myCirclesFailure,
    this.publicCirclesFailure,
  });

  final List<CircleSummary> myCircles;
  final List<CircleSummary> publicCircles;

  /// The person's own requests that wait for a teacher or supervisor.
  final List<JoinRequest> myJoinRequests;
  final String? nextCursor;
  final bool isLoading;
  final String? joiningCircleId;
  final CircleJoinFailure? failure;
  final CircleJoinFailure? myCirclesFailure;
  final CircleJoinFailure? publicCirclesFailure;

  CircleDiscoveryState copyWith({
    List<CircleSummary>? myCircles,
    List<CircleSummary>? publicCircles,
    List<JoinRequest>? myJoinRequests,
    String? nextCursor,
    bool? isLoading,
    String? joiningCircleId,
    CircleJoinFailure? failure,
    CircleJoinFailure? myCirclesFailure,
    CircleJoinFailure? publicCirclesFailure,
    bool clearJoining = false,
    bool clearFailure = false,
    bool clearMyCirclesFailure = false,
    bool clearPublicCirclesFailure = false,
    bool clearNextCursor = false,
  }) {
    return CircleDiscoveryState(
      myCircles: myCircles ?? this.myCircles,
      publicCircles: publicCircles ?? this.publicCircles,
      myJoinRequests: myJoinRequests ?? this.myJoinRequests,
      nextCursor: clearNextCursor ? null : (nextCursor ?? this.nextCursor),
      isLoading: isLoading ?? this.isLoading,
      joiningCircleId:
          clearJoining ? null : (joiningCircleId ?? this.joiningCircleId),
      failure: clearFailure ? null : (failure ?? this.failure),
      myCirclesFailure: clearMyCirclesFailure
          ? null
          : (myCirclesFailure ?? this.myCirclesFailure),
      publicCirclesFailure: clearPublicCirclesFailure
          ? null
          : (publicCirclesFailure ?? this.publicCirclesFailure),
    );
  }
}

class CircleDiscoveryController extends StateNotifier<CircleDiscoveryState> {
  CircleDiscoveryController({
    required CircleApiClient apiClient,
    required Future<String?> Function() loadFirebaseIdToken,
    required AuthState Function() readAuthState,
    required Future<void> Function() logout,
  })  : _apiClient = apiClient,
        _loadFirebaseIdToken = loadFirebaseIdToken,
        _readAuthState = readAuthState,
        _logout = logout,
        super(const CircleDiscoveryState());

  static final _inviteCode =
      RegExp(r'^HLQ-[A-HJ-NP-Z2-9]{4}([A-HJ-NP-Z2-9]{8})?$');

  final CircleApiClient _apiClient;
  final Future<String?> Function() _loadFirebaseIdToken;
  final AuthState Function() _readAuthState;
  final Future<void> Function() _logout;

  /// Drops a circle the user has just left from the loaded list.
  void forgetCircle(String circleId) {
    state = state.copyWith(
      myCircles: [
        for (final circle in state.myCircles)
          if (circle.id != circleId) circle,
      ],
    );
  }

  Future<void> loadMyCircles() async {
    state = state.copyWith(
      isLoading: true,
      clearFailure: true,
      clearMyCirclesFailure: true,
    );
    try {
      final credentials = await _credentials(
        onFailure: (failure) => state = state.copyWith(
          isLoading: false,
          myCirclesFailure: failure,
        ),
      );
      if (credentials == null) {
        debugPrint('loadMyCircles: no credentials (session/token missing)');
        return;
      }
      final circles = await _apiClient.listCircles(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
      );
      debugPrint('loadMyCircles: loaded ${circles.length} circles');
      final joined = {for (final circle in circles) circle.id};
      state = state.copyWith(
        myCircles: circles,
        // A request that was accepted is a membership now.
        myJoinRequests: [
          for (final request in state.myJoinRequests)
            if (!joined.contains(request.circleId)) request,
        ],
        isLoading: false,
        clearFailure: true,
        clearMyCirclesFailure: true,
      );
    } on FirebaseAuthException catch (error) {
      debugPrint('loadMyCircles: FirebaseAuthException ${error.code}');
      state = state.copyWith(
        isLoading: false,
        myCirclesFailure: CircleJoinFailure.sessionExpired,
      );
    } on DioException catch (error) {
      debugPrint(
        'loadMyCircles: DioException ${error.type} '
        '${error.response?.statusCode}',
      );
      state = state.copyWith(
        isLoading: false,
        myCirclesFailure: await _failureFrom(error),
      );
    }
  }

  Future<void> discover({String? query, String? cursor}) async {
    state = state.copyWith(
      isLoading: true,
      clearFailure: true,
      clearPublicCirclesFailure: true,
    );
    try {
      final credentials = await _credentials(
        onFailure: (failure) => state = state.copyWith(
          isLoading: false,
          publicCirclesFailure: failure,
        ),
      );
      if (credentials == null) return;
      final page = await _apiClient.discoverCircles(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
        query: query?.trim(),
        cursor: cursor,
      );
      state = state.copyWith(
        publicCircles: page.circles,
        nextCursor: page.nextCursor,
        clearNextCursor: page.nextCursor == null,
        isLoading: false,
        clearFailure: true,
        clearPublicCirclesFailure: true,
      );
    } on FirebaseAuthException {
      state = state.copyWith(
        isLoading: false,
        publicCirclesFailure: CircleJoinFailure.sessionExpired,
      );
    } on DioException catch (error) {
      state = state.copyWith(
        isLoading: false,
        publicCirclesFailure: await _failureFrom(error),
      );
    }
  }

  Future<({CircleJoinAttempt attempt, CircleJoinFailure? failure})?> joinPublic(
      CircleSummary circle) async {
    if (state.joiningCircleId != null) return null;
    state = state.copyWith(joiningCircleId: circle.id, clearFailure: true);
    try {
      final credentials = await _credentials(onFailure: (_) {});
      if (credentials == null) {
        state = state.copyWith(clearJoining: true);
        return (
          attempt: CircleJoinAttempt.failed,
          failure: CircleJoinFailure.sessionExpired
        );
      }
      final outcome = await _apiClient.joinPublicCircle(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
        circleId: circle.id,
      );
      final attempt = _record(outcome);
      if (attempt == CircleJoinAttempt.joined) {
        state = state.copyWith(
          publicCircles: state.publicCircles
              .where((item) => item.id != circle.id)
              .toList(growable: false),
        );
      }
      state = state.copyWith(clearJoining: true);
      return (attempt: attempt, failure: null);
    } on FirebaseAuthException {
      state = state.copyWith(clearJoining: true);
      return (
        attempt: CircleJoinAttempt.failed,
        failure: CircleJoinFailure.sessionExpired
      );
    } on DioException catch (error) {
      final failure = await _failureFrom(error, invite: false);
      if (failure == CircleJoinFailure.alreadyMember) {
        state = state.copyWith(
          myCircles: _addCircle(state.myCircles, circle),
          publicCircles: state.publicCircles
              .where((item) => item.id != circle.id)
              .toList(growable: false),
        );
      }
      state = state.copyWith(clearJoining: true);
      return (attempt: CircleJoinAttempt.failed, failure: failure);
    }
  }

  Future<CircleJoinAttempt> joinInvite(String input) async {
    if (state.joiningCircleId != null) return CircleJoinAttempt.failed;
    final inviteCode = normalizeInvite(input);
    if (inviteCode == null) {
      _fail(CircleJoinFailure.invalidInvite);
      return CircleJoinAttempt.failed;
    }
    state = state.copyWith(joiningCircleId: inviteCode, clearFailure: true);
    try {
      final credentials = await _credentials();
      if (credentials == null) return CircleJoinAttempt.failed;
      final outcome = await _apiClient.joinCircleByInvite(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
        inviteCode: inviteCode,
      );
      final attempt = _record(outcome);
      state = state.copyWith(clearJoining: true, clearFailure: true);
      return attempt;
    } on FirebaseAuthException {
      _fail(CircleJoinFailure.sessionExpired);
    } on DioException catch (error) {
      _fail(await _failureFrom(error));
    }
    return CircleJoinAttempt.failed;
  }

  /// Loads the person's own waiting requests. A failure keeps the last list:
  /// the circles themselves still load and show their own error.
  Future<void> loadMyJoinRequests() async {
    try {
      final credentials = await _credentials(onFailure: (_) {});
      if (credentials == null) return;
      final requests = await _apiClient.listMyJoinRequests(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
      );
      state = state.copyWith(myJoinRequests: requests);
    } on FirebaseAuthException {
      return;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) await _logout();
    }
  }

  /// Withdraws the person's waiting request to join [circleId].
  Future<JoinRequestWithdrawal> cancelMyJoinRequest(String circleId) async {
    try {
      final credentials = await _credentials(onFailure: (_) {});
      if (credentials == null) return JoinRequestWithdrawal.failed;
      await _apiClient.cancelMyJoinRequest(
        firebaseIdToken: credentials.$1,
        sessionId: credentials.$2,
        circleId: circleId,
      );
      state = state.copyWith(myJoinRequests: _withoutRequest(circleId));
      return JoinRequestWithdrawal.withdrawn;
    } on FirebaseAuthException {
      return JoinRequestWithdrawal.failed;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) await _logout();
      if (error.response?.statusCode != 404) {
        return JoinRequestWithdrawal.failed;
      }
      // Answered or withdrawn meanwhile: an accepted one is a membership now.
      state = state.copyWith(myJoinRequests: _withoutRequest(circleId));
      await loadMyCircles();
      return JoinRequestWithdrawal.alreadyAnswered;
    }
  }

  CircleJoinAttempt _record(CircleJoinOutcome outcome) {
    if (outcome.request case final request?) {
      state = state.copyWith(myJoinRequests: [
        request,
        ..._withoutRequest(request.circleId),
      ]);
      return CircleJoinAttempt.requested;
    }
    final circle = outcome.circle!;
    state = state.copyWith(
      myCircles: _addCircle(state.myCircles, circle.toSummary()),
      myJoinRequests: _withoutRequest(circle.id),
    );
    return CircleJoinAttempt.joined;
  }

  List<JoinRequest> _withoutRequest(String circleId) => [
        for (final request in state.myJoinRequests)
          if (request.circleId != circleId) request,
      ];

  String? normalizeInvite(String input) {
    final value = input.trim();
    final code = value.toUpperCase();
    if (_inviteCode.hasMatch(code)) return code;
    final uri = Uri.tryParse(value);
    if (uri == null ||
        uri.scheme.toLowerCase() != 'https' ||
        uri.host.toLowerCase() != 'halaqaty.app' ||
        uri.pathSegments.length != 2 ||
        uri.pathSegments.first.toLowerCase() != 'join') {
      return null;
    }
    final linkCode = uri.pathSegments.last.toUpperCase();
    return _inviteCode.hasMatch(linkCode) ? linkCode : null;
  }

  Future<(String, String)?> _credentials({
    void Function(CircleJoinFailure failure)? onFailure,
  }) async {
    final sessionId = _readAuthState().sessionId;
    final token = await _loadFirebaseIdToken();
    if (token == null ||
        token.isEmpty ||
        sessionId == null ||
        sessionId.isEmpty) {
      (onFailure ?? _fail)(CircleJoinFailure.sessionExpired);
      return null;
    }
    return (token, sessionId);
  }

  Future<CircleJoinFailure> _failureFrom(DioException error,
      {bool invite = true}) async {
    if (error.response?.statusCode == 401) {
      await _logout();
      return CircleJoinFailure.sessionExpired;
    }
    final responseBody = error.response?.data;
    // Dio adapters and test doubles can materialize JSON maps with different
    // generic arguments. Read the contract structurally, not by exact map
    // generic type, so localized join errors are not downgraded to `unknown`.
    final envelope = responseBody is Map ? responseBody['error'] : null;
    final message = envelope is Map ? envelope['message']?.toString() : null;
    final code = envelope is Map ? envelope['code']?.toString() : null;
    if (code == 'ERR_JOIN_REQUEST_TOO_SOON') {
      return CircleJoinFailure.askedTooSoon;
    }
    return switch (message) {
      'user is already a circle member' => CircleJoinFailure.alreadyMember,
      'circle has reached its maximum capacity' => CircleJoinFailure.full,
      'circle is archived' => CircleJoinFailure.archived,
      'user has reached the maximum of 10 circles' =>
        CircleJoinFailure.membershipLimit,
      'circle is private' => CircleJoinFailure.privateCircle,
      _ when error.response?.statusCode == 404 => invite
          ? CircleJoinFailure.invalidInvite
          : CircleJoinFailure.unavailable,
      _
          when error.type == DioExceptionType.connectionError ||
              error.type == DioExceptionType.connectionTimeout ||
              error.type == DioExceptionType.receiveTimeout ||
              error.type == DioExceptionType.sendTimeout =>
        CircleJoinFailure.network,
      _ => CircleJoinFailure.unknown,
    };
  }

  List<CircleSummary> _addCircle(
    List<CircleSummary> circles,
    CircleSummary joined,
  ) =>
      [
        ...circles.where((circle) => circle.id != joined.id),
        joined,
      ];

  void _fail(CircleJoinFailure failure) {
    state = state.copyWith(
      isLoading: false,
      failure: failure,
      clearJoining: true,
    );
  }
}

/// Invalidate to make an open circles screen load My circles and the waiting
/// requests again, for example after a join request was answered.
final myCirclesRefreshProvider = Provider<Object>((ref) => Object());

final circleDiscoveryControllerProvider =
    StateNotifierProvider<CircleDiscoveryController, CircleDiscoveryState>(
        (ref) {
  return CircleDiscoveryController(
    apiClient: ref.watch(circleApiClientProvider),
    loadFirebaseIdToken: () =>
        ref.read(firebaseAuthProvider).currentUser?.getIdToken() ??
        Future<String?>.value(),
    readAuthState: () => ref.read(authControllerProvider),
    logout: ref.read(authControllerProvider.notifier).logout,
  );
});
