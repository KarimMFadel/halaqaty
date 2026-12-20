import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/excuse_review_screen.dart';
import 'package:halaqaty_mobile/features/attendance/presentation/student_excuse_screen.dart';

const _excuses = '/excuses';
const _review = 'review';
const _requestId = 'requestId';

/// One request opened from a notification, above the tabs: the student's own,
/// and the staff's review of it.
List<GoRoute> excuseRoutes() => [
      GoRoute(
        path: '$_excuses/:$_requestId',
        builder: (_, state) =>
            StudentExcuseScreen.request(state.pathParameters[_requestId]!),
      ),
      GoRoute(
        path: '$_excuses/:$_requestId/$_review',
        builder: (_, state) =>
            ExcuseReviewScreen(requestId: state.pathParameters[_requestId]!),
      ),
    ];

String excusePath(String requestId) =>
    '$_excuses/${Uri.encodeComponent(requestId)}';

String excuseReviewPath(String requestId) =>
    '${excusePath(requestId)}/$_review';
