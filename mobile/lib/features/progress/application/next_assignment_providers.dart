import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/next_assignment_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// What the signed-in student prepares, one entry per circle.
final myAssignmentsProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<List<MyAssignment>>,
    ProgressLoadState<List<MyAssignment>>>((ref) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  return ProgressLoadController((_) async =>
      (content: await request(api.myAssignments), nextCursor: null));
});

/// The open parts of each current student of a circle, for its current staff.
final circleAssignmentsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<Map<String, OpenParts>>,
    ProgressLoadState<Map<String, OpenParts>>,
    String>((ref, circleId) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  return ProgressLoadController((_) async => (
        content: await request(
            (credentials) => api.circleAssignments(credentials, circleId)),
        nextCursor: null,
      ));
});

final nextAssignmentProvider = StateNotifierProvider.autoDispose
    .family<NextAssignmentController, NextAssignmentDraft, StudentInCircle>(
        (ref, student) {
  final request = ref.watch(signedInRequestProvider);
  final api = ref.watch(progressApiClientProvider);
  final circle = circleAssignmentsProvider(student.circleId);
  return NextAssignmentController(send: (changes) async {
    try {
      final open = await request(
          (credentials) => api.updateAssignment(credentials, student, changes));
      if (!ref.exists(circle)) return;
      final students = ref.read(circle).pages.lastOrNull;
      ref
          .read(circle.notifier)
          .replace({...?students, student.studentId: open});
    } catch (error) {
      // The caller or the student may have left: ask who is listed now.
      if (progressFailureOf(error) == ProgressFailure.unavailable &&
          ref.exists(circle)) {
        unawaited(ref.read(circle.notifier).reload());
      }
      rethrow;
    }
  });
});
