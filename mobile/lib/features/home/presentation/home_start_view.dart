import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/home/domain/home_models.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_card.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_labels.dart';
import 'package:halaqaty_mobile/features/home/presentation/home_links.dart';
import 'package:halaqaty_mobile/features/home/presentation/learning_cards.dart';

/// Home without an active circle: what waits, three ways to begin, and the
/// journey (FR-020).
class HomeStartView extends StatelessWidget {
  const HomeStartView({super.key, required this.start, required this.labels});

  final HomeStart start;
  final HomeLabels labels;

  @override
  Widget build(BuildContext context) {
    final text = labels.text;
    final (:invitations, :joinRequests, :juz) = start;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: homeGap,
      children: [
        if (invitations > 0)
          Encouragement(
            key: const Key('homeInvitations'),
            icon: Icons.mail_outline,
            says: text(
                'لديك ${labels.count(HomeCount.invitation, invitations)}',
                'You have ${labels.count(HomeCount.invitation, invitations)}'),
            onTap: () => openInvitations(context),
          ),
        if (joinRequests > 0)
          Encouragement(
            key: const Key('homeOwnJoinRequests'),
            icon: Icons.hourglass_empty,
            says: text(
                '${labels.count(HomeCount.joinRequest, joinRequests)} بانتظار الرد',
                '${labels.count(HomeCount.joinRequest, joinRequests)} waiting for an answer'),
            onTap: () => openMyCircles(context),
          ),
        _option(
          context,
          key: const Key('homeDiscover'),
          symbol: Icons.search,
          title: text('اكتشاف حلقة', 'Discover a circle'),
          hint: text('ابحث في الحلقات العامة', 'Search public circles'),
          onTap: () => openDiscovery(context),
        ),
        _option(
          context,
          key: const Key('homeInviteLink'),
          symbol: Icons.link,
          title: text('لديّ رابط دعوة', 'I have an invite link'),
          hint: text(
              'افتح الرابط أو اكتب الرمز', 'Open the link or type the code'),
          onTap: () => openInviteLink(context),
        ),
        _option(
          context,
          key: const Key('homeCreateCircle'),
          symbol: Icons.add,
          title: text('إنشاء حلقة', 'Create a circle'),
          hint: text('إن كنت معلمًا', 'If you teach'),
          onTap: () => openCircleCreation(context),
        ),
        JourneyCard(juz: juz, labels: labels),
      ],
    );
  }

  static Widget _option(
    BuildContext context, {
    required Key key,
    required IconData symbol,
    required String title,
    required String hint,
    required VoidCallback onTap,
  }) =>
      HomeCard(
        key: key,
        symbol: symbol,
        says: title,
        onTap: onTap,
        child: Text(
          hint,
          style: Theme.of(context)
              .textTheme
              .homeNote
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
      );
}
