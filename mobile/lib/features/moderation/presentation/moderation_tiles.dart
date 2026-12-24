import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/features/moderation/application/warning_providers.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_labels.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_routes.dart';

/// Profile entries: the person's own warning while it counts, and the reports
/// for app staff. Takes no space when neither applies.
class ModerationTiles extends ConsumerWidget {
  const ModerationTiles({super.key, required this.isStaff});

  final bool isStaff;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final words =
        ModerationLabels(Directionality.of(context) == TextDirection.rtl);
    final hasWarning = ref.watch(myWarningsProvider
        .select((state) => state.pages.lastOrNull?.isNotEmpty ?? false));
    return Column(children: [
      if (hasWarning)
        _tile(context,
            key: const Key('profileWarningsEntry'),
            icon: Icons.warning_amber_outlined,
            label: words.warning,
            path: myWarningsPath),
      if (isStaff)
        _tile(context,
            key: const Key('profileReportsEntry'),
            icon: Icons.flag_outlined,
            label: words.reports,
            path: staffReportsPath),
    ]);
  }

  Widget _tile(
    BuildContext context, {
    required Key key,
    required IconData icon,
    required String label,
    required String path,
  }) =>
      ListTile(
        key: key,
        contentPadding: EdgeInsets.zero,
        leading: Icon(icon),
        title: Text(label),
        trailing: const Icon(Icons.arrow_forward_ios, size: 16),
        onTap: () => context.push(path),
      );
}
