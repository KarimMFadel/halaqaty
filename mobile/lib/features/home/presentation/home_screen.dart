import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/home/application/home_provider.dart';
import 'package:halaqaty_mobile/features/home/application/home_side.dart';
import 'package:halaqaty_mobile/features/home/domain/home_layout.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/home/presentation/circles_cards.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_links.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_loading.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_side_switch.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_start_view.dart';
import 'package:halaqaty_mobile/features/home/presentation/learning_cards.dart';
import 'package:halaqaty_mobile/features/home/presentation/session_block.dart';
import 'package:halaqaty_mobile/features/notifications/presentation/notification_bell.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The Home tab: what is next and what deserves attention, for a student, for
/// staff, for both, and for a new person (F-024).
class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  late final AppLifecycleListener _lifecycle;

  /// Whether the tab is open and no page covers it.
  bool _isOnTop = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
        onShow: _updateVisibility, onHide: _updateVisibility);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Tickers stop under a full page and in another tab, but not under a menu.
    _isOnTop = TickerMode.valuesOf(context).enabled;
    // Providers cannot change while the tree is being built.
    SchedulerBinding.instance.addPostFrameCallback((_) => _updateVisibility());
  }

  void _updateVisibility() {
    if (!mounted) return;
    final isAppShown = switch (SchedulerBinding.instance.lifecycleState) {
      AppLifecycleState.hidden ||
      AppLifecycleState.paused ||
      AppLifecycleState.detached =>
        false,
      _ => true,
    };
    ref.read(homeVisibleProvider.notifier).state = _isOnTop && isAppShown;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = HomeLabels.watch(context, ref);
    final (home, hasFailed) = ref
        .watch(homeProvider.select((state) => (state.home, state.hasFailed)));
    final side = ref.watch(homeSideProvider);
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: 56,
        titleSpacing: 16,
        title: const _Greeting(),
        actions: [
          const NotificationBell(),
          IconButton(
            tooltip: labels.text('التقويم', 'Calendar'),
            onPressed: () => openCalendar(context),
            icon: const Icon(Icons.calendar_month_outlined),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: ref.read(homeProvider.notifier).load,
          child: ListView(
            key: const Key('homeList'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            children: [
              if (home == null && hasFailed)
                HomeLoadError(
                    labels: labels,
                    onRetry: ref.read(homeProvider.notifier).load)
              else if (home == null || home.hasBothRoles && side == null)
                HomeLoading(labels: labels)
              else ...[
                if (hasFailed) HomeOutdated(labels: labels),
                _HomeContent(
                  home: home,
                  side: switch (home) {
                    Home(hasBothRoles: true) => side!,
                    Home(learning: _?) => HomeSide.learning,
                    _ => HomeSide.circles,
                  },
                  labels: labels,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Greeting extends ConsumerWidget {
  const _Greeting();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final name = ref.watch(authControllerProvider
        .select((auth) => auth.user?.displayName?.trim()));
    final hasName = name != null && name.isNotEmpty;
    return Row(
      spacing: 8,
      children: [
        const ExcludeSemantics(child: HalaqatyLogo(size: 34)),
        Flexible(
          child: Text(
            rtl
                ? (hasName ? 'أهلاً، $name' : 'أهلاً بك')
                : (hasName ? 'Hello, $name' : 'Welcome'),
            key: const Key('homeGreeting'),
            // The app bar ends what is too long with dots.
            maxLines: 1,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontSize: 20, color: Theme.of(context).colorScheme.pageTitle),
          ),
        ),
      ],
    );
  }
}

class _HomeContent extends ConsumerWidget {
  const _HomeContent(
      {required this.home, required this.side, required this.labels});

  final Home home;
  final HomeSide side;
  final HomeLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Home(:learning, :circles, :start) = home;
    final hasBoth = home.hasBothRoles;
    final isStacked = usesLargeText(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: homeGap,
      children: [
        if (hasBoth)
          HomeSideSwitch(
            selected: side,
            liveSides: {
              if (learning?.session?.state == HomeSessionState.live)
                HomeSide.learning,
              if (circles?.session?.state == HomeSessionState.live)
                HomeSide.circles,
            },
            onSelected: ref.read(homeSideProvider.notifier).choose,
            labels: labels,
            isStacked: isStacked,
          ),
        if (learning != null && side == HomeSide.learning)
          ..._learning(context, learning,
              hasBoth: hasBoth, isStacked: isStacked),
        if (circles != null && side == HomeSide.circles)
          ..._circles(circles, hasBoth: hasBoth, isStacked: isStacked),
        if (start != null) HomeStartView(start: start, labels: labels),
      ],
    );
  }

  List<Widget> _learning(BuildContext context, HomeLearning learning,
      {required bool hasBoth, required bool isStacked}) {
    final (:message, :tiles, :end) =
        layoutLearning(learning, hasBothRoles: hasBoth);
    Widget card(LearningCard card, {bool isTile = false}) =>
        learningCard(context, card, learning, labels, isTile: isTile);
    return [
      SessionBlock(
        session: learning.session,
        isStaff: false,
        labels: labels,
        preparation: ({required isDue, required isExcused}) => AssignmentPanel(
            learning: learning,
            labels: labels,
            isDue: isDue,
            isExcused: isExcused),
      ),
      if (message != null) card(message),
      if (tiles case [final only])
        card(only)
      else if (tiles.isNotEmpty)
        HomeTiles(isStacked: isStacked, tiles: [
          for (final tile in tiles) card(tile, isTile: true),
        ]),
      ...switch (end) {
        LearningEnd.journey => [
            JourneyCard(juz: learning.juz, labels: labels),
          ],
        LearningEnd.proof => [
            Encouragement(
              key: const Key('homeProof'),
              icon: Icons.outlined_flag,
              says: labels.proof(learning.proof!),
              onTap: () =>
                  openMyRecitation(context, learning.proof!.recitationId),
            ),
          ],
        LearningEnd.steady => [
            Encouragement(
              key: const Key('homeSteady'),
              icon: Icons.check,
              says: labels.steady(learning.steadySessions!),
            ),
          ],
        null => const [],
      },
    ];
  }

  List<Widget> _circles(HomeCircles circles,
      {required bool hasBoth, required bool isStacked}) {
    final HomeCircles(:session, :readiness) = circles;
    final tiles = layoutCircles(circles);
    return [
      SessionBlock(
        session: session,
        isStaff: true,
        labels: labels,
        preparation: ({required isDue, required isExcused}) =>
            session == null || readiness == null || readiness.studentCount == 0
                ? null
                : ReadinessPanel(
                    readiness: readiness,
                    session: session,
                    labels: labels,
                    showsMarks: !hasBoth,
                    isDue: isDue,
                  ),
      ),
      WaitingCard(
        waiting: circles.waiting,
        canAssess: circles.canAssess,
        labels: labels,
        isStacked: isStacked,
      ),
      if (tiles case [final only])
        circlesCard(only, circles, labels, isTile: false)
      else if (tiles.isNotEmpty)
        HomeTiles(isStacked: isStacked, tiles: [
          for (final tile in tiles)
            circlesCard(tile, circles, labels, isTile: true),
        ]),
    ];
  }
}
