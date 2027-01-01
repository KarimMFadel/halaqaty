import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';

const RecitationRange _mulk =
    (surahId: 67, fromAyah: 1, toSurahId: 67, toAyah: 15);
const RecitationRange _nuh =
    (surahId: 71, fromAyah: 1, toSurahId: 71, toAyah: 28);

void main() {
  late List<Map<AssignmentPart, RecitationRange?>> sent;
  late Future<void> Function() answer;
  late NextAssignmentController controller;

  setUp(() {
    sent = [];
    answer = () async {};
    controller = NextAssignmentController(send: (changes) {
      sent.add(changes);
      return answer();
    });
    addTearDown(controller.dispose);
  });

  test('a second save sends only its own parts', () async {
    controller.set(AssignmentPart.newMemorization, _mulk);
    await controller.save();
    expect(controller.state.isSaved, isTrue);

    controller.clear(AssignmentPart.nearRevision, isStored: true);
    expect(controller.state.isSaved, isFalse);
    await controller.save();

    expect(sent, [
      {AssignmentPart.newMemorization: _mulk},
      {AssignmentPart.nearRevision: null},
    ]);
  });

  test('the same range chosen again is sent, an opened part is not', () async {
    controller.toggle(AssignmentPart.nearRevision);
    controller.toggle(AssignmentPart.nearRevision);
    await controller.save();
    expect(sent, isEmpty);

    controller.toggle(AssignmentPart.newMemorization);
    controller.set(AssignmentPart.newMemorization, _mulk);
    await controller.save();
    expect(sent, [
      {AssignmentPart.newMemorization: _mulk},
    ]);
  });

  test('saving waits until the opened range is confirmed or closed', () async {
    controller.set(AssignmentPart.newMemorization, _mulk);
    controller.toggle(AssignmentPart.nearRevision);
    controller.chooseRange(_nuh);
    await controller.save();
    expect(sent, isEmpty);

    controller.set(AssignmentPart.nearRevision, _nuh);
    await controller.save();
    expect(sent.single, {
      AssignmentPart.newMemorization: _mulk,
      AssignmentPart.nearRevision: _nuh,
    });
  });

  test('another part cannot open over a range that is being chosen', () {
    controller.toggle(AssignmentPart.newMemorization);
    controller.chooseRange(_mulk);
    controller.toggle(AssignmentPart.nearRevision);
    expect(controller.state.opened, AssignmentPart.newMemorization);
    expect(controller.state.openedRange, _mulk);

    controller.toggle(AssignmentPart.newMemorization);
    controller.toggle(AssignmentPart.nearRevision);
    expect(controller.state.opened, AssignmentPart.nearRevision);
    expect(controller.state.openedRange, isNull);
  });

  test('clearing a part that was never stored sends nothing', () async {
    controller.set(AssignmentPart.farRevision, _nuh);
    controller.clear(AssignmentPart.farRevision, isStored: false);
    await controller.save();
    expect(sent, isEmpty);
  });

  test('changing one part leaves another one open', () {
    controller.toggle(AssignmentPart.nearRevision);
    controller.chooseRange(_nuh);
    controller.set(AssignmentPart.newMemorization, _mulk);
    expect(controller.state.opened, AssignmentPart.nearRevision);
    expect(controller.state.openedRange, _nuh);
  });

  test('a failed save keeps the changes and can be repeated', () async {
    answer = () async => throw DioException.connectionError(
        requestOptions: RequestOptions(), reason: 'offline');
    controller.set(AssignmentPart.newMemorization, _mulk);
    await controller.save();
    expect(controller.state.failure, ProgressFailure.network);
    expect(controller.state.isSaved, isFalse);

    answer = () async {};
    await controller.save();
    expect(sent, hasLength(2));
    expect(sent.last, {AssignmentPart.newMemorization: _mulk});
    expect(controller.state.failure, isNull);
  });

  test('a save in progress is not sent twice', () async {
    final pending = Completer<void>();
    answer = () => pending.future;
    controller.set(AssignmentPart.newMemorization, _mulk);
    final saving = controller.save();
    await controller.save();
    pending.complete();
    await saving;
    expect(sent, hasLength(1));
  });

  test('parts read in their fixed order, and an unknown part comes last', () {
    Map<String, dynamic> row(String part) => {
          'part': part,
          'range': _mulk.toJson(),
          'set_at': '2026-12-16T18:00:00Z',
        };
    final parts = openPartsFromJson([
      row('old_revision'),
      row('future_part'),
      {...row('new_memorization'), 'rest': _nuh.toJson()},
    ]);
    expect(parts.keys, [
      AssignmentPart.newMemorization,
      AssignmentPart.farRevision,
      AssignmentPart.unknown
    ]);
    expect(AssignmentPart.settable, isNot(contains(AssignmentPart.unknown)));
    expect(parts[AssignmentPart.newMemorization],
        (range: _mulk, rest: _nuh, setAt: DateTime.utc(2026, 12, 16, 18)));
  });

  test('a turn starts from what is left of a part set before the session', () {
    final setAt = DateTime.utc(2026, 12, 16, 18);
    final later = setAt.add(const Duration(days: 1));
    const part = AssignmentPart.nearRevision;
    final whole = {part: (range: _mulk, rest: null, setAt: setAt)};
    final partly = {part: (range: _mulk, rest: _nuh, setAt: setAt)};
    RecitationRange? due(OpenParts? parts, AssignmentPart? part,
            [DateTime? start]) =>
        dueRange(parts, part, sessionStart: start);

    expect(due(whole, part, later), _mulk);
    expect(due(partly, part, later), _nuh);
    expect(due(whole, part, setAt), isNull, reason: 'set as it started');
    expect(due(whole, part, setAt.subtract(const Duration(minutes: 1))), isNull,
        reason: 'set during the session');
    expect(due(whole, part), isNull, reason: 'the start is unknown');
    expect(due(whole, AssignmentPart.farRevision, later), isNull);
    expect(due(null, part, later), isNull);
    expect(AssignmentPart.ofRound('revision'), part);
    expect(AssignmentPart.ofRound('old_revision'), AssignmentPart.farRevision);
    expect(AssignmentPart.ofRound('test'), isNull);
    expect(due(whole, AssignmentPart.ofRound('test'), later), isNull);
  });
}
