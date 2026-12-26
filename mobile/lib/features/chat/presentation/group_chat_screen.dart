import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/auth/application/auth_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_discovery_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_discovery_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_body.dart';

/// Arabic-first RTL-aware group thread for one circle. Owns no chat state:
/// it projects the authoritative [GroupChatController] and renders
/// deterministic loading/empty/error/ready states (FR-038). The thread itself
/// is [GroupChatBody]; this page adds the bar, search and the way out.
class GroupChatScreen extends ConsumerStatefulWidget {
  const GroupChatScreen({
    super.key,
    required this.circleId,
    this.circleName,
    this.readOnly = false,
  });

  final String circleId;
  final String? circleName;
  final bool readOnly;

  @override
  ConsumerState<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends ConsumerState<GroupChatScreen> {
  ChatDiscoveryController get _discovery =>
      ref.read(chatDiscoveryControllerProvider(widget.circleId).notifier);

  Future<void> _showSearch() async {
    var query = '';
    await showDialog<void>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final rtl = Directionality.of(context) == TextDirection.rtl;
          return Consumer(builder: (context, ref, _) {
            final discovery =
                ref.watch(chatDiscoveryControllerProvider(widget.circleId));
            final chat =
                ref.watch(groupChatControllerProvider(widget.circleId));
            if (chat.status == GroupChatStatus.accessLost) {
              return AlertDialog(
                content: Text(GroupChatLabels(rtl).accessLost),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(rtl ? 'إغلاق' : 'Close'),
                  )
                ],
              );
            }
            return AlertDialog(
              title: Text(GroupChatLabels(rtl).search),
              content: SizedBox(
                width: 400,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      autofocus: true,
                      textDirection: Directionality.of(context),
                      decoration: InputDecoration(
                        labelText: rtl ? 'ابحث في الرسائل' : 'Search messages',
                      ),
                      onChanged: (text) {
                        setDialogState(() => query = text);
                        unawaited(_discovery.search(widget.circleId, text));
                      },
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: query.trim().runes.length < 2
                            ? Text(rtl
                                ? 'أدخل حرفين على الأقل'
                                : 'Enter at least 2 characters')
                            : discovery.searchStatus ==
                                    ChatDiscoveryStatus.loading
                                ? Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const CircularProgressIndicator(),
                                      const SizedBox(height: 8),
                                      Semantics(
                                        liveRegion: true,
                                        child: Text(rtl
                                            ? 'جارٍ البحث...'
                                            : 'Searching...'),
                                      ),
                                    ],
                                  )
                                : discovery.searchFailure != null
                                    ? Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          ChatDiscoveryErrorView(
                                              failure: discovery.searchFailure),
                                          TextButton(
                                            onPressed: () => unawaited(
                                                _discovery.search(
                                                    widget.circleId, query)),
                                            child: Text(rtl
                                                ? 'إعادة المحاولة'
                                                : 'Retry'),
                                          ),
                                        ],
                                      )
                                    : discovery.searchResults.isEmpty
                                        ? Text(rtl
                                            ? 'لا توجد نتائج'
                                            : 'No results')
                                        : ChatSearchResults(
                                            messages: discovery.searchResults),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(rtl ? 'إغلاق' : 'Close'),
                ),
              ],
            );
          });
        },
      ),
    );
    if (mounted) unawaited(_discovery.search(widget.circleId, ''));
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(groupChatControllerProvider(widget.circleId), (previous, next) {
      if (next.status == GroupChatStatus.accessLost &&
          previous?.status != GroupChatStatus.accessLost) {
        unawaited(_discovery.search(widget.circleId, ''));
      }
    });
    final state = ref.watch(groupChatControllerProvider(widget.circleId));
    final labels =
        GroupChatLabels(Directionality.of(context) == TextDirection.rtl);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.circleName ?? labels.title),
        actions: [
          Semantics(
            button: true,
            label: labels.search,
            child: IconButton(
              tooltip: labels.search,
              onPressed:
                  state.status == GroupChatStatus.ready ? _showSearch : null,
              icon: const Icon(Icons.search),
            ),
          ),
          IconButton(
            tooltip: ChatSafetyLabels(
                    Directionality.of(context) == TextDirection.rtl)
                .blockedList,
            onPressed: () =>
                unawaited(showChatBlockedList(context, onUnblocked: () {
              // Bring back the unblocked person's messages and pins.
              unawaited(ref
                  .read(groupChatControllerProvider(widget.circleId).notifier)
                  .open(widget.circleId));
              unawaited(_discovery.loadPinned(widget.circleId));
            })),
            icon: const Icon(Icons.block),
          ),
        ],
      ),
      body: GroupChatBody(
        // The thread holds its account's controllers, so it starts again when
        // the account becomes known after an offline start.
        key: ValueKey(
            ref.watch(authControllerProvider.select((auth) => auth.user?.id))),
        circleId: widget.circleId,
        readOnly: widget.readOnly,
        onExit: () => unawaited(Navigator.maybePop(context)),
      ),
    );
  }
}
