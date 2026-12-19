import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';

void main() {
  test('asking again while a page is loading sends one request', () async {
    final requestedCursors = <String?>[];
    final answer = Completer<ProgressPage<String>>();
    final controller = ProgressLoadController<String>((cursor) {
      requestedCursors.add(cursor);
      return answer.future;
    });
    addTearDown(controller.dispose);

    unawaited(controller.load());
    answer.complete((content: 'first', nextCursor: null));
    await pumpEventQueue();

    expect(requestedCursors, [null]);
    expect(controller.state.pages, ['first']);
  });
}
