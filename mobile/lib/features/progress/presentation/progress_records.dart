import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/attendance/application/excuse_providers.dart';
import 'package:halaqaty_mobile/features/attendance/data/attendance_api_client.dart';
import 'package:halaqaty_mobile/features/attendance/domain/excuse_models.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/session_card.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One session with its attendance status and completed recitations.
class SessionHistoryCard extends StatelessWidget {
  const SessionHistoryCard({
    super.key,
    required this.session,
    required this.labels,
    this.entry,
  });

  final SessionHistoryItem session;
  final ProgressLabels labels;

  /// The student's way into an excuse. Staff have none here.
  final Widget? entry;

  @override
  Widget build(BuildContext context) {
    final status = labels.attendance(session);
    return SessionCard(
      icon: status.icon,
      circle: Text(session.circleName,
          style: Theme.of(context).textTheme.titleSmall),
      status: ProgressStatusChip(icon: status.icon, label: status.label),
      date: labels.date(session.startedAt),
      entry: entry,
      details: [
        if (session.recitations.isEmpty)
          ProgressNote(
              labels.text('دون تلاوة مكتملة', 'No completed recitation')),
        for (final recitation in session.recitations)
          ProgressNote(labels.facts([
            labels.recitationTitle(recitation),
            labels.text('تلاوة مكتملة', 'completed recitation'),
          ])),
        if (!session.isAttendanceRecorded)
          ProgressNote(labels.text(
              'لا تدخل في نسب الحضور.', 'Not counted in the rates.')),
      ],
    );
  }
}

/// A session of the signed-in student, with their excuse for it.
class MySessionCard extends ConsumerStatefulWidget {
  const MySessionCard({super.key, required this.session, required this.labels});

  final SessionHistoryItem session;
  final ProgressLabels labels;

  @override
  ConsumerState<MySessionCard> createState() => _MySessionCardState();
}

class _MySessionCardState extends ConsumerState<MySessionCard> {
  ExcuseOccurrence get _occurrence => (
        circleId: widget.session.circleId,
        sessionId: widget.session.sessionId,
        scheduleId: null,
        originalLocalDate: null,
      );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(sessionExcusesProvider.notifier).lookUpOnce(_occurrence);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final MySessionCard(:session, :labels) = widget;
    // New when the account becomes known: it has looked nothing up yet.
    ref.listen(sessionExcusesProvider.notifier,
        (_, excuses) => excuses.lookUpOnce(_occurrence));
    final excuses = ref.watch(sessionExcusesProvider).known;
    final excuse = excuses[session.sessionId];
    // While it is unknown, the action could hide an existing request.
    final isKnown = excuses.containsKey(session.sessionId);
    return SessionHistoryCard(
      session: session,
      labels: labels,
      entry: excuse != null || isKnown && _canSend()
          ? ExcuseEntry(
              key: Key('excuseEntry-${session.sessionId}'),
              excuse: excuse,
              session: labels
                  .facts([session.circleName, labels.date(session.startedAt)]),
              labels: labels,
              isBesideAttendance: true,
              onOpen: _open,
            )
          : null,
    );
  }

  /// Only an absence can be excused, and only in a circle the student is known
  /// to be still in.
  bool _canSend() {
    final status = widget.session.attendanceStatus;
    final isMissed =
        status == AttendanceStatus.absent || status == AttendanceStatus.excused;
    return isMissed &&
        ref.watch(myCirclesProvider).pages.expand((circles) => circles).any(
            (circle) =>
                circle.circleId == widget.session.circleId &&
                circle.isActiveMember);
  }

  Future<void> _open() async {
    final excuses = ref.read(sessionExcusesProvider.notifier);
    final session = widget.session;
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => StudentExcuseScreen.session(
        occurrence: _occurrence,
        session: (
          circleName: session.circleName,
          startsAt: session.startedAt,
        ),
      ),
    ));
    if (excuses.mounted) await excuses.refresh(_occurrence);
  }
}

/// Says that some sessions do not show their excuse. Takes no space otherwise.
class SessionExcusesFailed extends ConsumerWidget {
  const SessionExcusesFailed({super.key, required this.labels});

  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(sessionExcusesProvider.select((state) => state.hasFailure))
          ? ProgressRefreshFailed(
              message: labels.text('تعذر تحميل بعض الأعذار.',
                  'Some excuses could not be loaded.'),
              labels: labels,
              onRetry: ref.watch(sessionExcusesProvider.notifier).retry,
            )
          : const SizedBox.shrink();
}

/// One recitation with its grade. The whole row opens its detail.
class RecitationRow extends StatelessWidget {
  const RecitationRow({
    super.key,
    required this.recitation,
    required this.labels,
    required this.onTap,
  });

  final Recitation recitation;
  final ProgressLabels labels;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ProgressCard(
          onTap: onTap,
          child: Row(
            children: [
              const ProgressRowIcon(Icons.menu_book_outlined),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      labels.recitationTitle(recitation),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    ProgressNote(labels.recitationFacts(recitation)),
                    ProgressNote(recitation.isHidden
                        ? labels.text(
                            'التقييم والملاحظة مخفيان', 'Grade and note hidden')
                        : '${labels.text('التقييم', 'Grade')}: '
                            '${labels.grade(recitation.grade)}'),
                  ],
                ),
              ),
              // Material mirrors this direction-aware icon once for RTL.
              const Icon(Icons.chevron_right),
            ],
          ),
        ),
      ),
    );
  }
}
