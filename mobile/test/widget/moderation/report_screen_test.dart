import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_media_access_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/voice_note_controller.dart';
import 'package:halaqaty_mobile/features/chat/data/chat_media_api.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';

import '../../helpers/fake_moderation_server.dart';
import '../../helpers/small_phone.dart';

final _path = staffReportPath('r1');
final _confirmBreach = find.byKey(const Key('reportConfirmBreach'));
final _dismiss = find.byKey(const Key('reportDismiss'));
final _confirm = find.byKey(const Key('moderationConfirm'));
final _explanation = find.byKey(const Key('breachExplanation'));
final _warn = find.byKey(const Key('breachWarn'));
final _close = find.byKey(const Key('breachClose'));
const _text = 'كلام مسيء لأحد الطلاب';

Finder _reason(String name) => find.byKey(Key('breachReason-$name'));

bool _isEnabled(WidgetTester tester, Finder button) =>
    tester.widget<ButtonStyleButton>(button).enabled;

/// Plays until it is stopped.
class _FakePlayer implements PreviewPlayer {
  Completer<void>? _playing;

  bool get isPlaying => _playing != null;

  @override
  Future<void> playUrlToCompletion(String url) =>
      (_playing = Completer<void>()).future;

  @override
  Future<void> dispose() async {
    _playing?.complete();
    _playing = null;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  Future<void> openForm(WidgetTester tester, FakeModerationServer server,
      {bool rtl = true}) async {
    await pumpModeration(tester, server, _path, rtl: rtl);
    await tapInView(tester, _confirmBreach);
  }

  Future<void> fill(WidgetTester tester, String reason) async {
    await tapInView(tester, _reason(reason));
    await tester.ensureVisible(_explanation);
    await tester.enterText(_explanation, _text);
    await tester.pumpAndSettle();
  }

  group('report', () {
    testWidgets('an unknown decision is listed, and nobody reverses it here',
        (tester) async {
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1', message: {
              ...textMessage,
              'type': 'added_later',
              'content': null,
            }, history: [
              actionJson('a1', kind: 'added_later'),
              actionJson('a2'),
            ])
          ]),
          _path);
      expect(find.byKey(const Key('action-a1'), skipOffstage: false),
          findsOneWidget);
      expect(find.byKey(const Key('reverse-a1'), skipOffstage: false),
          findsNothing);
      expect(find.byKey(const Key('reverse-a2'), skipOffstage: false),
          findsOneWidget);
      expect(
          find.text('رسالة لا تعرضها هذه النسخة. حدّث التطبيق.',
              skipOffstage: false),
          findsOneWidget);
    });

    testWidgets('shows both people, the message, and the record',
        (tester) async {
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1',
                role: 'teacher',
                note: 'تكرر هذا أمس',
                otherReports: 2,
                ownedCircles: 3,
                history: [actionJson('a1'), actionJson('a2', counts: false)])
          ]),
          _path);
      for (final text in [
        'أحمد محمد',
        'سالم حسن',
        'معلم في حلقة جمعتهما وقت البلاغ',
        'إساءة أو تحرش',
        'تكرر هذا أمس',
        'كلام مسيء',
        'بلاغات أخرى عن هذا الشخص: 2',
        'الحلقات النشطة التي يملكها: 3',
        'لم يعد محسوبًا',
      ]) {
        expect(find.text(text), findsOneWidget, reason: text);
      }
      expect(find.byKey(const Key('reverse-a1')), findsOneWidget);
      expect(find.byKey(const Key('reverse-a2')), findsNothing);
    });

    testWidgets('an erased reporter keeps the role', (tester) async {
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1',
                reporter: null, role: 'supervisor', target: 'person')
          ]),
          _path,
          rtl: false);
      expect(find.text('Deleted user'), findsOneWidget);
      expect(find.text('Supervisor in a circle they shared when it was sent'),
          findsOneWidget);
      expect(find.text('Reported message'), findsNothing);
    });

    for (final (type, label) in [
      ('voice', 'Play voice message'),
      ('file', 'Download file'),
    ]) {
      testWidgets('a $type message can be opened, and says when it cannot',
          (tester) async {
        final server = FakeModerationServer(reports: [
          reportJson('r1', message: {
            ...textMessage,
            'type': type,
            'content': null,
            'media_url': 'https://files.example/1',
          })
        ]);
        await pumpModeration(tester, server, _path, rtl: false);
        expect(find.text(label), findsOneWidget);
        // The link is read again before it is used.
        server.onCall = (_) => throw Exception('offline');
        await tapInView(tester, find.byKey(const Key('reportOpenMedia')));
        expect(
            find.text('Could not open the file. Try again.'), findsOneWidget);
      });
    }

    testWidgets('a voice message stops by its button and outside the app',
        (tester) async {
      final player = _FakePlayer();
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1', message: {
              ...textMessage,
              'type': 'voice',
              'media_url': 'https://files.example/1',
            })
          ]),
          _path,
          rtl: false,
          overrides: [
            reportMediaProvider.overrideWith((_, __) =>
                ChatMediaAccessController(
                    player: player,
                    renew: () async => ChatMediaAccess(
                        url: 'https://files.example/1',
                        expiresAt: DateTime(2027)),
                    download: (_) async => null)),
          ]);
      final button = find.byKey(const Key('reportOpenMedia'));
      await tapInView(tester, button);
      expect(find.text('Stop'), findsOneWidget);
      await tapInView(tester, button);
      expect(player.isPlaying, isFalse);
      expect(find.text('Play voice message'), findsOneWidget);

      await tapInView(tester, button);
      expect(player.isPlaying, isTrue);
      await leaveAndReturn(tester);
      expect(player.isPlaying, isFalse);
      expect(find.text('Play voice message'), findsOneWidget);
    });

    testWidgets('a picture that fails to load can be asked for again',
        (tester) async {
      // Every network picture fails in widget tests.
      final server = FakeModerationServer(reports: [
        reportJson('r1', message: {
          ...textMessage,
          'type': 'image',
          'media_url': 'https://files.example/1',
        })
      ]);
      await pumpModeration(tester, server, _path);
      expect(find.text('تعذر عرض الصورة.'), findsOneWidget);
      await tapInView(tester, find.byKey(const Key('progressRefresh')));
      expect(server.callsWith('GET'), hasLength(2));
    });

    testWidgets('a person who is not app staff sees nothing', (tester) async {
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [reportJson('r1')])
            ..onCall = (_) => (status: 403, code: 'ERR_FORBIDDEN'),
          _path);
      expect(find.text('هذا البلاغ غير متاح'), findsOneWidget);
      expect(find.text('كلام مسيء'), findsNothing);
    });
  });

  group('decision', () {
    testWidgets('dismissing asks first and records only the decision',
        (tester) async {
      final server = FakeModerationServer(reports: [reportJson('r1')]);
      await pumpModeration(tester, server, _path);
      await tapInView(tester, _dismiss);
      await tapInView(tester, find.byKey(const Key('moderationCancel')));
      expect(server.callsWith('POST'), isEmpty);

      await tapInView(tester, _dismiss);
      await tapInView(tester, _confirm);
      expect(server.callsWith('POST').single.data, {'decision': 'dismiss'});
      expect(find.text('لا مخالفة'), findsOneWidget);
      expect(_dismiss, findsNothing);
    });

    testWidgets('a lost connection on dismiss is told beside the buttons',
        (tester) async {
      final server = FakeModerationServer(reports: [
        reportJson('r1', history: [actionJson('a1')])
      ]);
      await pumpModeration(tester, server, _path);
      await tapInView(tester, _dismiss);
      server.onCall = (_) => throw Exception('offline');
      await tapInView(tester, _confirm);
      final failure = find.byKey(const Key('reportFailure'));
      expect(failure.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(failure).dy,
          lessThanOrEqualTo(tester.getTopLeft(_confirmBreach).dy));

      await tapInView(tester, _confirmBreach);
      expect(find.byKey(const Key('breachFailure')), findsNothing);
      await tapInView(tester, find.byKey(const Key('progressBack')));
      expect(failure, findsNothing);
    });

    testWidgets('a warning needs a reason and an explanation', (tester) async {
      final server = FakeModerationServer(reports: [reportJson('r1')]);
      await openForm(tester, server);
      expect(_reason('unknown'), findsNothing);
      await tapInView(tester, _reason('spam'));
      await tester.enterText(_explanation, '  قصير   ');
      await tapInView(tester, _warn);
      expect(find.byKey(const Key('breachIncomplete')), findsOneWidget);
      expect(server.callsWith('POST'), isEmpty);

      await tester.enterText(_explanation, _text);
      await tapInView(tester, find.byKey(const Key('breachRemoveMessage')));
      await tapInView(tester, _warn);
      expect(server.callsWith('POST').single.data, {
        'decision': 'warn',
        'reason': 'spam',
        'explanation': _text,
        'remove_message': true,
      });
      expect(find.byKey(const Key('reportOutcome')), findsOneWidget);
      expect(_warn, findsNothing);
    });

    testWidgets('only a kept message can be removed', (tester) async {
      await openForm(
          tester,
          FakeModerationServer(reports: [
            reportJson('r1', message: {...textMessage, 'deleted': true})
          ]));
      expect(find.byKey(const Key('breachRemoveMessage')), findsNothing);
    });

    testWidgets('closing waits for a serious reason, then names the person',
        (tester) async {
      final server =
          FakeModerationServer(reports: [reportJson('r1', ownedCircles: 2)]);
      await openForm(tester, server, rtl: false);
      await fill(tester, 'spam');
      expect(_isEnabled(tester, _close), isFalse);
      expect(find.byKey(const Key('breachCloseUnavailable')), findsOneWidget);

      await tapInView(tester, _reason('threats'));
      await tapInView(tester, find.byKey(const Key('breachRemoveMessage')));
      expect(find.byKey(const Key('breachCloseUnavailable')), findsNothing);
      await tapInView(tester, _close);
      expect(find.textContaining('أحمد محمد'), findsWidgets);
      expect(
          find.text(
              'They are signed out on every device and cannot sign in again.'),
          findsOneWidget);
      expect(find.text('The 2 active circles they own are archived.'),
          findsOneWidget);
      expect(
          find.text(
              'The reported messages in all open reports about this person are deleted for everyone, and reopening the account does not bring them back.'),
          findsOneWidget);
      expect(server.callsWith('POST'), isEmpty);

      await tapInView(tester, _confirm);
      final sent = server.callsWith('POST').single.data as Map;
      expect((sent['decision'], sent['reason']), ('close', 'threats'));
      expect(find.text('Account closed'), findsOneWidget);
    });

    testWidgets('a repeat after a warning allows closing for any reason',
        (tester) async {
      await openForm(
          tester,
          FakeModerationServer(
              reports: [reportJson('r1', canCloseForRepeat: true)]));
      expect(_isEnabled(tester, _close), isTrue);
    });

    testWidgets('a person who cannot be warned leaves only No breach',
        (tester) async {
      await pumpModeration(
          tester,
          FakeModerationServer(reports: [reportJson('r1', canWarn: false)]),
          _path);
      expect(_confirmBreach, findsNothing);
      expect(find.byKey(const Key('reportCannotWarn')), findsOneWidget);
      expect(_dismiss, findsOneWidget);
    });

    testWidgets('the message of a person who cannot be warned can be removed',
        (tester) async {
      final remove = find.byKey(const Key('reportRemoveMessage'));
      await pumpModeration(
          tester, FakeModerationServer(reports: [reportJson('r1')]), _path);
      expect(remove, findsNothing);

      final server =
          FakeModerationServer(reports: [reportJson('r1', canWarn: false)]);
      await pumpModeration(tester, server, _path);
      await tapInView(tester, remove);
      expect(find.text('ستُحذف الرسالة لدى الجميع، ولا يمكن استرجاعها.'),
          findsOneWidget);
      expect(server.callsWith('POST'), isEmpty);
      await tapInView(tester, _confirm);
      expect(server.callsWith('POST').single.data, {'decision': 'remove'});
      expect(find.text('حُذفت الرسالة'), findsOneWidget);
      expect(remove, findsNothing);
    });

    testWidgets('a decided report can still lose its message', (tester) async {
      final server = FakeModerationServer(reports: [
        reportJson('r1')
          ..['outcome'] = 'closed'
          ..['reviewed_at'] = '2026-12-25T10:00:00Z'
      ]);
      await pumpModeration(tester, server, _path);
      expect(_confirmBreach, findsNothing);
      expect(_dismiss, findsNothing);
      expect(find.byKey(const Key('reportCannotWarn')), findsNothing);
      final remove = find.byKey(const Key('reportRemoveMessage'));
      await tapInView(tester, remove);
      await tapInView(tester, _confirm);
      expect(server.callsWith('POST').single.data, {'decision': 'remove'});
      expect(remove, findsNothing);
    });

    testWidgets('a report decided by someone else is loaded again',
        (tester) async {
      final server = FakeModerationServer(reports: [reportJson('r1')]);
      await openForm(tester, server);
      await fill(tester, 'spam');
      server
        ..reports.single['outcome'] = 'dismissed'
        ..onCall = (call) => call.method == 'POST'
            ? (status: 409, code: 'ERR_REPORT_REVIEWED')
            : null;
      await tapInView(tester, _warn);
      expect(find.text('سُجّل قرار على هذا البلاغ من قبل، وهو المعروض هنا.'),
          findsOneWidget);
      expect(find.text('لا مخالفة'), findsOneWidget);
      expect(_confirmBreach, findsNothing);
    });

    for (final (status, code, text) in [
      (409, 'ERR_CLOSURE_NEEDS_WARNING', 'without a warning in force'),
      (409, 'ERR_STAFF_ACCOUNT', 'This person is app staff'),
      (409, 'ERR_ACCOUNT_CLOSED_BY_STAFF', 'already closed'),
      (422, 'ERR_VALIDATION_FAILED', 'Check the reason and the text'),
      (500, 'ERR_INTERNAL', 'Something went wrong'),
    ]) {
      testWidgets('$code is explained in words', (tester) async {
        final server = FakeModerationServer(reports: [reportJson('r1')])
          ..onCall = (call) =>
              call.method == 'POST' ? (status: status, code: code) : null;
        await openForm(tester, server, rtl: false);
        await fill(tester, 'spam');
        await tapInView(tester, _warn);
        expect(find.textContaining(text), findsOneWidget);
        expect(find.textContaining('raw server text'), findsNothing);
      });
    }

    testWidgets('a lost connection keeps the form, and it can be sent again',
        (tester) async {
      final server = FakeModerationServer(reports: [reportJson('r1')]);
      await openForm(tester, server);
      await fill(tester, 'spam');
      server.onCall = (_) => throw Exception('offline');
      await tapInView(tester, _warn);
      expect(find.byKey(const Key('breachFailure')), findsOneWidget);
      expect(find.text(_text), findsOneWidget);
      server.onCall = null;
      await tapInView(tester, _warn);
      expect(find.byKey(const Key('reportOutcome')), findsOneWidget);
    });
  });

  group('reversal', () {
    final note = find.byKey(const Key('reversalNote'));
    final reverse = find.byKey(const Key('reversalConfirm'));

    testWidgets('a closure is reversed with a note', (tester) async {
      final server = FakeModerationServer(reports: [
        reportJson('r1', outcome: 'closed', history: [
          actionJson('a1', kind: 'closure', isFromThisReport: true)
        ])
      ]);
      await pumpModeration(tester, server, _path);
      await tapInView(tester, find.byKey(const Key('reverse-a1')));
      expect(find.text('إعادة فتح الحساب؟'), findsOneWidget);
      expect(find.textContaining('فسيبقى موعد المحو كما هو'), findsOneWidget);
      expect(find.text('لا يرسل التطبيق إلى الشخص إشعارًا بإعادة الفتح.'),
          findsOneWidget);
      expect(_isEnabled(tester, reverse), isFalse);
      await tester.enterText(note, 'اعتراض صحيح');
      await tester.pump();
      await tapInView(tester, reverse);
      expect(tester.takeAnnouncements().map((said) => said.message),
          contains('أُلغي القرار'));

      final sent = server.callsWith('POST').single;
      expect(sent.path, '/staff/account-actions/a1/reversal');
      expect(sent.data, {'note': 'اعتراض صحيح'});
      expect(find.textContaining('أُلغي هذا القرار'), findsOneWidget);
      expect(find.byKey(const Key('reverse-a1')), findsNothing);
    });

    testWidgets('a refused reversal is explained on the report',
        (tester) async {
      final server = FakeModerationServer(reports: [
        reportJson('r1', history: [actionJson('a1')])
      ])
        ..onCall = (call) => call.method == 'POST'
            ? (status: 409, code: 'ERR_ACTION_NOT_REVERSIBLE')
            : null;
      await pumpModeration(tester, server, _path, rtl: false);
      await tapInView(tester, find.byKey(const Key('reverse-a1')));
      await tester.enterText(note, 'mistake');
      await tester.pump();
      await tapInView(tester, reverse);
      expect(note, findsNothing);
      expect(find.byKey(const Key('reportFailure')), findsOneWidget);
    });
  });

  for (final direction in TextDirection.values) {
    testWidgets('every step fits 320dp at 200% text (${direction.name})',
        (tester) async {
      await useSmallPhone(tester);
      final server = FakeModerationServer(reports: [
        reportJson('r1',
            name: 'عبد الرحمن بن عبد العزيز الأنصاري',
            role: 'supervisor',
            ownedCircles: 3,
            history: [actionJson('a1')])
      ]);
      await pumpModeration(tester, server, _path,
          builder: largeText(direction));
      await tapReachable(tester, find.byKey(const Key('reverse-a1')));
      await tapReachable(
          tester,
          find
              .descendant(
                  of: find.byType(AlertDialog),
                  matching: find.byType(TextButton))
              .first);
      await tapReachable(tester, _confirmBreach);
      await tapReachable(tester, _reason('childSafety'));
      await tester.enterText(_explanation, _text);
      // The field scrolls itself into view first.
      await tester.pumpAndSettle();
      await tapReachable(tester, _close);
      await tapReachable(tester, _confirm);
      expect(find.byKey(const Key('reportOutcome')), findsOneWidget);
    });
  }
}
