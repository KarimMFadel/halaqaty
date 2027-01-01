import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/attendance_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/circle_excuses_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_routes.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_discovery_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_requests_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/circle_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_routes.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_frame.dart';
import 'package:halaqaty_mobile/features/progress/presentation/student_progress_screen.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_presence.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_room_screen.dart';

// The existing pages that the cards of Home open (FR-005). Each checks access
// again, and Home loads by itself when it is back on screen.

/// Enters a live session, unless the person is in another one.
void joinSession(BuildContext context, WidgetRef ref, HomeSession session,
    {required bool isStaff}) {
  final sessionId = session.sessionId;
  if (sessionId == null) return;
  // A second room would fight the open one over the audio.
  if (ref.read(isInLiveRoomProvider)()) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        key: const Key('homeAlreadyInRoom'),
        content: Text(rtl
            ? 'أنت في جلسة مباشرة. اخرج منها أولًا.'
            : 'You are in a live session. Leave it first.'),
      ));
    return;
  }
  unawaited(openSessionRoom(
    context,
    SessionRoomScreen(
      sessionId: sessionId,
      circleId: session.circleId,
      circleName: session.circleName,
      canCorrectAttendance: isStaff,
    ),
  ));
}

void openCalendar(BuildContext context) => context.push('/calendar');

void openMyProgress(BuildContext context) => context.push(homeProgressPath);

void openQuranMap(BuildContext context) =>
    context.push(progressTabPath(homeProgressPath, ProgressTab.map));

void openMySurah(BuildContext context, int surahId) =>
    context.push(surahProgressPath(homeProgressPath, surahId));

void openMyRecitation(BuildContext context, String recitationId) =>
    context.push(recitationPath(homeProgressPath, recitationId));

void openStudent(BuildContext context, HomeStudent student,
        {required String circleId, required String circleName}) =>
    _push(
        context,
        StudentProgressScreen(
            student: _staffStudent(student, circleId, circleName)));

void openAssessment(BuildContext context, HomeAssessment assessment) =>
    StudentProgressScreen.openSurah(
      context,
      _staffStudent(
          assessment.student, assessment.circleId, assessment.circleName),
      assessment.surahId,
    );

void openJoinRequests(BuildContext context, HomeCircleCount circle) =>
    context.push(joinRequestsPath(circle.circleId));

/// A single excuse opens its own page, several open the circle's list.
void openExcuses(BuildContext context, HomeCircleCount circle) {
  if (circle.requestId case final requestId?) {
    context.push(excuseReviewPath(requestId));
    return;
  }
  _push(
      context,
      CircleExcusesScreen(
          circleId: circle.circleId, circleName: circle.circleName));
}

void openLastSession(BuildContext context, HomeLastSessions last) => _push(
    context,
    AttendanceScreen(
      sessionId: last.sessions.last.sessionId,
      canCorrect: true,
      circleId: last.circleId,
      circleName: last.circleName,
    ));

void openCircleProgress(BuildContext context, String circleId) =>
    _push(context, _NamedCircleProgress(circleId));

void openDiscovery(BuildContext context) =>
    _openCircles(context, '/circles?tab=discover');

void openMyCircles(BuildContext context) => _openCircles(context, '/circles');

/// The tab may have pages open over its lists, and another list than [path]
/// asks for. The pages close, down to one that asks before it is left. The time
/// makes each request a new one, which opens the list again.
void _openCircles(BuildContext context, String path) {
  circlesNavigatorKey.currentState?.popUntil((route) =>
      route.isFirst || route.popDisposition == RoutePopDisposition.doNotPop);
  context.go(path, extra: DateTime.now().microsecondsSinceEpoch);
}

void openInvitations(BuildContext context) => context.push('/my-invitations');

void openInviteLink(BuildContext context) =>
    _push(context, const CircleJoinScreen());

void openCircleCreation(BuildContext context) => _push(
    context,
    Builder(
      builder: (context) => CreateCircleScreen(
        onCreated: (circle) => Navigator.of(context).pushReplacement(
            MaterialPageRoute<void>(
                builder: (_) => CircleDetailScreen(circleId: circle.id))),
      ),
    ));

void _push(BuildContext context, Widget screen) =>
    unawaited(Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => screen)));

StaffStudent _staffStudent(
        HomeStudent student, String circleId, String circleName) =>
    StaffStudent(
      id: student.id,
      name: student.name,
      circleId: circleId,
      circleName: circleName,
    );

/// The good news of Home does not name the circle, which this page shows.
class _NamedCircleProgress extends ConsumerWidget {
  const _NamedCircleProgress(this.circleId);

  final String circleId;

  @override
  Widget build(BuildContext context, WidgetRef ref) => CircleProgressScreen(
        circleId: circleId,
        circleName:
            ref.watch(circleDetailProvider(circleId)).valueOrNull?.name ?? '',
      );
}
