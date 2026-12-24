import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';

class ProfileUser {
  const ProfileUser({
    required this.id,
    required this.firebaseUid,
    this.fullName,
    required this.displayName,
    this.bio,
    this.country,
    required this.preferredLanguage,
    this.timezone = 'UTC',
    this.phone,
    this.birthYear,
    this.isStaff = false,
    required this.createdAt,
  });

  final String id;
  final String firebaseUid;
  final String? fullName;
  final String displayName;
  final String? bio;
  final String? country;
  final String preferredLanguage;

  /// The viewer's stored IANA timezone (F-006). Pre-F-006 profiles were
  /// backfilled to `UTC`, so an old payload without the key falls back to it.
  final String timezone;
  final String? phone;

  /// Seen only by the owner; null until the first completion (OQ-069).
  final int? birthYear;

  /// App staff, who review reports (F-022).
  final bool isStaff;
  final DateTime createdAt;

  factory ProfileUser.fromJson(Map<String, dynamic> json) => ProfileUser(
        id: json['id'] as String,
        firebaseUid: json['firebase_uid'] as String,
        fullName: json['full_name'] as String?,
        displayName: json['display_name'] as String? ?? '',
        bio: json['bio'] as String?,
        country: json['country'] as String?,
        preferredLanguage: json['preferred_language'] as String? ?? 'ar',
        timezone: json['timezone'] as String? ?? 'UTC',
        phone: json['phone'] as String?,
        birthYear: json['birth_year'] as int?,
        isStaff: json['is_staff'] as bool? ?? false,
        createdAt: DateTime.parse(json['created_at'] as String),
      );
}

class UpdateProfileRequest {
  const UpdateProfileRequest({
    this.fullName,
    this.displayName,
    this.bio,
    this.country,
    this.preferredLanguage,
    this.timezone,
    this.phone,
    this.birthDate,
  });

  final String? fullName;
  final String? displayName;
  final String? bio;
  final String? country;
  final String? preferredLanguage;

  /// Optional IANA timezone update; omitted keys preserve the stored value
  /// (contracts/profile-timezone.md).
  final String? timezone;
  final String? phone;

  /// The date of birth as `YYYY-MM-DD`. Required at the first completion;
  /// under 13 on the current UTC day is refused (OQ-069). The server keeps
  /// only the year. There is no picture link: the app shows the first letter
  /// of the name (T156).
  final String? birthDate;

  Map<String, dynamic> toJson() => {
        if (fullName != null) 'full_name': fullName,
        if (displayName != null) 'display_name': displayName,
        if (bio != null) 'bio': bio,
        if (country != null) 'country': country,
        if (preferredLanguage != null) 'preferred_language': preferredLanguage,
        if (timezone != null) 'timezone': timezone,
        if (phone != null) 'phone': phone,
        if (birthDate != null) 'birth_date': birthDate,
      };
}

/// The two ways to close an account.
enum AccountClosureKind { deactivation, deletion }

/// An active circle that the person owns.
class OwnedCircle {
  const OwnedCircle({
    required this.id,
    required this.name,
    required this.hasActiveSession,
    this.transfer,
  });

  final String id;
  final String name;
  final bool hasActiveSession;

  /// The last request to hand the circle over.
  final OwnershipTransfer? transfer;

  bool get isWaiting => transfer?.state == OwnershipTransferState.pending;

  factory OwnedCircle.fromJson(Map<String, dynamic> json) => OwnedCircle(
        id: json['circle_id'] as String,
        name: json['name'] as String,
        hasActiveSession: json['has_active_session'] as bool,
        transfer: json['transfer'] == null
            ? null
            : OwnershipTransfer.fromJson(
                json['transfer'] as Map<String, dynamic>),
      );
}

/// What stands between the person and closing their account.
class AccountClosureStatus {
  const AccountClosureStatus({
    required this.isAvailable,
    required this.isInLiveSession,
    required this.askKeepName,
    this.ownedCircles = const [],
  });

  final bool isAvailable;
  final bool isInLiveSession;
  final bool askKeepName;
  final List<OwnedCircle> ownedCircles;

  factory AccountClosureStatus.fromJson(Map<String, dynamic> json) =>
      AccountClosureStatus(
        isAvailable: json['available'] as bool,
        isInLiveSession: json['in_live_session'] as bool,
        askKeepName: json['ask_keep_name'] as bool,
        ownedCircles: (json['owned_circles'] as List<dynamic>)
            .cast<Map<String, dynamic>>()
            .map(OwnedCircle.fromJson)
            .toList(growable: false),
      );
}

class ProfileApiClient {
  ProfileApiClient(this._dio);

  final Dio _dio;

  Future<ProfileUser> getMe({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/auth/me',
      options: Options(
        headers: {
          ..._bearerHeader(firebaseIdToken),
          'X-Halaqaty-Session-ID': sessionId,
        },
      ),
    );
    return ProfileUser.fromJson(response.data as Map<String, dynamic>);
  }

  Future<ProfileUser> updateMe({
    required String firebaseIdToken,
    required String sessionId,
    required UpdateProfileRequest request,
  }) async {
    final response = await _dio.put<Map<String, dynamic>>(
      '/auth/me',
      data: request.toJson(),
      options: Options(
        headers: {
          ..._bearerHeader(firebaseIdToken),
          'X-Halaqaty-Session-ID': sessionId,
        },
      ),
    );
    return ProfileUser.fromJson(response.data as Map<String, dynamic>);
  }

  /// Closes the account and returns the erasure date, which is null after a
  /// deactivation.
  Future<DateTime?> closeAccount(
    AccountClosureKind kind, {
    required String firebaseIdToken,
    required String sessionId,
    required List<String> archiveCircleIds,
    bool? keepName,
  }) async {
    final isDeletion = kind == AccountClosureKind.deletion;
    final response = await _dio.request<Map<String, dynamic>>(
      isDeletion ? '/auth/me' : '/auth/me/deactivation',
      data: {
        'confirm': true,
        'archive_circle_ids': archiveCircleIds,
        if (isDeletion && keepName != null) 'keep_name': keepName,
      },
      options: Options(method: isDeletion ? 'DELETE' : 'POST', headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
    return isDeletion
        ? DateTime.parse(response.data!['erase_after'] as String)
        : null;
  }

  Future<AccountClosureStatus> closureStatus({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/auth/me/closure',
      options: Options(headers: {
        ..._bearerHeader(firebaseIdToken),
        'X-Halaqaty-Session-ID': sessionId,
      }),
    );
    return AccountClosureStatus.fromJson(response.data!);
  }

  Map<String, String> _bearerHeader(String token) =>
      {'Authorization': 'Bearer $token'};
}

final profileApiClientProvider = Provider<ProfileApiClient>((ref) {
  return ProfileApiClient(ref.watch(dioProvider));
});
