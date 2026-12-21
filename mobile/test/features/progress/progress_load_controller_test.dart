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

  test('a reload replaces every page, and an older answer is dropped',
      () async {
    final answers = <Completer<ProgressPage<String>>>[];
    final controller = ProgressLoadController<String>((_) {
      answers.add(Completer());
      return answers.last.future;
    });
    addTearDown(controller.dispose);
    answers[0].complete((content: 'old first', nextCursor: 'next'));
    await pumpEventQueue();

    unawaited(controller.load());
    unawaited(controller.reload());
    answers[2].complete((content: 'new first', nextCursor: null));
    answers[1].complete((content: 'old second', nextCursor: null));
    await pumpEventQueue();

    expect(controller.state.pages, ['new first']);
  });
}
