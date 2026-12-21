import 'dart:io';

import 'package:integration_test/integration_test_driver_extended.dart';

Future<void> main() async {
  await integrationDriver(
    onScreenshot: (String name, List<int> bytes,
        [Map<String, Object?>? args]) async {
      final fileName = switch (name) {
        'f001_account_closure_entry_rtl' => 'account-closure-entry-rtl.png',
        'f001_account_closure_choice_rtl' => 'account-closure-choice-rtl.png',
        'f001_account_closure_delete_rtl' => 'account-closure-delete-rtl.png',
        'f001_account_closure_question_rtl' =>
          'account-closure-question-rtl.png',
        'f001_settle_circles_rtl' => 'settle-circles-rtl.png',
        'f001_ownership_inbox_rtl' => 'ownership-inbox-rtl.png',
        'f001_ownership_request_rtl' => 'ownership-request-rtl.png',
        'f001_account_return_rtl' => 'account-return-rtl.png',
        _ => null,
      };
      if (fileName == null) return true;
      final file = await File(
        '../specs/001-auth-roles-profile/evidence/screenshots/$fileName',
      ).create(recursive: true);
      await file.writeAsBytes(bytes);
      return true;
    },
  );
}
