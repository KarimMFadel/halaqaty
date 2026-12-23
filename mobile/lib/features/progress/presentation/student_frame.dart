import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The student whose progress circle staff have open.
class StaffStudent {
  const StaffStudent({
    required this.id,
    required this.name,
    required this.circleId,
    required this.circleName,
    this.accessUntil,
  });

  final String id;
  final String name;
  final String circleId;
  final String circleName;

  /// When former staff lost access, as the circle's list said, or null for
  /// current staff. Screens show [watchAccessUntil].
  final DateTime? accessUntil;

  StudentInCircle get key => (circleId: circleId, studentId: id);

  /// The cutoff in this circle's map, which is newer than [accessUntil] once
  /// loaded.
  DateTime? watchAccessUntil(WidgetRef ref) {
    final map = ref.watch(
        quranMapProvider((studentId: id, circleId: circleId, allCircles: false))
            .select((state) => state.pages.lastOrNull));
    return map == null ? accessUntil : map.accessUntil;
  }
}

/// Frame of a screen about one student: the staff view of [student], or the
/// signed-in student's own when null.
///
/// Staff see whose progress it is and how far their access goes. Once the
/// server refuses the student, the frame shows neither the name nor the data.
class StudentFrame extends ConsumerWidget {
  const StudentFrame({
    super.key,
    required this.student,
    required this.title,
    required this.labels,
    required this.slivers,
    this.tabs,
    this.scrollController,
  });

  final StaffStudent? student;
  final String title;
  final ProgressLabels labels;
  final List<Widget> slivers;
  final Widget? tabs;
  final ScrollController? scrollController;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final student = this.student;
    if (student != null && ref.watch(studentAccessLostProvider(student.key))) {
      return ProgressScaffold(title: title, slivers: [
        SliverToBoxAdapter(child: ProgressUnavailable(labels: labels)),
      ]);
    }
    return ProgressScaffold(
      title: title,
      subtitle: student == null
          ? null
          : labels.facts(
              [labels.person(student.name), labels.name(student.circleName)]),
      tabs: tabs,
      scrollController: scrollController,
      slivers: [
        if (student?.watchAccessUntil(ref) case final accessUntil?)
          ReadOnlyNote(accessUntil: accessUntil, labels: labels),
        ...slivers,
      ],
    );
  }
}

/// Tells former staff that records stop at the day they left.
class ReadOnlyNote extends StatelessWidget {
  const ReadOnlyNote(
      {super.key, required this.accessUntil, required this.labels});

  final DateTime accessUntil;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => SliverPadding(
        padding: const EdgeInsets.only(bottom: 8),
        sliver: SliverToBoxAdapter(
            child: ProgressNote(labels.readOnlyUntil(accessUntil))),
      );
}
