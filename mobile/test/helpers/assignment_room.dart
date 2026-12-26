import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

import '../widget/progress/progress_test_app.dart';
import 'fake_room_chat.dart';
import 'fake_session_media.dart';
import 'fake_session_room.dart';
import 'halaqaty_test_app.dart';

/// The live room of circle `fajr`, whose assignments come from [server].
/// `ahmad` is first in the round and `maryam` second.
class AssignmentRoom {
  AssignmentRoom({
    this.isStaff = true,
    String roundType = 'new_memorization',
    bool gradingRequired = true,

    /// The parts of [FakeProgressServer] are set on 16 December at 18:00.
    DateTime? startedAt,
    bool isStartKnown = true,
  }) : queueApi = TurnQueueApi(roundType, gradingRequired: gradingRequired) {
    final media = FakeMicrophoneMedia();
    final realtime = FakeRoomRealtime();
    queue = QueueController(
      queueApi,
      () async => (token: 'token', sessionId: 'backend-session'),
      realtime: realtime,
      isManager: isStaff,
    );
    room = fakeRoomController(
      api: FakeRoomApi()
        ..circleId = 'fajr'
        ..joinsAsModerator = isStaff
        ..actualStart =
            isStartKnown ? startedAt ?? DateTime.utc(2026, 12, 17, 17) : null,
      media: media,
      permission: FakeMicrophonePermission(),
      realtime: realtime,
      isModerator: isStaff,
      currentUserId: isStaff ? 'teacher' : 'ahmad',
      queue: queue,
    );
  }

  final bool isStaff;
  final server = FakeProgressServer();
  final TurnQueueApi queueApi;
  late final QueueController queue;
  late final SessionRoomController room;

  /// Shows the other tab given to [pump]. Both stay alive, as in the app.
  final isOtherTab = ValueNotifier(false);

  static const _assignments = '/circles/fajr/assignments';

  /// How often the circle's assignments were asked for.
  int get reads => server.requestsTo(_assignments).length;

  /// What was saved for `ahmad`.
  List<Object?> get saved =>
      [for (final r in server.requestsTo('$_assignments/ahmad')) r.data];

  Future<void> pump(
    WidgetTester tester, {
    bool rtl = true,
    Brightness brightness = Brightness.light,
    double textScale = 1,
    Size? size = const Size(390, 844),
    Widget? otherTab,
  }) async {
    if (size != null) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }
    await tester.pumpWidget(ProviderScope(
      key: UniqueKey(),
      overrides: [
        ...fakeRoomChatOverrides(servesAssignments: true),
        dioProvider.overrideWithValue(server.dio),
        authControllerProvider.overrideWith((_) => ProgressTestAuth()),
        progressCredentialsProvider.overrideWithValue(
            () async => (token: 'token', sessionId: 'backend-session')),
        sessionRoomControllerProvider(roomSessionId).overrideWith((_) => room),
      ],
      child: HalaqatyTestApp(
        brightness: brightness,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: child!),
        ),
        home: ValueListenableBuilder(
          valueListenable: isOtherTab,
          builder: (_, isOther, child) =>
              IndexedStack(index: isOther ? 1 : 0, children: [
            child!,
            if (otherTab != null) otherTab,
          ]),
          child: SessionRoomScreen(
              sessionId: roomSessionId,
              circleName: rtl ? 'حلقة الفجر' : 'Fajr circle'),
        ),
      ),
    ));
    await room.join(roomSessionId);
    await tester.pumpAndSettle();
  }

  /// Another phone, or the server, changed the round.
  Future<void> changeTurn(WidgetTester tester) async {
    await queue.connect(roomSessionId, listenRealtime: false);
    await tester.pumpAndSettle();
  }
}

/// A round that moves as the server's does.
class TurnQueueApi extends QueueApiClient {
  TurnQueueApi(this.roundType, {required this.gradingRequired}) : super(Dio());

  String roundType;
  bool gradingRequired;
  int roundNumber = 1;
  final statuses = {'ahmad': 'reciting', 'maryam': 'waiting'};
  final names = {'ahmad': 'يوسف أحمد', 'maryam': 'مريم علي'};
  String? selected = 'ahmad';
  final completions =
      <({String entryId, String? grade, RecitationRange? recited})>[];

  /// Runs when a turn is completed, before the answer.
  void Function()? onCompleted;

  /// Refuses to complete a turn while set.
  Object? completeFailure;

  /// Starts the next round, with nobody chosen.
  void nextRound() {
    roundNumber++;
    selected = null;
    statuses.updateAll((_, __) => 'waiting');
  }

  QueueState get _state => QueueState.fromJson({
        'session_id': roomSessionId,
        'round_id': 'round-$roundNumber',
        'round_number': roundNumber,
        'round_type': roundType,
        'lifecycle': 'active',
        'surah_id': 67,
        'from_ayah': 1,
        'to_ayah': 30,
        'grading_required': gradingRequired,
        'selected_entry_id': selected,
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
          for (final (index, MapEntry(key: id, value: status))
              in statuses.entries.indexed)
            {
              'id': id,
              'student_id': id,
              'student_name': names[id],
              'position': index + 1,
              'status': status,
              'version': 1,
            },
        ],
      });

  @override
  Future<QueueState> getQueue({
    required String token,
    required String sessionId,
    required String liveSessionId,
  }) async =>
      _state;

  @override
  Future<QueueState> advance({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required int expectedVersion,
    String? idempotencyKey,
  }) async {
    selected = statuses.keys.firstWhere((id) => statuses[id] == 'waiting');
    return _state;
  }

  @override
  Future<QueueState> updateEntryStatus({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required String status,
    required int expectedEntryVersion,
    String? idempotencyKey,
  }) async {
    statuses[entryId] = status;
    if (status != 'reciting') selected = null;
    return _state;
  }

  @override
  Future<QueueState> completeEntry({
    required String token,
    required String sessionId,
    required String liveSessionId,
    required String entryId,
    required int expectedEntryVersion,
    String? grade,
    String? notes,
    RecitationRange? recitedRange,
    String? idempotencyKey,
  }) async {
    if (completeFailure case final error?) throw error;
    completions.add((entryId: entryId, grade: grade, recited: recitedRange));
    statuses[entryId] = 'completed';
    selected = null;
    onCompleted?.call();
    return _state;
  }
}
