import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/recitation_range_fields.dart';

import '../../helpers/small_phone.dart';
import '../../helpers/floating_menu.dart';
import 'progress_test_app.dart';

final _card = find.byKey(const Key('nextAssignmentCard'));
final _editor = find.byKey(const Key('nextAssignmentEditor'));
final _save = find.byKey(const Key('assignmentSave'));

Json _mine(String circleId, String name, List<Json> parts) =>
    {'circle_id': circleId, 'circle_name': name, 'parts': parts};

final _mulk = partJson('new_memorization', rangeJson(67, 1, 15));
final _nuh = partJson('revision', rangeJson(71, 1, 28));

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Finder _action(String name, String part) => find.byKey(Key('$name-$part'));

/// Opens Ahmad's page as staff of his circle.
Future<void> _openStudent(
  WidgetTester tester,
  FakeProgressServer server, {
  bool rtl = true,
  double textScale = 1,
  Size size = const Size(390, 844),
}) async {
  await pumpProgress(tester, server,
      location: '/circle', rtl: rtl, textScale: textScale, size: size);
  await _tap(tester, visibleText('أحمد محمد'));
}

List<Object?> _sent(FakeProgressServer server) => [
      for (final request
          in server.requestsTo('/circles/fajr/assignments/ahmad'))
        request.data,
    ];

void main() {
  group('student', () {
    testWidgets('sees each circle, or only the chosen one', (tester) async {
      final server = FakeProgressServer()
        ..myAssignments = [
          _mine('rahma', 'حلقة الرحمة', [_nuh]),
          _mine('fajr', 'حلقة الفجر', [
            _mulk,
            partJson('old_revision', rangeJson(78, 30, 20, toSurah: 79)),
          ]),
        ];
      await pumpProgress(tester, server);

      Finder inCard(String text) =>
          find.descendant(of: _card, matching: visibleText(text));
      expect(inCard('حفظ جديد'), findsOneWidget);
      expect(inCard('الملك 1–15'), findsOneWidget);
      expect(inCard('مراجعة قريبة'), findsOneWidget);
      expect(inCard('النبأ 30 – النازعات 20'), findsOneWidget);
      expect(inCard('لم يُحدد'), findsNothing);

      await _tap(tester, find.byKey(const Key('progressCircleFilter')));
      await _tap(tester, visibleText('حلقة الفجر').last);
      expect(inCard('حلقة الفجر'), findsOneWidget);
      expect(inCard('حلقة الرحمة'), findsNothing);
      expect(inCard('مراجعة قريبة'), findsNothing);
    });

    testWidgets('sees the part as it was set, not what is left',
        (tester) async {
      final server = FakeProgressServer()
        ..myAssignments = [
          _mine('fajr', 'حلقة الفجر', [
            partJson('new_memorization', rangeJson(67, 1, 15),
                rest: rangeJson(67, 11, 15)),
          ]),
        ];
      await pumpProgress(tester, server, rtl: false);
      expect(find.text('Your next assignment'), findsOneWidget);
      expect(visibleText('Al-Mulk 1–15'), findsOneWidget);
      expect(visibleText('11–15'), findsNothing);
    });

    testWidgets('sees nothing when nothing is open', (tester) async {
      await pumpProgress(tester, FakeProgressServer());
      expect(_card, findsNothing);
      expect(find.text('واجبك القادم'), findsNothing);
    });

    testWidgets('can retry a failed load', (tester) async {
      var isFailing = true;
      final server = FakeProgressServer()
        ..myAssignments = [
          _mine('fajr', 'حلقة الفجر', [_mulk])
        ]
        ..onRequest = (request) =>
            isFailing && request.path == '/students/me/assignments'
                ? 500
                : null;
      await pumpProgress(tester, server);
      expect(find.text('تعذر تحميل واجبك القادم.'), findsOneWidget);

      isFailing = false;
      await _tap(tester, find.byKey(const Key('progressRefresh')));
      expect(visibleText('الملك 1–15'), findsOneWidget);
      expect(find.text('تعذر تحميل واجبك القادم.'), findsNothing);
    });
  });

  group('staff', () {
    testWidgets('set, change and clear parts in one save', (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [_mulk, _nuh]
        };
      await _openStudent(tester, server);
      expect(visibleText('يبدأ من الجلسة القادمة'), findsOneWidget);
      expect(find.text('لم يُحدد'), findsOneWidget);
      expect(tester.widget<FilledButton>(_save).enabled, isFalse);

      await _tap(tester, _action('assignmentOpen', 'farRevision'));
      expect(find.byType(RecitationRangeFields), findsOneWidget);
      expect(tester.widget<FilledButton>(_save).enabled, isFalse);
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      expect(find.byType(RecitationRangeFields), findsNothing);
      await _tap(tester, _action('assignmentClear', 'nearRevision'));
      expect(_sent(server), isEmpty);

      await _tap(tester, _save);
      expect(_sent(server), [
        {'old_revision': rangeJson(1, 1, 7), 'revision': null},
      ]);
      expect(find.text('حُفظ الواجب'), findsOneWidget);
      expect(visibleText('الفاتحة 1–7'), findsOneWidget);
      expect(visibleText('الملك 1–15'), findsOneWidget);
      expect(visibleText('نوح 1–28'), findsNothing);
    });

    testWidgets('choosing the same range again sends it', (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [_mulk]
        };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(tester, _save);
      expect(_sent(server), [
        {'new_memorization': rangeJson(67, 1, 15)},
      ]);
    });

    testWidgets('opening and closing a part changes nothing', (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [_mulk]
        };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      await _tap(tester, find.text('إغلاق'));
      expect(find.byType(RecitationRangeFields), findsNothing);
      expect(tester.widget<FilledButton>(_save).enabled, isFalse);
    });

    testWidgets('the rest waits on its row until it is accepted',
        (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [
            partJson('new_memorization', rangeJson(67, 1, 15),
                rest: rangeJson(67, 11, 15)),
            _nuh,
          ]
        };
      await _openStudent(tester, server);
      final rest = find.byKey(const Key('assignmentRest-newMemorization'));
      expect(visibleText('الملك 1–15'), findsOneWidget);
      expect(visibleText('اقتراح: الباقي الملك 11–15'), findsOneWidget);

      await _tap(tester, _action('assignmentClear', 'nearRevision'));
      await _tap(tester, _save);
      expect(
          _sent(server),
          [
            {'revision': null}
          ],
          reason: 'saving another part leaves the suggestion alone');

      await _tap(tester, rest);
      expect(rest, findsNothing);
      expect(find.text('الباقي'), findsOneWidget);
      expect(visibleText('الملك 11–15'), findsOneWidget);
      await _tap(tester, _save);
      expect(_sent(server).last, {'new_memorization': rangeJson(67, 11, 15)});
    });

    testWidgets('a range being chosen is never dropped without notice',
        (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [
            partJson('new_memorization', rangeJson(67, 1, 15),
                rest: rangeJson(67, 11, 15)),
            partJson('revision', rangeJson(71, 1, 28),
                rest: rangeJson(71, 20, 28)),
          ]
        };
      await _openStudent(tester, server, rtl: false);
      bool isEnabled(Finder button) =>
          tester.widget<ButtonStyleButton>(button).enabled;
      final near = _action('assignmentOpen', 'nearRevision');
      final far = _action('assignmentOpen', 'farRevision');
      final ownRest = find.byKey(const Key('assignmentRest-newMemorization'));
      final otherRest = find.byKey(const Key('assignmentRest-nearRevision'));
      final note = find.text(
          'Use the open range or close it before you change another part or save.');
      expect(note, findsNothing);

      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      expect([near, far, ownRest, _save].map(isEnabled), everyElement(isFalse));
      expect(note, findsOneWidget);
      for (final label in ['Change Near revision', 'Choose Far revision']) {
        expect(
            tester.getSemantics(find.bySemanticsLabel(label)),
            isSemantics(
                isButton: true, hasEnabledState: true, isEnabled: false),
            reason: label);
      }

      await _tap(tester, otherRest);
      expect(find.byType(RecitationRangeFields), findsOneWidget,
          reason: 'accepting the rest of another part keeps the open range');
      expect(isEnabled(_save), isFalse);

      expect(find.bySemanticsLabel('Close New memorization'), findsOneWidget);
      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      expect([near, far, ownRest, _save].map(isEnabled), everyElement(isTrue));
      expect(note, findsNothing);
      await _tap(tester, _save);
      expect(_sent(server), [
        {'revision': rangeJson(71, 20, 28)},
      ]);
    });

    testWidgets('a failed save keeps the choices', (tester) async {
      var isOffline = true;
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [_mulk]
        };
      server.onRequest = (request) {
        if (isOffline && request.method == 'PATCH') throw Exception('offline');
        return null;
      };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentClear', 'newMemorization'));
      await _tap(tester, _save);
      expect(visibleText('لم يتأكد حفظ الواجب'), findsOneWidget);
      expect(find.text('حُفظ الواجب'), findsNothing);
      expect(visibleText('الملك 1–15'), findsNothing);

      isOffline = false;
      await _tap(tester, _save);
      expect(find.text('حُفظ الواجب'), findsOneWidget);
      expect(visibleText('لم يتأكد حفظ الواجب'), findsNothing);
    });

    testWidgets('a refused save hides a student who has left', (tester) async {
      final server = FakeProgressServer()
        ..assignments = {
          'ahmad': [_mulk]
        };
      server.onRequest = (request) {
        if (request.method != 'PATCH') return null;
        server.assignments = {};
        return 403;
      };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentClear', 'newMemorization'));
      await _tap(tester, _save);
      expect(_editor, findsNothing);
      expect(find.byKey(const Key('progressTab-map')), findsOneWidget,
          reason: 'the rest of the page stays');
    });

    testWidgets('can retry a failed load', (tester) async {
      var isFailing = true;
      final server = FakeProgressServer()
        ..onRequest = (request) =>
            isFailing && request.path == '/circles/fajr/assignments'
                ? 500
                : null;
      await _openStudent(tester, server);
      expect(find.text('تعذر تحميل واجب المرة القادمة.'), findsOneWidget);
      expect(_editor, findsNothing);
      isFailing = false;
      await _tap(tester, find.byKey(const Key('progressRefresh')));
      expect(_editor, findsOneWidget);
    });

    testWidgets('former staff neither see nor ask for it', (tester) async {
      final server = FakeProgressServer()..accessUntil = '2026-12-01T15:00:00Z';
      await _openStudent(tester, server);
      expect(_editor, findsNothing);
      expect(server.requestsTo('/circles/fajr/assignments'), isEmpty);
    });

    testWidgets('see nothing for a person who is not a current student',
        (tester) async {
      await _openStudent(tester, FakeProgressServer()..assignments = {});
      expect(_editor, findsNothing);
      expect(find.byKey(const Key('progressRefresh')), findsNothing);
    });
  });

  group('the picker of a part opens', () {
    /// Recited on 17 December, and nothing open.
    FakeProgressServer recited(List<Json> recitations) => FakeProgressServer()
      ..sessions = [sessionJson('s1', recitations: recitations)];

    Future<void> use(WidgetTester tester) async {
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(tester, _save);
    }

    testWidgets('where the student stopped, separately for each part',
        (tester) async {
      final server = recited([
        recitationJson('new', type: 'new_memorization', to: 10),
        recitationJson('near', surah: 1, to: 25, toSurah: 2),
      ]);
      await _openStudent(tester, server);
      expect(visibleText('الملك 11–30'), findsNothing,
          reason: 'nothing is set before the teacher asks');

      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      expect(visibleText('النطاق: الملك 11–30'), findsOneWidget);
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(tester, _action('assignmentOpen', 'nearRevision'));
      expect(visibleText('النطاق: البقرة 26–43'), findsOneWidget,
          reason: "a Rub' leads to the next one");
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(tester, _action('assignmentOpen', 'farRevision'));
      expect(visibleText('النطاق: الفاتحة 1–7'), findsOneWidget,
          reason: 'no far revision is known');
      await use(tester);
      expect(_sent(server), [
        {
          'new_memorization': rangeJson(67, 11, 30),
          'revision': rangeJson(2, 26, 43),
          'old_revision': rangeJson(1, 1, 7),
        },
      ]);
    });

    testWidgets('and looking at it changes nothing', (tester) async {
      final server = recited([recitationJson('near', to: 10)]);
      await _openStudent(tester, server, rtl: false);
      await _tap(tester, _action('assignmentOpen', 'nearRevision'));
      expect(visibleText('Range: Al-Mulk 11–30'), findsOneWidget);
      await _tap(tester, find.text('Close'));
      expect(tester.widget<FilledButton>(_save).enabled, isFalse);
      expect(_sent(server), isEmpty);
    });

    testWidgets('at an open assignment, and at its rest when there is one',
        (tester) async {
      final server = recited([
        recitationJson('new', type: 'new_memorization', surah: 78, to: 5),
        recitationJson('near', surah: 78, to: 5),
      ])
        ..assignments = {
          'ahmad': [
            _mulk,
            partJson('revision', rangeJson(71, 1, 28),
                rest: rangeJson(71, 20, 28)),
          ]
        };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      expect(visibleText('النطاق: الملك 1–15'), findsOneWidget);
      await _tap(tester, find.text('إغلاق'));
      await _tap(tester, _action('assignmentOpen', 'nearRevision'));
      expect(visibleText('النطاق: نوح 20–28'), findsOneWidget);
    });

    testWidgets('after the last recitation once the assignment is cleared',
        (tester) async {
      final server =
          recited([recitationJson('new', type: 'new_memorization', to: 10)])
            ..assignments = {
              'ahmad': [partJson('new_memorization', rangeJson(71, 1, 28))]
            };
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentClear', 'newMemorization'));
      await _tap(tester, _action('assignmentOpen', 'newMemorization'));
      expect(visibleText('النطاق: الملك 11–30'), findsOneWidget);
    });

    testWidgets('at the start when the sessions did not load', (tester) async {
      final server = recited([recitationJson('near', to: 10)])
        ..onRequest =
            (request) => request.path.endsWith('/ahmad/sessions') ? 500 : null;
      await _openStudent(tester, server);
      await _tap(tester, _action('assignmentOpen', 'nearRevision'));
      expect(visibleText('النطاق: الفاتحة 1–7'), findsOneWidget);
    });

    testWidgets('and follows a late answer only until it is touched',
        (tester) async {
      for (final isTouched in [false, true]) {
        final divisions = Completer<Object>();
        final server =
            recited([recitationJson('near', surah: 2, from: 26, to: 43)])
              ..onRequest = (request) =>
                  request.path == '/quran/divisions' ? divisions.future : null;
        await _openStudent(tester, server);
        await _tap(tester, _action('assignmentOpen', 'nearRevision'));
        expect(visibleText('النطاق: البقرة 44–286'), findsOneWidget);
        if (isTouched) await chooseInMenu(tester, 'إلى آية', '50');

        divisions.complete(quranDivisionsJson());
        await tester.pumpAndSettle();
        final shown = isTouched ? 50 : 59;
        expect(visibleText('النطاق: البقرة 44–$shown'), findsOneWidget);
        await use(tester);
        expect(_sent(server), [
          {'revision': rangeJson(2, 44, shown)},
        ]);
      }
    });
  });

  for (final rtl in [true, false]) {
    testWidgets('fits 320dp at 200% text, rtl: $rtl', (tester) async {
      await useSmallPhone(tester);
      final long = partJson(
          'new_memorization', rangeJson(77, 1, 30, toSurah: 83),
          rest: rangeJson(78, 11, 30, toSurah: 83));
      final server = FakeProgressServer()
        ..myAssignments = [
          _mine('fajr', 'حلقة الفجر لتحفيظ القرآن الكريم للكبار', [long, _nuh])
        ]
        ..assignments = {
          'ahmad': [long, _nuh]
        };
      await pumpProgress(tester, server,
          rtl: rtl, textScale: 2, size: smallPhone);
      expect(_card, findsOneWidget);

      await _openStudent(tester, server,
          rtl: rtl, textScale: 2, size: smallPhone);
      await _tap(tester, _action('assignmentOpen', 'farRevision'));
      await _tap(tester, find.byKey(const Key('assignmentUseRange')));
      await _tap(
          tester, find.byKey(const Key('assignmentRest-newMemorization')));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      await _tap(tester, _save);
      expect(
          find.text(rtl ? 'حُفظ الواجب' : 'Assignment saved'), findsOneWidget);
    });
  }

  testWidgets('the buttons of each part name it for screen readers',
      (tester) async {
    final server = FakeProgressServer()
      ..assignments = {
        'ahmad': [_mulk]
      };
    await _openStudent(tester, server, rtl: false);
    expect(find.bySemanticsLabel('Change New memorization'), findsOneWidget);
    expect(find.bySemanticsLabel('Clear New memorization'), findsOneWidget);
    expect(find.bySemanticsLabel('Choose Far revision'), findsOneWidget);
  });
}
