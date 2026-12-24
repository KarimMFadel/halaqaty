import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/report_screen.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/reports_screen.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/warnings_screen.dart';

const staffReportsPath = '/staff/reports';
const myWarningsPath = '/warnings';
const _reportId = 'reportId';

String staffReportPath(String reportId) =>
    '$staffReportsPath/${Uri.encodeComponent(reportId)}';

/// Report review for app staff and the person's own warnings, above the tabs.
List<GoRoute> moderationRoutes() => [
      GoRoute(
        path: staffReportsPath,
        builder: (_, __) => const ReportsScreen(),
      ),
      GoRoute(
        path: '$staffReportsPath/:$_reportId',
        builder: (_, state) =>
            ReportScreen(reportId: state.pathParameters[_reportId]!),
      ),
      GoRoute(
        path: myWarningsPath,
        builder: (_, __) => const WarningsScreen(),
      ),
    ];
