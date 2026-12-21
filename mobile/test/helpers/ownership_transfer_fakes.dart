import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/notifications/domain/notification_models.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_destination.dart';
import 'package:halaqaty_mobile/features/profile/data/profile_api_client.dart';

import 'account_closure_fakes.dart';

const ownerId = 'owner-1';

OwnershipTransfer ownershipTransfer({
  String id = 'transfer-1',
  String circleId = 'circle-1',
  String circleName = 'Al-Noor',
  OwnershipTransferState state = OwnershipTransferState.pending,
}) =>
    OwnershipTransfer(
      id: id,
      circleId: circleId,
      circleName: circleName,
      fromUserId: ownerId,
      fromDisplayName: 'Ahmed Ali',
      toUserId: 'sara',
      toDisplayName: 'Sara',
      state: state,
      expiresAt: DateTime(2026, 12, 28, 12),
    );

/// Opens a transfer notice while the screen of [context] is open, as a tapped
/// push does.
void openTransferNotice(BuildContext context, String type) =>
    openNotificationDestination(
      GoRouter.of(context),
      NotificationItem(
        id: 'notice-1',
        type: type,
        title: '',
        body: '',
        source: const NotificationSourceRef(
            type: 'ownership_transfer', id: 'transfer-1'),
        createdAt: DateTime(2026),
        isRead: false,
      ),
      isInLiveRoom: false,
      invalidate: ProviderScope.containerOf(context, listen: false).invalidate,
    );

OwnedCircle ownedCircle({
  String id = 'circle-1',
  String name = 'Al-Noor',
  bool hasActiveSession = false,
  OwnershipTransfer? transfer,
}) =>
    OwnedCircle(
      id: id,
      name: name,
      hasActiveSession: hasActiveSession,
      transfer: transfer,
    );

AccountClosureStatus ownerStatus(List<OwnedCircle> circles,
        {bool askKeepName = false}) =>
    AccountClosureStatus(
      isAvailable: true,
      isInLiveSession: false,
      askKeepName: askKeepName,
      ownedCircles: circles,
    );

CircleMember circleMember(String id, String name, CircleRole role) =>
    CircleMember(
        userId: id, displayName: name, role: role, joinedAt: DateTime(2026));

/// Ownership requests as the server keeps them. With [closure], a sent or
/// cancelled request also changes the closure status.
class FakeTransferApi extends CircleApiClient {
  FakeTransferApi({this.closure}) : super(Dio());

  final FakeClosureApi? closure;

  List<CircleMember> members = [
    circleMember(ownerId, 'Ahmed Ali', CircleRole.teacher),
    circleMember('omar', 'Omar', CircleRole.teacher),
    circleMember('sara', 'Sara', CircleRole.supervisor),
    circleMember('maryam', 'Maryam', CircleRole.student),
  ];
  Object? membersError;
  List<OwnershipTransfer> received = [];
  Object? receivedError;

  /// Errors for the next writes, or null to succeed.
  final answers = <Object?>[];

  /// Every write, such as `send circle-1 sara`.
  final writes = <String>[];
  Completer<void>? hold;

  Future<void> _write(String write) async {
    writes.add(write);
    await hold?.future;
    final answer = answers.isEmpty ? null : answers.removeAt(0);
    if (answer != null) throw answer;
  }

  void _setTransfer(String circleId, OwnershipTransfer? transfer) {
    final closure = this.closure;
    if (closure == null) return;
    closure.status = ownerStatus([
      for (final circle in closure.status.ownedCircles)
        circle.id == circleId
            ? ownedCircle(id: circle.id, name: circle.name, transfer: transfer)
            : circle,
    ]);
  }

  @override
  Future<OwnershipTransfer> createOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
    required String recipientUserId,
  }) async {
    await _write('send $circleId $recipientUserId');
    final transfer = ownershipTransfer(circleId: circleId);
    _setTransfer(circleId, transfer);
    return transfer;
  }

  @override
  Future<void> cancelOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    await _write('cancel $circleId');
    _setTransfer(circleId, null);
  }

  @override
  Future<List<OwnershipTransfer>> listMyOwnershipTransfers({
    required String firebaseIdToken,
    required String sessionId,
  }) async {
    if (receivedError case final error?) throw error;
    return received;
  }

  @override
  Future<void> answerOwnershipTransfer({
    required String firebaseIdToken,
    required String sessionId,
    required String transferId,
    required bool accepts,
  }) async {
    await _write('${accepts ? 'accept' : 'refuse'} $transferId');
    received = [
      for (final transfer in received)
        if (transfer.id != transferId) transfer,
    ];
  }

  @override
  Future<List<CircleMember>> listCircleMembers({
    required String firebaseIdToken,
    required String sessionId,
    required String circleId,
  }) async {
    if (membersError case final error?) throw error;
    return members;
  }

  @override
  Future<List<CircleInvitation>> listMyCircleInvitations({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      const [];

  @override
  Future<List<CircleSummary>> listCircles({
    required String firebaseIdToken,
    required String sessionId,
  }) async =>
      const [];
}
