import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

import '../../helpers/halaqaty_test_app.dart';
import '../../helpers/small_phone.dart';

/// The room header on the smallest phone with text at 200% (found on an
/// Android 9 phone at 320 dp): the session's name is read whole, and Leave
/// and the live count stay on screen.
void main() {
  for (final (direction, title, leave) in [
    (TextDirection.rtl, SessionUiLabels.title, 'مغادرة'),
    (TextDirection.ltr, 'Live session', 'Leave'),
  ]) {
    for (final locked in [false, true]) {
      testWidgets(
          'the whole title is readable at 200% '
          '(${direction.name}, locked: $locked)', (tester) async {
        await useSmallPhone(tester);
        tester.view.padding = const FakeViewPadding(top: 24);
        addTearDown(tester.view.resetPadding);
        await tester.pumpWidget(HalaqatyTestApp(
          brightness: Brightness.light,
          builder: largeText(direction),
          home: Scaffold(
            appBar: RoomHeader(
              circleName: null,
              state: SessionRoomState(
                  status: SessionRoomStatus.connected, isLocked: locked),
              onLeave: () {},
            ),
            body: const SizedBox.expand(key: Key('body')),
          ),
        ));
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        final paragraph =
            tester.renderObject<RenderParagraph>(find.text(title));
        expect(paragraph.didExceedMaxLines, isFalse,
            reason: 'the title is cut short');
        final header =
            tester.getRect(find.byKey(const Key('sessionRoomHeader')));
        for (final shown in [
          find.text(title),
          find.byKey(const Key('sessionRoomHeaderStatus')),
          find.text(leave),
        ]) {
          final rect = tester.getRect(shown);
          expect(header.top <= rect.top && rect.bottom <= header.bottom, isTrue,
              reason: '$shown is clipped by the header');
        }
        expect(find.byKey(const Key('sessionRoomLeave')).hitTestable(),
            findsOneWidget);
        expect(tester.getRect(find.text(title)).top, greaterThanOrEqualTo(24),
            reason: 'the title sits under the status bar');
        expect(
            tester.getTopLeft(find.byKey(const Key('body'))).dy, header.bottom,
            reason: 'the body starts where the header ends');
      });
    }
  }
}
