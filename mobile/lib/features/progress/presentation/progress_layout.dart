import 'dart:async';
import 'dart:math';
import 'dart:ui' show SemanticsRole;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsService;
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';

/// Widest readable line of progress content on a tablet.
const _maxContentWidth = 840.0;

/// Progress screen frame: a compact header and optional tabs that stay in
/// place above one scrolling content area.
class ProgressScaffold extends StatelessWidget {
  const ProgressScaffold({
    super.key,
    required this.title,
    required this.slivers,
    this.subtitle,
    this.tabs,
    this.scrollController,
  });

  final String title;

  /// Whose progress this is. Defaults to the app's name.
  final String? subtitle;
  final Widget? tabs;
  final ScrollController? scrollController;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        centerTitle: false,
        toolbarHeight: 64,
        titleSpacing: 0,
        leading: IconButton(
          key: const Key('progressBack'),
          tooltip: _backLabel(context),
          onPressed: () => _goBack(context),
          icon: const Icon(Icons.arrow_back),
        ),
        title: _ProgressTitle(title: title, subtitle: subtitle),
      ),
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (tabs case final tabs?) tabs,
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) => CustomScrollView(
                  key: const Key('progressContent'),
                  controller: scrollController,
                  slivers: [
                    SliverPadding(
                      padding: EdgeInsets.symmetric(
                        horizontal: max(
                            16, (constraints.maxWidth - _maxContentWidth) / 2),
                        vertical: 12,
                      ),
                      sliver: SliverMainAxisGroup(slivers: slivers),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressTitle extends StatelessWidget {
  const _ProgressTitle({required this.title, this.subtitle});

  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Row(
      children: [
        const ExcludeSemantics(child: HalaqatyLogo(size: 32)),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontSize: 18,
                  height: 1.3,
                  color: scheme.brightness == Brightness.light
                      ? scheme.primary
                      : scheme.onSurface,
                ),
              ),
              Text(
                subtitle ?? (rtl ? 'حِلْقَتي' : 'Halaqaty'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(height: 1.3, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

String _backLabel(BuildContext context) =>
    Directionality.of(context) == TextDirection.rtl ? 'رجوع' : 'Back';

void _goBack(BuildContext context) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
  } else if (context.canPop()) {
    context.pop();
  } else {
    context.go('/home');
  }
}

/// Tab row that fills the width when its labels fit and scrolls when they do
/// not. Tabs change by tap only: swiping would mean opposite directions in
/// Arabic and English.
class ProgressTabBar<T extends Enum> extends StatelessWidget {
  const ProgressTabBar({
    super.key,
    required this.labels,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> labels;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(
          bottom:
              BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Semantics(
              role: SemanticsRole.tabBar,
              explicitChildNodes: true,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceAround,
                children: [
                  for (final MapEntry(key: tab, value: label) in labels.entries)
                    _ProgressTabButton(
                      key: Key('progressTab-${tab.name}'),
                      label: label,
                      isSelected: tab == selected,
                      onTap: () => onSelected(tab),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ProgressTabButton extends StatelessWidget {
  const _ProgressTabButton({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = scheme.brightness == Brightness.dark;
    final radius = BorderRadius.circular(isDark ? 24 : 0);
    final selectedColor = isDark ? scheme.onPrimary : scheme.primary;
    return Semantics(
      role: SemanticsRole.tab,
      selected: isSelected,
      container: true,
      child: InkWell(
        onTap: () {
          Scrollable.ensureVisible(context, alignment: 0.5);
          onTap();
        },
        borderRadius: radius,
        child: Container(
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected && isDark ? scheme.primary : null,
            borderRadius: isDark ? radius : null,
            border: isDark
                ? null
                : Border(
                    bottom: BorderSide(
                      width: 3,
                      color: isSelected
                          ? scheme.primary
                          : scheme.primary.withValues(alpha: 0),
                    ),
                  ),
          ),
          child: Center(
            widthFactor: 1,
            heightFactor: 1,
            child: Text(
              label,
              style: theme.textTheme.labelLarge?.copyWith(
                color: isSelected ? selectedColor : scheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// One choice out of a few, side by side, or in [largeTextColumns] at large
/// text sizes.
class ProgressSegments<T extends Enum> extends StatelessWidget {
  const ProgressSegments({
    super.key,
    required this.name,
    required this.keyPrefix,
    required this.labels,
    required this.selected,
    required this.onSelected,
    this.largeTextColumns = 1,
  });

  /// Names the group for screen readers.
  final String name;
  final String keyPrefix;
  final Map<T, String> labels;
  final T selected;
  final ValueChanged<T> onSelected;
  final int largeTextColumns;

  @override
  Widget build(BuildContext context) {
    final columns = usesLargeText(context) ? largeTextColumns : labels.length;
    final buttons = [
      for (final MapEntry(key: value, value: label) in labels.entries)
        _button(context, value, label),
    ];
    return Semantics(
      container: true,
      explicitChildNodes: true,
      label: name,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 8,
        children: [
          for (var start = 0; start < buttons.length; start += columns)
            Row(
              spacing: 8,
              children: [
                for (final button in buttons.skip(start).take(columns))
                  Expanded(child: button),
              ],
            ),
        ],
      ),
    );
  }

  Widget _button(BuildContext context, T value, String label) {
    final scheme = Theme.of(context).colorScheme;
    final isSelected = value == selected;
    // Merged, so the selected state is spoken with the button's name.
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        selected: isSelected,
        child: OutlinedButton(
          key: Key('$keyPrefix-${value.name}'),
          onPressed: () => onSelected(value),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            backgroundColor: isSelected ? scheme.primary : null,
            foregroundColor: isSelected ? scheme.onPrimary : scheme.onSurface,
          ),
          child: Text(label, textAlign: TextAlign.center),
        ),
      ),
    );
  }
}

/// Shows a section's first load, its failure, or its content, and tells screen
/// readers when the first load ends. Give each section its own [key], so one
/// section's load is not mistaken for another's.
class ProgressLoadSliver<T> extends StatefulWidget {
  const ProgressLoadSliver({
    required super.key,
    required this.state,
    required this.labels,
    required this.onRetry,
    required this.builder,
    this.unavailableTitle,
  });

  final ProgressLoadState<T> state;
  final ProgressLabels labels;
  final VoidCallback onRetry;

  /// Replaces the general "not available" title.
  final String? unavailableTitle;

  /// Builds a sliver from at least one loaded page.
  final Widget Function(List<T> pages) builder;

  @override
  State<ProgressLoadSliver<T>> createState() => _ProgressLoadSliverState<T>();
}

class _ProgressLoadSliverState<T> extends State<ProgressLoadSliver<T>> {
  @override
  void didUpdateWidget(ProgressLoadSliver<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    final hasJustLoaded =
        oldWidget.state.pages.isEmpty && widget.state.pages.isNotEmpty;
    if (!hasJustLoaded) return;
    // A failure needs no announcement here: its message is a live region.
    unawaited(SemanticsService.sendAnnouncement(
      View.of(context),
      widget.labels.text('اكتمل التحميل', 'Loaded'),
      Directionality.of(context),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    if (state.pages.isNotEmpty) return widget.builder(state.pages);
    if (state.failure case final failure?) {
      return SliverToBoxAdapter(child: _failure(context, failure));
    }
    return const SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 48),
        child: HalaqatyLoading(),
      ),
    );
  }

  Widget _failure(BuildContext context, ProgressFailure failure) {
    final labels = widget.labels;
    if (failure == ProgressFailure.unavailable) {
      return ProgressUnavailable(
          labels: labels, title: widget.unavailableTitle);
    }
    final isOffline = failure == ProgressFailure.network;
    return ProgressMessage(
      title: isOffline
          ? labels.text('لا يوجد اتصال', 'No connection')
          : labels.text('تعذر تحميل البيانات', 'Could not load data'),
      hint: switch (failure) {
        ProgressFailure.network => labels.text(
            'تحقق من الاتصال وحاول مرة أخرى.',
            'Check your connection and try again.'),
        ProgressFailure.rateLimited => labels.tooManyRequests,
        _ => labels.text(
            'حدث خطأ. حاول مرة أخرى.', 'Something went wrong. Try again.'),
      },
      action: FilledButton(
        key: const Key('progressRetry'),
        onPressed: widget.onRetry,
        child: Text(labels.text('إعادة المحاولة', 'Retry')),
      ),
    );
  }
}

/// Says that the content below may be older than a change just made.
class ProgressRefreshFailed extends StatelessWidget {
  const ProgressRefreshFailed({
    super.key,
    required this.message,
    required this.labels,
    required this.onRetry,
  });

  final String message;
  final ProgressLabels labels;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Row(
          children: [
            Expanded(child: ProgressNote(message)),
            TextButton(
              key: const Key('progressRefresh'),
              onPressed: onRetry,
              child: Text(labels.text('إعادة المحاولة', 'Retry')),
            ),
          ],
        ),
      );
}

/// Stands in for data the reader may not see, without saying what it was.
class ProgressUnavailable extends StatelessWidget {
  const ProgressUnavailable({super.key, required this.labels, this.title});

  final ProgressLabels labels;

  /// Replaces the general title.
  final String? title;

  @override
  Widget build(BuildContext context) => ProgressMessage(
        title: title ??
            labels.text('هذه البيانات غير متاحة', 'This is not available'),
        hint: labels.text('قد لا تكون متاحة لك الآن.',
            'It may no longer be available to you.'),
        action: const ProgressBackButton(),
      );
}

/// Back, for a screen that has nothing more to offer.
class ProgressBackButton extends StatelessWidget {
  const ProgressBackButton({super.key});

  @override
  Widget build(BuildContext context) => FilledButton(
        key: const Key('progressLeave'),
        onPressed: () => _goBack(context),
        child: Text(_backLabel(context)),
      );
}

/// Explains why a section has nothing to show, with what to do next.
class ProgressMessage extends StatelessWidget {
  const ProgressMessage({
    super.key,
    required this.title,
    required this.hint,
    this.action,
  });

  final String title;
  final String hint;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Semantics(
        liveRegion: true,
        child: Column(children: [
          EmptyStateCard(title: title, hint: hint),
          if (action case final action?) action,
        ]),
      );
}

/// Lazily built rows that load the next page when the reader nears the end.
/// A failed page keeps the rows and offers Retry below them.
class ProgressPagedList extends StatelessWidget {
  const ProgressPagedList({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.state,
    required this.onLoadMore,
    required this.labels,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final ProgressLoadState<Object> state;
  final VoidCallback onLoadMore;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => SliverList.builder(
        itemCount: itemCount + (state.hasMore ? 1 : 0),
        itemBuilder: (context, index) {
          if (index < itemCount) return itemBuilder(context, index);
          if (state.failure != null) return _retry(context);
          return _NextPage(
              key: ValueKey(state.nextCursor), onShown: onLoadMore);
        },
      );

  Widget _retry(BuildContext context) => Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            children: [
              Text(
                labels.text(
                    'تعذر تحميل بقية السجلات.', 'Could not load more records.'),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                key: const Key('progressPageRetry'),
                onPressed: onLoadMore,
                child: Text(labels.text('إعادة المحاولة', 'Retry')),
              ),
            ],
          ),
        ),
      );
}

/// Asks for the next page once the list builds it, just before it is visible.
class _NextPage extends StatefulWidget {
  const _NextPage({super.key, required this.onShown});

  final VoidCallback onShown;

  @override
  State<_NextPage> createState() => _NextPageState();
}

class _NextPageState extends State<_NextPage> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShown();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: CircularProgressIndicator(
          semanticsLabel: rtl ? 'جارٍ التحميل' : 'Loading',
        ),
      ),
    );
  }
}

/// Outlined card in light mode, filled in dark mode.
class ProgressCard extends StatelessWidget {
  const ProgressCard({
    super.key,
    required this.child,
    this.onTap,
    this.margin = const EdgeInsets.only(bottom: 12),
  });

  final Widget child;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final content = Padding(padding: const EdgeInsets.all(14), child: child);
    return Card(
      margin: margin,
      elevation: 0,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: scheme.brightness == Brightness.light
            ? BorderSide(color: scheme.outlineVariant)
            : BorderSide.none,
      ),
      child: onTap == null ? content : InkWell(onTap: onTap, child: content),
    );
  }
}

/// Square icon tile that leads a progress row. Hidden at large text sizes,
/// where the row needs the width.
class ProgressRowIcon extends StatelessWidget {
  const ProgressRowIcon(this.icon, {super.key}) : name = null;

  /// Shows the first letter of [name] instead of an icon.
  const ProgressRowIcon.initial(this.name, {super.key}) : icon = null;

  final IconData? icon;
  final String? name;

  @override
  Widget build(BuildContext context) {
    if (usesLargeText(context)) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: 40,
      height: 40,
      margin: const EdgeInsetsDirectional.only(end: 12),
      decoration: BoxDecoration(
        color: scheme.softFill,
        borderRadius: BorderRadius.circular(12),
      ),
      alignment: Alignment.center,
      child: switch (name) {
        null => Icon(icon, color: scheme.primary),
        final name => ExcludeSemantics(
            child: Text(
              name.characters.firstOrNull ?? '',
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: scheme.primary),
            ),
          ),
      },
    );
  }
}

/// Status shown as an icon with its name, never by color alone.
class ProgressStatusChip extends StatelessWidget {
  const ProgressStatusChip({
    super.key,
    required this.icon,
    required this.label,
    this.isWaiting = false,
  });

  final IconData icon;
  final String label;

  /// Uses the gold fill of something that still needs a decision.
  final bool isWaiting;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final foreground =
        isWaiting ? scheme.onSecondaryContainer : scheme.onSurface;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: isWaiting ? scheme.secondaryContainer : scheme.softFill,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, applyTextScaling: true, color: foreground),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label,
                style:
                    theme.textTheme.labelMedium?.copyWith(color: foreground)),
          ),
        ],
      ),
    );
  }
}

/// Coverage bar. The percent is always written beside it, so screen readers
/// skip the bar.
class CoverageBar extends StatelessWidget {
  const CoverageBar({super.key, required this.percent});

  final double percent;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
        child: LinearProgressIndicator(
          value: percent / 100,
          minHeight: 8,
          borderRadius: BorderRadius.circular(8),
          backgroundColor: Theme.of(context).colorScheme.softFill,
        ),
      );
}

/// Secondary line of a progress card.
class ProgressNote extends StatelessWidget {
  const ProgressNote(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.bodySmall
          ?.copyWith(fontSize: 13, color: theme.colorScheme.onSurfaceVariant),
    );
  }
}

/// Text scale from which progress rows and tiles use a single column, the same
/// threshold Home uses.
bool usesLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(1) >= 1.5;
