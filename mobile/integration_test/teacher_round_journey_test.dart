import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/auth/data/auth_api_client.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/sessions/application/queue_controller.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/data/queue_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/realtime_session_client.dart';
import 'package:halaqaty_mobile/features/sessions/data/session_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/queue/queue_grading_panel.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';
import 'package:integration_test/integration_test.dart';

import '../test/helpers/fake_session_media.dart';
import '../test/helpers/floating_menu.dart';
import '../test/helpers/halaqaty_test_app.dart';
import '../test/widget/progress/progress_test_app.dart';
import 'helpers/real_live_session.dart';
import '../test/helpers/fake_room_chat.dart';

/// Runs the heart of the product against a real server. The teacher only uses
/// the screen, so the app's own controllers choose every request. On the phones
/// of 2026-12-21 this failed twice: a session with no round looked broken, and
/// the server refused to start or skip a turn.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('a teacher runs a round, and the student sees it in progress',
      (tester) async {
    final session = await RealLiveSession.create(
        'ROUND', ['STUDENT', 'SECOND_STUDENT'], Platform.environment);
    if (session == null) {
      markTestSkipped('ROUND_* accounts are missing; see the runbook.');
      return;
    }
    final realtime = WebSocketRealtimeSessionClient(session.dio);
    addTearDown(realtime.dispose);
    final queue = QueueController(
      QueueApiClient(session.dio),
      () async => session.teacher.credentials,
      realtime: realtime,
      isManager: true,
    );
    final room = SessionRoomController(
      SessionApiClient(session.dio),
      () async => session.teacher.credentials,
      FakeMicrophoneMedia(),
      realtime: realtime,
      isModerator: true,
      queue: queue,
      currentUserId: session.teacher.userId,
    );
    // Set before the session starts, so this evening's turn begins from it.
    final progress = ProgressApiClient(session.dio);
    const part = AssignmentPart.nearRevision;
    for (final student in session.students) {
      await progress.updateAssignment(
        session.teacher.credentials,
        (circleId: session.circleId, studentId: student.userId),
        {part: (surahId: 78, fromAyah: 1, toSurahId: 79, toAyah: 46)},
      );
    }
    Future<OpenPart?> assignmentOf(String? studentId) async =>
        (await progress.circleAssignments(
            session.teacher.credentials, session.circleId))[studentId]?[part];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...fakeRoomChatOverrides(servesAssignments: true),
        dioProvider.overrideWithValue(session.dio),
        authControllerProvider.overrideWith((_) => ProgressTestAuth()),
        progressCredentialsProvider
            .overrideWithValue(() async => session.teacher.credentials),
        sessionRoomControllerProvider(session.id).overrideWith((_) => room),
        queueControllerProvider(session.id).overrideWith((_) => queue),
      ],
      child: HalaqatyTestApp(
          home: SessionRoomScreen(sessionId: session.id, canStart: true)),
    ));

    Future<void> tap(Finder target) async {
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      await tester.tap(target);
      await tester.pumpAndSettle();
    }

    Finder inDialog(Finder target) =>
        find.descendant(of: find.byType(RoomDialog), matching: target);

    /// The status the screen shows for the turn being run now.
    String? statusOf(String entryId) => queue.state.queue?.entries
        .where((entry) => entry.id == entryId)
        .firstOrNull
        ?.status;

    // A session with no round is a normal, empty queue.
    await tap(find.text('Start session'));
    await _pumpUntil(tester, find.text('No round yet'));
    expect(find.text('Unable to update queue'), findsNothing);

    for (final student in session.students) {
      await session.join(student);
    }
    await tap(find.bySemanticsLabel('Prepare a round'));
    await chooseInMenu(tester, 'Surah', '78. An-Naba');
    await tap(find.byKey(const Key('rangeEndsElsewhere')));
    await chooseInOpenMenu(tester, '114. An-Nas');
    await tap(inDialog(find.text('Grading required')));
    await tap(find.bySemanticsLabel('Confirm'));
    await _pumpUntil(tester, find.text('Round 1 · Near revision'));
    expect(visibleText('An-Naba 1 – An-Nas 6'), findsOneWidget);

    // First turn: it starts from the student's assignment, not the round.
    // Recite less, grade, set the rest for next time, then correct the grade.
    final next = find.byKey(const Key('queueNextStep'));
    Finder inGrading(Finder target) =>
        find.descendant(of: find.byType(QueueGradingPanel), matching: target);
    await tap(next);
    await _pumpUntil(tester, find.text('Up now'));
    final first = queue.state.queue!.selectedEntryId!;
    final reciterId = queue.state.queue!.entries
        .firstWhere((entry) => entry.id == first)
        .studentId;
    await _pumpUntil(tester, find.byKey(const Key('queueDueAssignment')));
    expect(visibleText('An-Naba 1 – An-Naziat 46'), findsOneWidget);
    await tap(find.bySemanticsLabel('Start recitation'));
    await _pumpUntil(tester, find.text('Reciting'));
    // Grading opens in place after the recitation.
    await tap(find.text('Finish recitation'));
    await tap(inGrading(find.byKey(const Key('recitedRangeEdit'))));
    await chooseInMenu(tester, 'To Ayah', '20');
    await tap(inGrading(find.text('Good')));
    await tester.enterText(inGrading(find.byType(TextField)), 'Slow down');
    await tap(inGrading(find.text('Save grade')));
    // The rest is filled in, and one tap sets it for next time.
    const rest = (surahId: 79, fromAyah: 21, toSurahId: 79, toAyah: 46);
    await _pumpUntil(tester, visibleText('An-Naziat 21–46'));
    expect((await assignmentOf(reciterId))?.rest, rest);
    await tap(find.byKey(const Key('assignmentSave')));
    await _pumpUntil(tester, find.byTooltip('Correct grade'));
    final set = await assignmentOf(reciterId);
    expect((set?.range, set?.rest), (rest, null));
    expect(statusOf(first), 'completed');

    await tap(find.byTooltip('Correct grade'));
    await tap(inDialog(find.text('Excellent')));
    await tap(inDialog(find.text('Save')));
    await _pumpUntil(tester, find.bySemanticsLabel('Grade Excellent'));

    // Second turn: skipped before it starts, with nothing asked.
    await tap(next);
    await _pumpUntil(tester, find.text('Up now'));
    final second = queue.state.queue!.selectedEntryId!;
    expect(second, isNot(first));
    await tap(find.byKey(const Key('queueBesideStep')));
    await _pumpUntil(tester, find.text('Skipped'));
    expect(statusOf(second), 'skipped');
    expect(find.text('Unable to update queue'), findsNothing);

    // Leaving as the only teacher offers to end the session for everyone.
    await tap(find.byKey(const Key('sessionRoomLeave')));
    const end = Key('lastManagerEndForEveryone');
    await _pumpUntil(tester, find.byKey(end));
    await tap(find.byKey(end));
    await _pumpUntil(tester, find.text('Session ended'));

    // Each student's own history: the corrected grade, and nothing skipped.
    final scope =
        (studentId: null, circleId: session.circleId, allCircles: false);
    for (final student in session.students) {
      final history = await progress.sessions(student.credentials, scope,
          practicedOnly: false);
      final recitations = history.content.single.recitations;
      if (student.userId != reciterId) {
        expect(recitations, isEmpty);
        continue;
      }
      final recitation = recitations.single;
      expect(
        (
          recitation.surahId,
          recitation.fromAyah,
          recitation.toSurahNameTransliterated,
          recitation.toAyah,
          recitation.grade,
          recitation.notes,
        ),
        (78, 1, 'An-Naziat', 20, 'excellent', 'Slow down'),
      );
    }
  });
}

Future<void> _pumpUntil(WidgetTester tester, Finder target) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (target.evaluate().isEmpty && DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(target, findsWidgets);
}
