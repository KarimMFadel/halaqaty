import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/data/progress_api_client.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';

/// Sections of a progress screen, in tab order.
enum ProgressTab { attendance, map, recitations }

/// What the student has chosen to see on My Progress.
class MyProgressView {
  const MyProgressView({
    this.tab = ProgressTab.attendance,
    this.circleId,
    this.surahQuery = '',
    this.openedTabs = const {ProgressTab.attendance},
  });

  final ProgressTab tab;

  /// Null shows all circles.
  final String? circleId;
  final String surahQuery;

  /// Tabs whose data stays loaded while this circle is selected.
  final Set<ProgressTab> openedTabs;
}

class MyProgressController extends StateNotifier<MyProgressView> {
  MyProgressController() : super(const MyProgressView());

  void openTab(ProgressTab tab) => state = MyProgressView(
        tab: tab,
        circleId: state.circleId,
        surahQuery: state.surahQuery,
        openedTabs: {...state.openedTabs, tab},
      );

  void chooseCircle(String? circleId) => state = MyProgressView(
        tab: state.tab,
        circleId: circleId,
        surahQuery: state.surahQuery,
        openedTabs: {state.tab},
      );

  void searchSurahs(String query) => state = MyProgressView(
        tab: state.tab,
        circleId: state.circleId,
        surahQuery: query,
        openedTabs: state.openedTabs,
      );
}

/// Every provider below watches this, so signing out or switching account
/// discards the previous student's choices and data.
final _accountProvider = Provider.autoDispose<String?>(
  (ref) => ref.watch(authControllerProvider.select((auth) => auth.sessionId)),
);

final progressCredentialsProvider =
    Provider<Future<ProgressCredentials> Function()>((ref) => () async {
          final user = ref.read(firebaseAuthProvider).currentUser;
          final sessionId = ref.read(authControllerProvider).sessionId;
          final token = await user?.getIdToken();
          if (sessionId == null || token == null || token.isEmpty) {
            throw StateError('Progress session is unavailable.');
          }
          return (token: token, sessionId: sessionId);
        });

/// Sends one request for the signed-in student. An expired session signs out.
typedef _ProgressRequest = Future<T> Function<T>(
  Future<T> Function(ProgressApiClient api, ProgressCredentials credentials)
      send,
);

final _requestProvider = Provider.autoDispose<_ProgressRequest>((ref) {
  ref.watch(_accountProvider);
  final api = ref.watch(progressApiClientProvider);
  return <T>(send) async {
    final credentials = await ref.read(progressCredentialsProvider)();
    try {
      return await send(api, credentials);
    } on DioException catch (error) {
      final isCurrentAccount =
          ref.read(authControllerProvider).sessionId == credentials.sessionId;
      if (error.response?.statusCode == 401 && isCurrentAccount) {
        await ref.read(authControllerProvider.notifier).logout();
      }
      rethrow;
    }
  };
});

final myProgressControllerProvider =
    StateNotifierProvider.autoDispose<MyProgressController, MyProgressView>(
        (ref) {
  ref.watch(_accountProvider);
  return MyProgressController();
});

/// All circles in the student's history, from every page.
final myCirclesProvider = StateNotifierProvider.autoDispose<
    ProgressLoadController<List<CircleHistoryItem>>,
    ProgressLoadState<List<CircleHistoryItem>>>((ref) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) async {
        final circles = <CircleHistoryItem>[];
        String? cursor;
        do {
          final page = await api.myCircles(credentials, cursor: cursor);
          circles.addAll(page.content);
          cursor = page.nextCursor;
        } while (cursor != null);
        return (content: circles, nextCursor: null);
      }));
});

typedef MySessionsScope = ({String? circleId, bool practicedOnly});

final mySessionsProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<SessionHistoryItem>>,
    ProgressLoadState<List<SessionHistoryItem>>,
    MySessionsScope>((ref, scope) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((cursor) => request(
        (api, credentials) => api.mySessions(
          credentials,
          circleId: scope.circleId,
          practicedOnly: scope.practicedOnly,
          cursor: cursor,
        ),
      ));
});

final myQuranMapProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<List<SurahProgress>>,
    ProgressLoadState<List<SurahProgress>>,
    String?>((ref, circleId) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) async => (
        content: await api.myQuranMap(credentials, circleId: circleId),
        nextCursor: null,
      )));
});

typedef MySurahScope = ({int surahId, String? circleId});

final mySurahProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<SurahDetail>,
    ProgressLoadState<SurahDetail>,
    MySurahScope>((ref, scope) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((cursor) => request(
        (api, credentials) => api.mySurah(
          credentials,
          surahId: scope.surahId,
          circleId: scope.circleId,
          cursor: cursor,
        ),
      ));
});

final myRecitationProvider = StateNotifierProvider.autoDispose.family<
    ProgressLoadController<Recitation>,
    ProgressLoadState<Recitation>,
    String>((ref, recitationId) {
  final request = ref.watch(_requestProvider);
  return ProgressLoadController((_) => request((api, credentials) async => (
        content: await api.myRecitation(credentials, recitationId),
        nextCursor: null,
      )));
});
