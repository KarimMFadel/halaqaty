import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_providers.dart';
import 'package:halaqaty_mobile/features/progress/presentation/my_progress_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/recitation_detail_screen.dart';
import 'package:halaqaty_mobile/features/progress/presentation/surah_detail_screen.dart';

/// Progress opened from Home or Profile stays in that tab, so the bottom
/// navigation remains and Back returns there.
const homeProgressPath = '/home/progress';
const profileProgressPath = '/profile/progress';

/// Progress opened from a notification, above the tabs.
const notificationProgressPath = '/progress';

const _surahs = 'surahs';
const _recitations = 'recitations';
const _circleParameter = 'circle_id';
const _tabParameter = 'tab';

/// The student progress screens under [basePath].
GoRoute progressRoute(String basePath) => GoRoute(
      path: basePath,
      builder: (context, state) => MyProgressScreen(
        initialTab: ProgressTab.values
            .asNameMap()[state.uri.queryParameters[_tabParameter]],
        onOpenSurah: (surahId, circleId) => context
            .push(surahProgressPath(basePath, surahId, circleId: circleId)),
        onOpenRecitation: (recitationId, circleId) => context
            .push(recitationPath(basePath, recitationId, circleId: circleId)),
      ),
      routes: [
        GoRoute(
          path: '$_surahs/:surahId(\\d+)',
          builder: (context, state) {
            final circleId = state.uri.queryParameters[_circleParameter];
            return SurahDetailScreen(
              surahId: int.parse(state.pathParameters['surahId']!),
              circleId: circleId,
              onOpenRecitation: (recitation) => context.push(
                  recitationPath(basePath, recitation.id, circleId: circleId)),
            );
          },
        ),
        GoRoute(
          path: '$_recitations/:recitationId',
          builder: (context, state) => RecitationDetailScreen(
            recitationId: state.pathParameters['recitationId']!,
            onOpenSurah: (surahId) => context.push(surahProgressPath(
              basePath,
              surahId,
              circleId: state.uri.queryParameters[_circleParameter],
            )),
          ),
        ),
      ],
    );

/// My progress with [tab] open.
String progressTabPath(String basePath, ProgressTab tab) =>
    '$basePath?$_tabParameter=${tab.name}';

String surahProgressPath(String basePath, int surahId, {String? circleId}) =>
    _path('$basePath/$_surahs/$surahId', circleId);

String recitationPath(String basePath, String recitationId,
        {String? circleId}) =>
    _path('$basePath/$_recitations/${Uri.encodeComponent(recitationId)}',
        circleId);

String _path(String path, String? circleId) => Uri(
      path: path,
      queryParameters: circleId == null ? null : {_circleParameter: circleId},
    ).toString();
