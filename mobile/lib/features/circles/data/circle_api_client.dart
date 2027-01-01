import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';

/// A role in a circle. [unknown] is one that this version does not know; like a
/// student's, it manages nothing.
enum CircleRole {
  student,
  supervisor,
  teacher,
  unknown;

  /// Whether the role manages the circle and its sessions.
  bool get isStaff => this == teacher || this == supervisor;
}

class CircleUser {
  const CircleUser({required this.id, required this.displayName});

  final String id;
  final String displayName;

  factory CircleUser.fromJson(Map<String, dynamic> json) => CircleUser(
        id: json['id'] as String,
        displayName: json['display_name'] as String,
      );
}

class CreateCircleRequest {
  const CreateCircleRequest({
    required this.name,
    this.description,
    this.rules,
    this.maxCapacity = circleMaxCapacity,
    this.isPrivate = false,
    this.genderRestriction = 'unspecified',
    this.language = 'ar',
    this.backupSupervisorUserId,
    this.joinPolicy = joinPolicyOpen,
  });

  final String name;
  final String? description;
  final String? rules;
  final int maxCapacity;
  final bool isPrivate;
  final String genderRestriction;
  final String language;
  final String? backupSupervisorUserId;
  final String joinPolicy;

  Map<String, dynamic> toJson() => {
        'name': name,
        if (description != null) 'description': description,
        if (rules != null) 'rules': rules,
        'max_capacity': maxCapacity,
        'is_private': isPrivate,
        'gender_restriction': genderRestriction,
        'language': language,
        if (backupSupervisorUserId != null)
          'backup_supervisor_user_id': backupSupervisorUserId,
        'join_policy': joinPolicy,
      };
}

/// Default and largest student capacity of a circle (FR-002).
const circleMaxCapacity = 30;

/// Smallest student capacity of a circle.
const circleMinCapacity = 2;

/// Anyone may join a circle with this policy at once.
const joinPolicyOpen = 'open';

/// A teacher or supervisor accepts each person who asks to join (ADR-039).
const joinPolicyApproval = 'approval';

/// The full set of editable circle details sent to `PUT /circles/{id}`.
/// A null description or rules clears the stored value.
class UpdateCircleRequest {
  const UpdateCircleRequest({
    required this.name,
    required this.description,
    required this.rules,
    required this.maxCapacity,
    required this.isPrivate,
    required this.genderRestriction,
    required this.language,
    required this.joinPolicy,
  });

  final String name;
  final String? description;
  final String? rules;
  final int maxCapacity;
  final bool isPrivate;
  final String genderRestriction;
  final String language;
  final String joinPolicy;

  Map<String, dynamic> toJson() => {
        'name': name,
        'description': description,
        'rules': rules,
        'max_capacity': maxCapacity,
        'is_private': isPrivate,
        'gender_restriction': genderRestriction,
        'language': language,
        'join_policy': joinPolicy,
      };
}

class CircleResponse {
  const CircleResponse({
    required this.id,
    required this.name,
    required this.inviteCode,
    required this.inviteLink,
    this.description,
    this.rules,
    this.maxCapacity = circleMaxCapacity,
    this.isPrivate = false,
    this.genderRestriction = 'unspecified',
    this.language = 'ar',
    this.joinPolicy = joinPolicyOpen,
    required this.createdAt,
    this.isArchived = false,
    this.canTakeOver = false,
  });

  final String id;
  final String name;
  final String inviteCode;
  final String inviteLink;
  final String? description;
  final String? rules;
  final int maxCapacity;
  final bool isPrivate;
  final String genderRestriction;
  final String language;
  final String joinPolicy;
  final DateTime createdAt;
  final bool isArchived;

  /// The caller may take this archived circle over and reopen it: they are its
  /// teacher or supervisor and its owner's account is erased or closed by staff (F-001 T149, F-022).
  final bool canTakeOver;

  factory CircleResponse.fromJson(Map<String, dynamic> json) => CircleResponse(
        id: json['id'] as String,
        name: json['name'] as String,
        inviteCode: json['invite_code'] as String,
        inviteLink: json['invite_link'] as String,
        description: json['description'] as String?,
        rules: json['rules'] as String?,
        maxCapacity: json['max_capacity'] as int? ?? circleMaxCapacity,
        isPrivate: json['is_private'] as bool? ?? false,
        genderRestriction:
            json['gender_restriction'] as String? ?? 'unspecified',
        language: json['language'] as String? ?? 'ar',
        joinPolicy: json['join_policy'] as String? ?? joinPolicyOpen,
        createdAt: DateTime.parse(json['created_at'] as String),
        isArchived: json['is_archived'] as bool? ?? false,
        canTakeOver: json['can_take_over'] as bool? ?? false,
      );

  CircleSummary toSummary() => CircleSummary(
        id: id,
        name: name,
        description: description,
        maxCapacity: maxCapacity,
        genderRestriction: genderRestriction,
        language: language,
        joinPolicy: joinPolicy,
        createdAt: createdAt,
      );
}

class CircleMember {
  const CircleMember({
    required this.userId,
    required this.displayName,
    required this.role,
    required this.joinedAt,
  });

  final String userId;
  final String displayName;
  final CircleRole role;
  final DateTime joinedAt;

  factory CircleMember.fromJson(Map<String, dynamic> json) => CircleMember(
        userId: json['user_id'] as String,
        displayName: json['display_name'] as String,
        role: CircleRole.values.byNameOr(json['role'], CircleRole.unknown),
        joinedAt: DateTime.parse(json['joined_at'] as String),
      );
}

class CircleSummary {
  const CircleSummary({
    required this.id,
    required this.name,
    required this.description,
    required this.maxCapacity,
    required this.genderRestriction,
    required this.language,
    this.joinPolicy = joinPolicyOpen,
    required this.createdAt,
  });

  final String id;
  final String name;
  final String? description;
  final int maxCapacity;
  final String genderRestriction;
  final String language;
  final String joinPolicy;
  final DateTime createdAt;

  factory CircleSummary.fromJson(Map<String, dynamic> json) => CircleSummary(
        id: json['id'] as String,
        name: json['name'] as String,
        description: json['description'] as String?,
        maxCapacity: json['max_capacity'] as int,
        genderRestriction: json['gender_restriction'] as String,
        language: json['language'] as String,
        joinPolicy: json['join_policy'] as String? ?? joinPolicyOpen,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class CircleDiscoveryPage {
  const CircleDiscoveryPage({required this.circles, this.nextCursor});

  final List<CircleSummary> circles;
  final String? nextCursor;
}

class AssignCircleRoleRequest {
  const AssignCircleRoleRequest({required this.role});

  final CircleRole role;

  Map<String, dynamic> toJson() => {'role': role.name};
}

class CircleRoleAssignmentResponse {
  const CircleRoleAssignmentResponse({
    required this.circleId,
    required this.userId,
    required this.role,
  });

  final String circleId;
  final String userId;
  final CircleRole role;

  factory CircleRoleAssignmentResponse.fromJson(Map<String, dynamic> json) =>
      CircleRoleAssignmentResponse(
        circleId: json['circle_id'] as String,
        userId: json['user_id'] as String,
        role: CircleRole.values.byNameOr(json['role'], CircleRole.unknown),
      );
}

class CircleInviteResponse {
  const CircleInviteResponse(
      {required this.inviteCode, required this.inviteLink});

  final String inviteCode;
  final String inviteLink;

  factory CircleInviteResponse.fromJson(Map<String, dynamic> json) =>
      CircleInviteResponse(
        inviteCode: json['invite_code'] as String,
        inviteLink: json['invite_link'] as String,
      );
}

class CircleInvitation {
  const CircleInvitation({
    required this.id,
    required this.circleId,
    required this.inviterUserId,
    required this.recipientUserId,
    required this.role,
    required this.state,
    required this.createdAt,
  });

  final String id;
  final String circleId;
  final String inviterUserId;
  final String recipientUserId;
  final CircleRole role;
  final String state;
  final DateTime createdAt;

  factory CircleInvitation.fromJson(Map<String, dynamic> json) =>
      CircleInvitation(
        id: json['id'] as String,
        circleId: json['circle_id'] as String,
        inviterUserId: json['inviter_user_id'] as String,
        recipientUserId: json['recipient_user_id'] as String,
        role: CircleRole.values.byNameOr(json['role'], CircleRole.unknown),
        state: json['state'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

/// A request to join a circle that needs approval (ADR-039).
class JoinRequest {
  const JoinRequest({
    required this.id,
    required this.circleId,
    required this.circleName,
    required this.requesterUserId,
    required this.requesterDisplayName,
    required this.state,
    required this.createdAt,
  });

  final String id;
  final String circleId;
  final String circleName;
  final String requesterUserId;
  final String requesterDisplayName;

  /// pending, accepted, declined or cancelled.
  final String state;
  final DateTime createdAt;

  factory JoinRequest.fromJson(Map<String, dynamic> json) => JoinRequest(
        id: json['id'] as String,
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String? ?? '',
        requesterUserId: json['requester_user_id'] as String,
        requesterDisplayName: json['requester_display_name'] as String? ?? '',
        state: json['state'] as String,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

/// What a join did: [circle] when the person joined, [request] when the
/// circle needs approval and the request now waits (HTTP 202).
class CircleJoinOutcome {
  const CircleJoinOutcome.joined(CircleResponse this.circle) : request = null;

  const CircleJoinOutcome.requested(JoinRequest this.request) : circle = null;

  final CircleResponse? circle;
  final JoinRequest? request;
}

/// [unavailable] is an unexpired request that can no longer be accepted.
enum OwnershipTransferState {
  pending,
  accepted,
  refused,
  cancelled,
  expired,
  unavailable,

  /// A state that this version does not know.
  unknown,
}

/// A request to take over a circle.
class OwnershipTransfer {
  const OwnershipTransfer({
    required this.id,
    required this.circleId,
    required this.circleName,
    required this.fromUserId,
    required this.fromDisplayName,
    required this.toUserId,
    required this.toDisplayName,
    required this.state,
    required this.expiresAt,
  });

  final String id;
  final String circleId;
  final String circleName;
  final String fromUserId;
  final String fromDisplayName;
  final String toUserId;
  final String toDisplayName;
  final OwnershipTransferState state;
  final DateTime expiresAt;

  factory OwnershipTransfer.fromJson(Map<String, dynamic> json) =>
      OwnershipTransfer(
        id: json['id'] as String,
        circleId: json['circle_id'] as String,
        circleName: json['circle_name'] as String,
        fromUserId: json['from_user_id'] as String,
        fromDisplayName: json['from_display_name'] as String,
        toUserId: json['to_user_id'] as String,
        toDisplayName: json['to_display_name'] as String,
        state: OwnershipTransferState.values
            .byNameOr(json['state'], OwnershipTransferState.unknown),
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );
}

class CircleApiClient {
  CircleApiClient(this._dio);

  final Dio _dio;

  Future<CircleResponse> getCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles/$circleId',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleResponse.fromJson(response.data!);
  }

  Future<List<CircleMember>> listCircleMembers({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles/$circleId/members',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    final data = (response.data?['data'] as List<dynamic>? ?? const []);
    return data
        .whereType<Map<String, dynamic>>()
        .map(CircleMember.fromJson)
        .toList(growable: false);
  }

  Future<CircleResponse> createCircle({
    required String firebaseIdToken,
    required String sessionId,
    required CreateCircleRequest request,
    required String idempotencyKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles',
      data: request.toJson(),
      options: Options(
        headers: {
          ..._bearerHeader(firebaseIdToken),
          'X-Halaqaty-Session-ID': sessionId,
          'Idempotency-Key': idempotencyKey,
        },
      ),
    );
    return CircleResponse.fromJson(response.data as Map<String, dynamic>);
  }

  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _summaries(response.data?['data']);
  }

  Future<CircleDiscoveryPage> discoverCircles({
    required String firebaseIdToken,
    required String sessionId,
    String? query,
    String? cursor,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles/discover',
      queryParameters: {
        if (query != null && query.isNotEmpty) 'query': query,
        if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      },
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleDiscoveryPage(
      circles: _summaries(response.data?['data']),
      nextCursor: response.data?['next_cursor'] as String?,
    );
  }

  Future<CircleJoinOutcome> joinPublicCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/join',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _joinOutcome(response);
  }

  Future<CircleJoinOutcome> joinCircleByInvite({
    required String firebaseIdToken,
    required String sessionId,
    required String inviteCode,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/join',
      data: {'invite_code': inviteCode},
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _joinOutcome(response);
  }

  CircleJoinOutcome _joinOutcome(Response<Map<String, dynamic>> response) {
    final body = response.data!;
    return response.statusCode == 202
        ? CircleJoinOutcome.requested(JoinRequest.fromJson(body))
        : CircleJoinOutcome.joined(CircleResponse.fromJson(body));
  }

  /// The requests that wait in a circle, oldest first (teacher or supervisor).
  Future<List<JoinRequest>> listJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles/$circleId/join-requests',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _joinRequests(response.data?['data']);
  }

  /// Accepts ([accept] true) or declines a waiting request.
  Future<JoinRequest> answerJoinRequest({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String requestId,
    required bool accept,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/join-requests/$requestId/'
      '${accept ? 'accept' : 'decline'}',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return JoinRequest.fromJson(response.data!);
  }

  /// The person's own waiting requests, newest first.
  Future<List<JoinRequest>> listMyJoinRequests({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/me/join-requests',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _joinRequests(response.data?['data']);
  }

  /// Withdraws the person's own waiting request to join [circleId].
  Future<void> cancelMyJoinRequest({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) =>
      _dio.delete<void>(
        '/circles/$circleId/join-requests/mine',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  /// Switches a circle between [joinPolicyOpen] and [joinPolicyApproval].
  /// A supervisor may send only this field.
  Future<CircleResponse> setJoinPolicy({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String joinPolicy,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/circles/$circleId',
      data: {'join_policy': joinPolicy},
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleResponse.fromJson(response.data!);
  }

  Future<CircleRoleAssignmentResponse> assignMemberRole({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String userId,
    required AssignCircleRoleRequest request,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/circles/$circleId/members/$userId/role',
      data: request.toJson(),
      options: Options(
        headers: {
          ..._bearerHeader(firebaseIdToken),
          'X-Halaqaty-Session-ID': sessionId,
        },
      ),
    );
    return CircleRoleAssignmentResponse.fromJson(
      response.data as Map<String, dynamic>,
    );
  }

  Future<CircleInvitation> createCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String recipientUserId,
    required CircleRole role,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/invitations',
      data: {'recipient_user_id': recipientUserId, 'role': role.name},
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleInvitation.fromJson(response.data!);
  }

  Future<List<CircleInvitation>> listCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/circles/$circleId/invitations',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _invitations(response.data?['data']);
  }

  Future<List<CircleInvitation>> listMyCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/me/circle-invitations',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return _invitations(response.data?['data']);
  }

  Future<CircleInvitation> acceptCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String invitationId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circle-invitations/$invitationId/accept',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleInvitation.fromJson(response.data!);
  }

  Future<void> revokeCircleInvitation({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String invitationId,
  }) =>
      _dio.delete<void>(
        '/circles/$circleId/invitations/$invitationId',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  Future<OwnershipTransfer> createOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String recipientUserId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/ownership-transfer',
      data: {'recipient_user_id': recipientUserId},
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return OwnershipTransfer.fromJson(response.data!);
  }

  Future<void> cancelOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) =>
      _dio.delete<void>(
        '/circles/$circleId/ownership-transfer',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  /// Requests waiting for my answer, newest first.
  Future<List<OwnershipTransfer>> listMyOwnershipTransfers({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<List<dynamic>>(
      '/users/me/ownership-transfers',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return response.data!
        .cast<Map<String, dynamic>>()
        .map(OwnershipTransfer.fromJson)
        .toList(growable: false);
  }

  Future<void> answerOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String transferId,
    required bool accepts,
  }) =>
      _dio.post<void>(
        '/ownership-transfers/$transferId/${accepts ? 'accept' : 'refuse'}',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  Future<void> removeMember({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String userId,
  }) =>
      _dio.delete<void>(
        '/circles/$circleId/members/$userId',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  Future<CircleInviteResponse> refreshInviteCode({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/invite-code/refresh',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleInviteResponse.fromJson(response.data!);
  }

  Future<CircleResponse> updateCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required UpdateCircleRequest request,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/circles/$circleId',
      data: request.toJson(),
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleResponse.fromJson(response.data!);
  }

  Future<void> leaveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) =>
      _dio.post<void>(
        '/circles/$circleId/leave',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  /// Takes over an archived circle whose owner is erased, and reopens it.
  Future<CircleResponse> takeOverCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/circles/$circleId/takeover',
      options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
    );
    return CircleResponse.fromJson(response.data!);
  }

  Future<void> archiveCircle({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) =>
      _dio.delete<void>(
        '/circles/$circleId',
        options: Options(headers: _authHeaders(firebaseIdToken, sessionId)),
      );

  Future<List<CircleUser>> searchUsers({
    required String firebaseIdToken,
    required String sessionId,
    required String query,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/users/search',
      queryParameters: {'q': query},
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
    final data = (response.data?['data'] as List<dynamic>? ?? const []);
    return data
        .whereType<Map<String, dynamic>>()
        .map(CircleUser.fromJson)
        .toList(growable: false);
  }

  Map<String, String> _bearerHeader(String token) =>
      {'Authorization': 'Bearer $token'};

  Map<String, String> _authHeaders(String token, String sessionId) => {
        ..._bearerHeader(token),
        'X-Halaqaty-Session-ID': sessionId,
      };

  List<CircleSummary> _summaries(dynamic payload) =>
      (payload as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CircleSummary.fromJson)
          .toList(growable: false);

  List<JoinRequest> _joinRequests(dynamic payload) =>
      (payload as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(JoinRequest.fromJson)
          .toList(growable: false);

  List<CircleInvitation> _invitations(dynamic payload) =>
      (payload as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(CircleInvitation.fromJson)
          .toList(growable: false);
}

final circleApiClientProvider = Provider<CircleApiClient>((ref) {
  return CircleApiClient(ref.watch(dioProvider));
});
