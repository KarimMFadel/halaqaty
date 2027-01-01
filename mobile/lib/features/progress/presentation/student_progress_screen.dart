import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/next_assignment_editor.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_tabs_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/recitation_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/progress/presentation/surah_detail_screen.dart';

/// One student's progress for the staff of a circle. Only a current teacher may
/// add the student's other circles, and only to the map and recitations.
class StudentProgressScreen extends ConsumerWidget {
  const StudentProgressScreen({super.key, required this.student});

  final StaffStudent student;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels = watchMyProgressLabels(context, ref);
    final provider = progressViewProvider(student.key);
    final view = ref.watch(provider);
    // What the server allows here comes with the map of this circle.
    final map = ref.watch(quranMapProvider(view.ownCircle)).pages.lastOrNull;
    final canAssess = map?.canAssess ?? false;
    final isReadOnly = student.watchAccessUntil(ref) != null;
    final hasScope =
        view.tab == ProgressTab.map || view.tab == ProgressTab.recitations;
    return ProgressTabsScreen(
      student: student,
      title: labels.text('تقدم الطالب', 'Student progress'),
      filter: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!isReadOnly)
            NextAssignmentEditor(student: student.key, labels: labels),
          _ScopeControl(
            circleName: student.circleName,
            isReadOnly: isReadOnly,
            canChoose: hasScope && (canAssess || view.showsAllCircles),
            showsAllCircles: view.showsAllCircles,
            onChanged: ref.read(provider.notifier).showAllCircles,
            labels: labels,
          ),
        ],
      ),
      mapHint: canAssess
          ? labels.text('اختر سورة لعرضها أو لتقييم حفظها.',
              'Choose a Surah to view it or assess memorization.')
          : null,
      onOpenSurah: (surahId) => openSurah(context, student, surahId),
      onOpenRecitation: (recitation) =>
          _openRecitation(context, student, recitation),
    );
  }

  /// Opens one Surah of [student], and from there its recitations.
  static void openSurah(
          BuildContext context, StaffStudent student, int surahId) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => SurahDetailScreen(
          surahId: surahId,
          student: student,
          onOpenRecitation: (recitation) =>
              _openRecitation(context, student, recitation),
        ),
      ));

  static void _openRecitation(
          BuildContext context, StaffStudent student, Recitation recitation) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (context) => StudentRecitationScreen(
          student: student,
          recitation: recitation,
          onOpenSurah: (surahId) => openSurah(context, student, surahId),
        ),
      ));
}

enum _Circles { circle, all }

/// Names the only circle shown, or lets a teacher switch to all of them.
class _ScopeControl extends StatelessWidget {
  const _ScopeControl({
    required this.circleName,
    required this.isReadOnly,
    required this.canChoose,
    required this.showsAllCircles,
    required this.onChanged,
    required this.labels,
  });

  final String circleName;
  final bool isReadOnly;
  final bool canChoose;
  final bool showsAllCircles;
  final ValueChanged<bool> onChanged;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) {
    // The frame already says that former staff see one circle's past records.
    if (isReadOnly) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: canChoose
          ? ProgressSegments(
              name: labels.text('نطاق العرض', 'Scope'),
              keyPrefix: 'progressScope',
              labels: {
                _Circles.circle: labels.text('هذه الحلقة', 'This circle'),
                _Circles.all: labels.text('كل الحلقات', 'All circles'),
              },
              selected: showsAllCircles ? _Circles.all : _Circles.circle,
              onSelected: (circles) => onChanged(circles == _Circles.all),
            )
          : ProgressNote(labels.text('${labels.name(circleName)} فقط',
              '${labels.name(circleName)} only')),
    );
  }
}
