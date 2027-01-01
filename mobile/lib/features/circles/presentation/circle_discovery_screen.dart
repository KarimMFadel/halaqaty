import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/features/circles/application/circle_discovery_controller.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_detail_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_join_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_name_text.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_load_error.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_ui_labels.dart';
import 'package:halaqaty_mobile/features/circles/presentation/create_circle_screen.dart';
import 'package:halaqaty_mobile/features/circles/presentation/circle_invitation_inbox_screen.dart';

final _publicJoinFailureProvider =
    StateProvider.autoDispose<CircleJoinFailure?>((ref) => null);

/// The pages of the Circles tab, for what has to return to its first one.
final circlesNavigatorKey =
    GlobalKey<NavigatorState>(debugLabel: 'circlesNavigator');

class CircleDiscoveryScreen extends ConsumerStatefulWidget {
  const CircleDiscoveryScreen({
    super.key,
    this.onOpenInvite,
    this.opensDiscover = false,
  });

  /// Whether the public circles show first, instead of the person's own.
  final bool opensDiscover;
  final VoidCallback? onOpenInvite;

  @override
  ConsumerState<CircleDiscoveryScreen> createState() =>
      _CircleDiscoveryScreenState();
}

class _CircleDiscoveryScreenState extends ConsumerState<CircleDiscoveryScreen> {
  bool _confirmingJoin = false;
  final Set<String> _withdrawing = {};
  int _feedbackGeneration = 0;

  void _clearJoinFeedback() {
    _feedbackGeneration++;
    ref.read(_publicJoinFailureProvider.notifier).state = null;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (mounted) {
        final controller = ref.read(circleDiscoveryControllerProvider.notifier);
        await controller.loadMyCircles();
        if (mounted) await controller.loadMyJoinRequests();
        if (mounted) await controller.discover();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(circleDiscoveryControllerProvider);
    final joinFailure = ref.watch(_publicJoinFailureProvider);
    ref.listen(myCirclesRefreshProvider, (_, __) => _refresh());
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return DefaultTabController(
      length: 2,
      initialIndex: widget.opensDiscover ? 1 : 0,
      child: Builder(
        builder: (context) => Scaffold(
          appBar:
              AppBar(title: Text(rtl ? 'اكتشاف الحلقات' : 'Discover circles')),
          body: SafeArea(
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Semantics(
                    label: rtl ? 'ابحث عن حلقة عامة' : 'Search public circles',
                    child: TextField(
                      key: const Key('circleDiscoverySearchField'),
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        label: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: AlignmentDirectional.centerStart,
                          child: Text(
                              rtl
                                  ? 'ابحث عن حلقة عامة'
                                  : 'Search public circles',
                              maxLines: 1),
                        ),
                        prefixIcon: const Icon(Icons.search),
                      ),
                      onSubmitted: (query) {
                        _clearJoinFeedback();
                        DefaultTabController.of(context).animateTo(1);
                        ref
                            .read(circleDiscoveryControllerProvider.notifier)
                            .discover(query: query);
                      },
                    ),
                  ),
                ),
                TabBar(
                  onTap: (_) {
                    final controller = DefaultTabController.of(context);
                    if (controller.indexIsChanging &&
                        controller.previousIndex != controller.index) {
                      _clearJoinFeedback();
                    }
                  },
                  tabs: [
                    Tab(
                      key: const Key('circleTabMyCircles'),
                      height: 48,
                      child: SizedBox(
                        height: 48,
                        child: Center(
                          child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(rtl ? 'حلقاتي' : 'My circles',
                                  maxLines: 1)),
                        ),
                      ),
                    ),
                    Tab(
                      key: const Key('circleTabDiscover'),
                      height: 48,
                      child: SizedBox(
                        height: 48,
                        child: Center(
                            child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(rtl ? 'اكتشاف' : 'Discover',
                                    maxLines: 1))),
                      ),
                    ),
                  ],
                ),
                if (MediaQuery.viewInsetsOf(context).bottom > 0)
                  Flexible(
                    fit: FlexFit.loose,
                    child: SingleChildScrollView(child: _actions(rtl)),
                  )
                else
                  _actions(rtl),
                Expanded(
                  child: Column(
                    children: [
                      if (joinFailure != null)
                        Semantics(
                          liveRegion: true,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Text(
                              circleFailureText(joinFailure, rtl),
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        ),
                      Expanded(
                        child: NotificationListener<ScrollUpdateNotification>(
                          onNotification: (notification) {
                            if (notification.depth == 0 &&
                                notification.metrics.axis == Axis.horizontal) {
                              _clearJoinFeedback();
                            }
                            return false;
                          },
                          child: _content(state, rtl),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _content(CircleDiscoveryState state, bool rtl) {
    if (state.isLoading &&
        state.myCircles.isEmpty &&
        state.publicCircles.isEmpty) {
      return const HalaqatyLoading(
          key: Key('circleDiscoveryLoading'),
          words: (ar: 'جارٍ تحميل الحلقات...', en: 'Loading circles...'));
    }
    final joinedCircleIds = state.myCircles.map((circle) => circle.id).toSet();
    final publicCircles = state.publicCircles
        .where((circle) => !joinedCircleIds.contains(circle.id))
        .toList();

    return TabBarView(
      children: [
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                rtl ? 'حلقاتي' : 'My circles',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (state.myCirclesFailure != null)
                CircleLoadError(
                  failure: state.myCirclesFailure!,
                  onRetry: _refresh,
                ),
              if (state.myCirclesFailure == null && state.myCircles.isEmpty)
                Text(
                  rtl
                      ? 'لم تنضم إلى أي حلقة بعد. اكتشف الحلقات العامة أو استخدم رابط دعوة.'
                      : 'You have not joined a circle yet. Discover public circles or use an invite link.',
                )
              else if (state.myCircles.isNotEmpty)
                ...state.myCircles.map((circle) => _myCircleCard(circle, rtl)),
              if (state.myJoinRequests.isNotEmpty) ...[
                const SizedBox(height: 16),
                Text(
                  rtl ? 'طلبات الانضمام' : 'Join requests',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                ...state.myJoinRequests
                    .map((request) => _myJoinRequestCard(request, rtl)),
              ],
            ],
          ),
        ),
        RefreshIndicator(
          onRefresh: _refresh,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                rtl ? 'الحلقات العامة' : 'Public circles',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 8),
              if (state.publicCirclesFailure != null)
                CircleLoadError(
                  failure: state.publicCirclesFailure!,
                  onRetry: _refresh,
                ),
              if (state.publicCirclesFailure == null && publicCircles.isEmpty)
                Text(rtl ? 'لا توجد حلقات عامة متاحة' : 'No public circles')
              else if (publicCircles.isNotEmpty)
                ...publicCircles.map(
                  (circle) => _circleCard(circle, state, rtl),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _refresh() async {
    ref.read(_publicJoinFailureProvider.notifier).state = null;
    final controller = ref.read(circleDiscoveryControllerProvider.notifier);
    await controller.loadMyCircles();
    if (mounted) await controller.loadMyJoinRequests();
    if (mounted) await controller.discover();
  }

  Widget _actions(bool rtl) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            FilledButton.icon(
              key: const Key('openCreateCircleButton'),
              onPressed: _openCreate,
              icon: const Icon(Icons.add),
              label: Text(rtl ? 'إنشاء حلقة' : 'Create circle'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('openInviteJoinButton'),
              onPressed: widget.onOpenInvite ?? _openInvite,
              icon: const Icon(Icons.link),
              label: Text(
                rtl ? 'لديّ رابط دعوة' : 'I have an invite link',
              ),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              key: const Key('openCircleInvitations'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const CircleInvitationInboxScreen(),
                ),
              ),
              icon: const Icon(Icons.mail_outline),
              label: Text(rtl ? 'دعواتي' : 'My invitations'),
            ),
          ],
        ),
      );

  Widget _myCircleCard(CircleSummary circle, bool rtl) {
    return Card(
      child: ListTile(
        key: Key('openCircle-${circle.id}'),
        leading: const HalaqatyBadge.icon(Icons.auto_stories),
        title: CircleNameText(name: circle.name, maxLines: null),
        subtitle: circle.description == null
            ? null
            : Text(
                circle.description!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => CircleDetailScreen(circleId: circle.id),
          ),
        ),
      ),
    );
  }

  Widget _myJoinRequestCard(JoinRequest request, bool rtl) {
    return Card(
      key: Key('myJoinRequest-${request.circleId}'),
      child: ListTile(
        leading: const HalaqatyBadge.icon(Icons.hourglass_top),
        title: CircleNameText(name: request.circleName, maxLines: null),
        subtitle: Text(joinRequestWaitingLabel(rtl)),
        trailing: TextButton(
          key: Key('cancelJoinRequest-${request.circleId}'),
          onPressed: _withdrawing.contains(request.circleId)
              ? null
              : () => _cancelRequest(request, rtl),
          child: Text(rtl ? 'سحب الطلب' : 'Withdraw'),
        ),
      ),
    );
  }

  Future<void> _cancelRequest(JoinRequest request, bool rtl) async {
    setState(() => _withdrawing.add(request.circleId));
    final result = await ref
        .read(circleDiscoveryControllerProvider.notifier)
        .cancelMyJoinRequest(request.circleId);
    if (!mounted) return;
    setState(() => _withdrawing.remove(request.circleId));
    final message = switch (result) {
      JoinRequestWithdrawal.withdrawn => null,
      JoinRequestWithdrawal.alreadyAnswered => rtl
          ? 'تمت الإجابة على هذا الطلب بالفعل'
          : 'This request was already answered',
      JoinRequestWithdrawal.failed => circleMutationErrorLabel(rtl),
    };
    if (message == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  Widget _circleCard(
    CircleSummary circle,
    CircleDiscoveryState state,
    bool rtl,
  ) {
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: '${rtl ? 'حلقة عامة' : 'Public circle'}: ${circle.name}',
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const HalaqatyBadge.icon(Icons.auto_stories),
                  const SizedBox(width: 12),
                  Expanded(
                    child: CircleNameText(
                      name: circle.name,
                      maxLines: null,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ],
              ),
              if (circle.description case final description?) ...[
                const SizedBox(height: 6),
                Text(
                  description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
              const SizedBox(height: 8),
              Text('${rtl ? 'السعة' : 'Capacity'}: ${circle.maxCapacity}'),
              Text(
                '${rtl ? 'اللغة' : 'Language'}: '
                '${circleLanguageLabel(circle.language, rtl)}',
              ),
              Text(_genderText(circle.genderRestriction, rtl)),
              const SizedBox(height: 12),
              if (state.myJoinRequests
                  .any((request) => request.circleId == circle.id))
                Text(
                  joinRequestWaitingLabel(rtl),
                  key: Key('joinRequestWaiting-${circle.id}'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleSmall,
                )
              else
                FilledButton(
                  key: Key('joinCircle-${circle.id}'),
                  onPressed: state.joiningCircleId == null
                      ? () => _confirmJoin(circle)
                      : null,
                  child: state.joiningCircleId == circle.id
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(circle.joinPolicy == joinPolicyApproval
                          ? askToJoinLabel(rtl)
                          : (rtl ? 'انضمام' : 'Join')),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmJoin(CircleSummary circle) async {
    if (_confirmingJoin ||
        ref.read(circleDiscoveryControllerProvider).joiningCircleId != null) {
      return;
    }
    _confirmingJoin = true;
    _clearJoinFeedback();
    final generation = _feedbackGeneration;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    var dialogClosed = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(rtl ? 'تأكيد الانضمام' : 'Confirm joining'),
        content: Text(
          circle.joinPolicy == joinPolicyApproval
              ? (rtl
                  ? 'سيصل طلبك إلى معلّم ${circle.name} أو مشرفها. هل تريد إرساله؟'
                  : 'Your request goes to a teacher or supervisor of ${circle.name}. Send it?')
              : (rtl
                  ? 'هل تريد الانضمام إلى ${circle.name}؟'
                  : 'Do you want to join ${circle.name}?'),
        ),
        actions: [
          TextButton(
            onPressed: () {
              if (dialogClosed || ModalRoute.of(context)?.isCurrent != true) {
                return;
              }
              dialogClosed = true;
              Navigator.pop(context, false);
            },
            child: Text(rtl ? 'إلغاء' : 'Cancel'),
          ),
          FilledButton(
            key: const Key('confirmCircleJoinButton'),
            onPressed: () {
              if (dialogClosed || ModalRoute.of(context)?.isCurrent != true) {
                return;
              }
              dialogClosed = true;
              Navigator.pop(context, true);
            },
            child: Text(rtl ? 'انضمام' : 'Join'),
          ),
        ],
      ),
    );
    _confirmingJoin = false;
    if (confirmed != true ||
        !mounted ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final result = await ref
        .read(circleDiscoveryControllerProvider.notifier)
        .joinPublic(circle);
    if (!mounted ||
        ModalRoute.of(context)?.isCurrent != true ||
        generation != _feedbackGeneration ||
        result == null) {
      return;
    }
    switch (result.attempt) {
      case CircleJoinAttempt.failed:
        ref.read(_publicJoinFailureProvider.notifier).state = result.failure;
        return;
      case CircleJoinAttempt.requested:
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(joinRequestWaitingLabel(rtl))),
        );
        return;
      case CircleJoinAttempt.joined:
        break;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CircleDetailScreen(circleId: circle.id),
      ),
    );
  }

  void _openInvite() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const CircleJoinScreen()),
    );
  }

  Future<void> _openCreate() async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => CreateCircleScreen(onCreated: _openCreatedCircle),
      ),
    );
    // Pick up a circle created (or list changes) while the form was open.
    if (mounted) {
      await ref
          .read(circleDiscoveryControllerProvider.notifier)
          .loadMyCircles();
    }
  }

  void _openCreatedCircle(CircleResponse circle) {
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => CircleDetailScreen(circleId: circle.id),
      ),
    );
  }

  String _genderText(String gender, bool rtl) {
    final label = circleAudienceLabel(gender, rtl);
    return rtl ? 'الفئة: $label' : 'Audience: $label';
  }
}
