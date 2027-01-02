import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/identity/identity_provider.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_detail_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_name_text.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/circles/presentation/reload_circle_on_open.dart';

/// Where a circle's waiting join requests are answered.
String joinRequestsPath(String circleId) => '/circles/$circleId/join-requests';

/// Opened from a join-request notice, over whatever is on screen.
GoRoute joinRequestsRoute() => GoRoute(
      path: joinRequestsPath(':id'),
      builder: (_, state) =>
          CircleJoinRequestsScreen(circleId: state.pathParameters['id']!),
    );

/// Lets a teacher or supervisor switch approval on or off and accept or
/// decline the people who asked to join (ADR-039). The server checks the role
/// again on every action.
class CircleJoinRequestsScreen extends ConsumerStatefulWidget {
  const CircleJoinRequestsScreen({super.key, required this.circleId});

  final String circleId;

  @override
  ConsumerState<CircleJoinRequestsScreen> createState() =>
      _CircleJoinRequestsScreenState();
}

class _CircleJoinRequestsScreenState
    extends ConsumerState<CircleJoinRequestsScreen> {
  final Set<String> _busy = {};
  bool _savingPolicy = false;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final circle = ref.watch(circleDetailProvider(widget.circleId));
    final refusal = circle.error;
    final requests = ref.watch(circleJoinRequestsProvider(widget.circleId));
    return ReloadCircleOnOpen(
      circleId: widget.circleId,
      child: Scaffold(
        appBar: AppBar(title: Text(rtl ? 'طلبات الانضمام' : 'Join requests')),
        body: RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              if (circle.valueOrNull case final circle?
                  when !isCircleAccessLost(refusal))
                SwitchListTile(
                  key: const Key('joinApprovalSwitch'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(joinApprovalTitle(rtl)),
                  subtitle: Text(joinApprovalHint(rtl)),
                  value: circle.joinPolicy == joinPolicyApproval,
                  onChanged: _savingPolicy || circle.isArchived
                      ? null
                      : (value) => _setPolicy(value),
                ),
              const Divider(height: 24),
              requests.when(
                loading: () => const HalaqatyLoading(words: (
                  ar: 'جارٍ تحميل الطلبات...',
                  en: 'Loading requests...'
                ), offersWayBack: false),
                error: (error, _) => _noLongerStaff(error)
                    ? Text(
                        key: const Key('joinRequestsNotStaff'),
                        rtl
                            ? 'لم تعد تدير هذه الحلقة'
                            : 'You no longer manage this circle',
                      )
                    : Column(
                        children: [
                          Text(rtl
                              ? 'تعذر تحميل الطلبات'
                              : 'Could not load the requests'),
                          const SizedBox(height: 8),
                          FilledButton(
                            onPressed: _reload,
                            child: Text(rtl ? 'إعادة المحاولة' : 'Retry'),
                          ),
                        ],
                      ),
                data: (waiting) => waiting.isEmpty
                    ? Text(
                        key: const Key('noJoinRequests'),
                        rtl ? 'لا توجد طلبات تنتظر' : 'No requests are waiting',
                      )
                    : Column(
                        children: [
                          for (final request in waiting) _card(request, rtl),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _card(JoinRequest request, bool rtl) {
    final busy = _busy.contains(request.id);
    return Card(
      key: Key('joinRequest-${request.id}'),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            CircleNameText(
              name: localizedPersonName(request.requesterDisplayName, rtl: rtl),
              maxLines: null,
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: Key('declineJoinRequest-${request.id}'),
                    onPressed: busy ? null : () => _answer(request, false),
                    child: Text(rtl ? 'رفض' : 'Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    key: Key('acceptJoinRequest-${request.id}'),
                    onPressed: busy ? null : () => _answer(request, true),
                    child: Text(rtl ? 'قبول' : 'Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _reload() async {
    ref.invalidate(circleDetailProvider(widget.circleId));
    ref.invalidate(circleJoinRequestsProvider(widget.circleId));
  }

  Future<void> _answer(JoinRequest request, bool accept) async {
    setState(() => _busy.add(request.id));
    final error = await _run((api, credentials) => api.answerJoinRequest(
          firebaseIdToken: credentials.token,
          sessionId: credentials.sessionId,
          circleId: widget.circleId,
          requestId: request.id,
          accept: accept,
        ));
    if (!mounted) return;
    setState(() => _busy.remove(request.id));
    ref.invalidate(circleJoinRequestsProvider(widget.circleId));
    if (accept && error == null) {
      ref.invalidate(circleMembersProvider(widget.circleId));
    }
    if (error != null) _show(error);
  }

  Future<void> _setPolicy(bool needsApproval) async {
    setState(() => _savingPolicy = true);
    final error = await _run((api, credentials) => api.setJoinPolicy(
          firebaseIdToken: credentials.token,
          sessionId: credentials.sessionId,
          circleId: widget.circleId,
          joinPolicy: needsApproval ? joinPolicyApproval : joinPolicyOpen,
        ));
    if (!mounted) return;
    setState(() => _savingPolicy = false);
    ref.invalidate(circleDetailProvider(widget.circleId));
    if (error != null) _show(error);
  }

  /// Runs [action] and returns the text to show when it failed.
  Future<String?> _run(
    Future<Object?> Function(CircleApiClient, CircleCredentials) action,
  ) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    try {
      final credentials = await ref.read(circleCredentialsProvider)();
      await action(ref.read(circleApiClientProvider), credentials);
      return null;
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await ref.read(circleSessionLogoutProvider)();
      }
      return _failureText(error, rtl);
    } on IdentityFailure {
      return circleMutationErrorLabel(rtl);
    } on StateError {
      return circleMutationErrorLabel(rtl);
    }
  }

  void _show(String text) {
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(text)));
  }
}

/// The person lost the role, left, or the circle is gone: retrying cannot help.
bool _noLongerStaff(Object error) {
  final status = error is DioException ? error.response?.statusCode : null;
  return status == 403 || status == 404;
}

String _failureText(DioException error, bool rtl) {
  final body = error.response?.data;
  final envelope = body is Map ? body['error'] : null;
  final code = envelope is Map ? envelope['code']?.toString() : null;
  final message = envelope is Map ? envelope['message']?.toString() : null;
  if (code == 'ERR_PROFILE_INCOMPLETE') {
    return rtl
        ? 'لم يُكمل صاحب الطلب ملفه الشخصي بعد'
        : 'This person has not completed their profile yet';
  }
  return switch (message) {
    'circle has reached its maximum capacity' =>
      rtl ? 'الحلقة مكتملة السعة' : 'This circle is full',
    'user has reached the maximum of 10 circles' => rtl
        ? 'صاحب الطلب في 10 حلقات بالفعل'
        : 'This person is already in 10 circles',
    'join request is no longer waiting for an answer' => rtl
        ? 'هذا الطلب لم يعد ينتظر ردًا'
        : 'This request no longer waits for an answer',
    _ => circleMutationErrorLabel(rtl),
  };
}
