import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/core/server_value.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/application/group_chat_controller.dart';
import 'package:halaqaty_mobile/features/chat/presentation/chat_safety_widgets.dart';
import 'package:halaqaty_mobile/features/chat/presentation/group_chat_body.dart';
import 'package:halaqaty_mobile/features/circles/data/circle_api_client.dart';
import 'package:halaqaty_mobile/features/sessions/application/session_room_controller.dart';
import 'package:halaqaty_mobile/features/sessions/domain/session_models.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/room_stage.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room/turn_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/room_dialog.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// What fills the room between its header and its bar (F-020 plan item 4).
enum RoomView { turn, people, chat }

/// The view on screen, and whether chat has been shown once: from then on the
/// chat stays built, so a draft or a recording survives a change of view.
typedef RoomViews = ({RoomView view, bool chatShown});

/// Switches the room between its views.
class RoomViewController extends StateNotifier<RoomViews> {
  /// Starts on the turn view.
  RoomViewController() : super((view: RoomView.turn, chatShown: false));

  /// Shows [view]; showing the one on screen again returns to the turn.
  void toggle(RoomView view) => show(state.view == view ? RoomView.turn : view);

  /// Shows [view].
  void show(RoomView view) =>
      state = (view: view, chatShown: state.chatShown || view == RoomView.chat);
}

/// The views of one session's room.
final roomViewProvider = StateNotifierProvider.autoDispose
    .family<RoomViewController, RoomViews, String>(
        (_, __) => RoomViewController());

/// Back inside the room (FR-004): an open menu is a route and closes first;
/// then chat or people return to the turn. Returns whether Back was used here,
/// so that only then does the leave question come.
bool roomBackClosesView(WidgetRef ref, String sessionId) {
  if (ref.read(roomViewProvider(sessionId)).view == RoomView.turn) {
    return false;
  }
  ref.read(roomViewProvider(sessionId).notifier).show(RoomView.turn);
  return true;
}

/// Keeps the circle chat open while the room is, so the chat button can show
/// a new message, and tells the chat when it is on screen (plan item 7).
class RoomChatLink extends ConsumerStatefulWidget {
  /// Links [sessionId]'s room to the chat of [circleId].
  const RoomChatLink({
    super.key,
    required this.sessionId,
    required this.circleId,
    required this.child,
  });

  final String sessionId;
  final String circleId;
  final Widget child;

  @override
  ConsumerState<RoomChatLink> createState() => _RoomChatLinkState();
}

class _RoomChatLinkState extends ConsumerState<RoomChatLink> {
  late final GroupChatController _chat;

  /// A chat page under the room had the chat open already; it gets it back.
  late final bool _pageHadChat;

  @override
  void initState() {
    super.initState();
    _chat = ref.read(groupChatControllerProvider(widget.circleId).notifier);
    _pageHadChat =
        ref.read(groupChatControllerProvider(widget.circleId)).status !=
            GroupChatStatus.idle;
    final view = ref.read(roomViewProvider(widget.sessionId)).view;
    _chat.setVisible(view == RoomView.chat);
    unawaited(_chat.open(widget.circleId));
  }

  @override
  void dispose() {
    // Nothing the person never saw counts as read when the room closes.
    _chat.setVisible(true, readHeld: false);
    unawaited(_pageHadChat ? _chat.open(widget.circleId) : _chat.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Watching keeps the chat alive for the room's whole stay.
    ref.watch(groupChatControllerProvider(widget.circleId)
        .select((chat) => chat.status));
    ref.listen(roomViewProvider(widget.sessionId).select((v) => v.view),
        (_, view) => _chat.setVisible(view == RoomView.chat));
    return widget.child;
  }
}

/// The fixed bar (FR-015): microphone, then hand or More, chat, and people.
/// It sits in the Scaffold's bottom slot and rises with the keyboard.
class RoomBar extends ConsumerWidget {
  /// The bar of [sessionId]'s room. [circleId] is null when chat cannot open.
  const RoomBar({
    super.key,
    required this.sessionId,
    required this.circleId,
    required this.chatAvailable,
  });

  final String sessionId;
  final String? circleId;
  final bool chatAvailable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final media = MediaQuery.of(context);
    final room = ref.watch(sessionRoomControllerProvider(sessionId));
    final controller =
        ref.read(sessionRoomControllerProvider(sessionId).notifier);
    final view = ref.watch(roomViewProvider(sessionId)).view;
    final views = ref.read(roomViewProvider(sessionId).notifier);
    final circleId = this.circleId;
    final hasUnseen = circleId != null &&
        ref.watch(groupChatControllerProvider(circleId)
            .select((chat) => chat.hasUnseen));
    final live =
        room.status == SessionRoomStatus.connected && !room.isDeparting;
    final scheme = Theme.of(context).colorScheme;
    final compact = media.textScaler.scale(14) > 18;
    final typing = media.viewInsets.bottom > 0;
    final raisedHands = room.participants
        .where((p) => p.isCurrentlyPresent && p.isHandRaised)
        .length;
    final handRaised = room.participants
        .any((p) => p.userId == room.currentUserId && p.isHandRaised);

    final people = _BarButton(
      key: const Key('sessionRoomPeople'),
      icon: Icons.people_outline,
      label: SessionUiLabels.people(rtl),
      compact: compact,
      selected: view == RoomView.people,
      count: room.isModerator ? raisedHands : 0,
      countLabel: SessionUiLabels.handsRaised(raisedHands, rtl),
      onPressed: () => views.toggle(RoomView.people),
    );
    final chat = _BarButton(
      key: const Key('sessionRoomChat'),
      icon: Icons.chat_bubble_outline,
      label: SessionUiLabels.chat(rtl),
      compact: compact,
      selected: view == RoomView.chat,
      dot: hasUnseen && view != RoomView.chat,
      dotLabel: SessionUiLabels.newMessages(rtl),
      onPressed: circleId != null && chatAvailable
          ? () => views.toggle(RoomView.chat)
          : null,
    );
    final own = room.isModerator
        ? _MoreMenu(
            compact: compact,
            handRaised: handRaised,
            isLocked: room.isLocked,
            live: live,
            onHand: handRaised ? controller.lowerHand : controller.raiseHand,
            onMuteAll: controller.muteAll,
            onToggleLock: () => controller.setLock(!room.isLocked),
          )
        : _BarButton(
            key: const Key('sessionRoomHand'),
            icon: handRaised
                ? Icons.do_not_touch_outlined
                : Icons.pan_tool_outlined,
            label: handRaised
                ? (rtl ? SessionUiLabels.lowerHand : 'Lower hand')
                : (rtl ? SessionUiLabels.raiseHand : 'Raise hand'),
            compact: compact,
            selected: handRaised,
            onPressed: live
                ? (handRaised ? controller.lowerHand : controller.raiseHand)
                : null,
          );

    // Large text while typing, or on a phone held sideways: one row, so the
    // view keeps its room.
    final wide = media.size.width >= 480;
    final oneRow = compact && (typing || (wide && media.size.height < 480));
    final microphone = SessionRoomMicrophone(
      sessionId: sessionId,
      iconOnly: oneRow && !wide,
      stacked: !compact,
      showsNotice: false,
    );
    // A teacher looks at people first; a student at the hand.
    final others = room.isModerator ? [people, chat, own] : [own, chat, people];
    return Material(
      key: const Key('sessionRoomBar'),
      color: scheme.surface,
      child: Padding(
        padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // With the keyboard up the line would push the bar off screen;
              // the button and the screen reader still say it.
              if (room.isAudioLive && room.isMicrophoneOn && !typing)
                _OpenMicrophoneLine(
                    text: room.status == SessionRoomStatus.connected
                        ? (compact
                            ? SessionUiLabels.everyoneHearsShort(rtl)
                            : SessionUiLabels.everyoneHears(rtl))
                        : SessionUiLabels.microphoneIsOn(rtl)),
              Padding(
                padding: const EdgeInsets.all(8),
                child: Semantics(
                  container: true,
                  explicitChildNodes: true,
                  label: rtl ? 'أدوات الحلقة' : 'Circle controls',
                  child: switch ((compact, oneRow)) {
                    // Large text: the microphone keeps its words on a row of
                    // its own, and the rest show as named icons (sample).
                    (true, false) => Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          microphone,
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceAround,
                            children: others,
                          ),
                        ],
                      ),
                    (true, true) => Row(
                        children: [
                          Expanded(child: microphone),
                          const SizedBox(width: 4),
                          ...others,
                        ],
                      ),
                    (false, _) => Row(
                        children: [
                          Expanded(flex: 27, child: microphone),
                          for (final other in others) ...[
                            const SizedBox(width: 4),
                            Expanded(flex: 20, child: other),
                          ],
                        ],
                      ),
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Says across the bar, in every view, that the microphone is open.
class _OpenMicrophoneLine extends StatelessWidget {
  const _OpenMicrophoneLine({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.circle, size: 10, color: primary),
          const SizedBox(width: 8),
          Flexible(
            child: Text(text,
                key: const Key('sessionRoomMicrophoneHeard'),
                style: theme.textTheme.labelLarge
                    ?.copyWith(fontSize: 13, color: primary)),
          ),
        ],
      ),
    );
  }
}

class _BarButton extends StatelessWidget {
  const _BarButton({
    super.key,
    required this.icon,
    required this.label,
    required this.compact,
    required this.onPressed,
    this.selected = false,
    this.count = 0,
    this.countLabel,
    this.dot = false,
    this.dotLabel,
    this.inMenu = false,
  });

  final IconData icon;
  final String label;
  final bool compact;
  final VoidCallback? onPressed;
  final bool selected;
  final int count;
  final String? countLabel;
  final bool dot;
  final String? dotLabel;

  /// Drawn inside a menu button, which takes the tap and names itself.
  final bool inMenu;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final color = onPressed == null
        ? scheme.onSurface.withValues(alpha: 0.38)
        : selected
            ? scheme.onSoftFill
            : scheme.onSurface;
    Widget glyph = Icon(icon, color: color);
    if (count > 0 || dot) {
      glyph = Badge(
        isLabelVisible: true,
        // The icon under it does not grow with the text.
        label:
            count > 0 ? Text('$count', textScaler: TextScaler.noScaling) : null,
        smallSize: 10,
        child: glyph,
      );
    }
    final semantics = [
      label,
      if (count > 0 && countLabel != null) countLabel!,
      if (dot && dotLabel != null) dotLabel!,
    ].join(', ');
    final content = Container(
      constraints: BoxConstraints(minWidth: 56, minHeight: compact ? 48 : 64),
      decoration: BoxDecoration(
        color: selected ? scheme.softFill : null,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            glyph,
            // With large text the words stay with the microphone and the
            // rest keep their names for the screen reader.
            if (!compact) ...[
              const SizedBox(height: 2),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    maxLines: 1,
                    style: TextStyle(fontSize: 12, height: 1.35, color: color)),
              ),
            ],
          ],
        ),
      ),
    );
    if (inMenu) return ExcludeSemantics(child: content);
    return Semantics(
      button: true,
      selected: selected,
      enabled: onPressed != null,
      label: semantics,
      onTap: onPressed,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: InkWell(
            onTap: onPressed,
            borderRadius: BorderRadius.circular(16),
            child: content),
      ),
    );
  }
}

/// A teacher's own actions: hand, mute everyone, and lock (story 4, item 4).
class _MoreMenu extends StatelessWidget {
  const _MoreMenu({
    required this.compact,
    required this.handRaised,
    required this.isLocked,
    required this.live,
    required this.onHand,
    required this.onMuteAll,
    required this.onToggleLock,
  });

  final bool compact;
  final bool handRaised;
  final bool isLocked;
  final bool live;
  final VoidCallback onHand;
  final VoidCallback onMuteAll;
  final VoidCallback onToggleLock;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final label = SessionUiLabels.more(rtl);
    return PopupMenuButton<VoidCallback>(
      key: const Key('sessionRoomMore'),
      tooltip: label,
      enabled: live,
      onSelected: (action) => action(),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: onHand,
          child: _MenuItem(
              icon: Icons.pan_tool_outlined,
              text: handRaised
                  ? (rtl ? 'إنزال يدي' : 'Lower my hand')
                  : (rtl ? 'رفع يدي' : 'Raise my hand')),
        ),
        PopupMenuItem(
          value: onMuteAll,
          child: _MenuItem(
              icon: Icons.mic_off_outlined,
              text: rtl ? 'كتم الجميع' : 'Mute everyone'),
        ),
        PopupMenuItem(
          value: onToggleLock,
          child: _MenuItem(
            icon: isLocked ? Icons.lock_open_outlined : Icons.lock_outline,
            text: isLocked
                ? (rtl ? 'إلغاء قفل الجلسة' : 'Unlock the session')
                : (rtl ? 'قفل الجلسة' : 'Lock the session'),
            detail: isLocked
                ? (rtl
                    ? 'يستطيع آخرون الدخول من جديد'
                    : 'Others can join again')
                : (rtl ? 'لا يدخل أحد جديد' : 'Nobody new can join'),
          ),
        ),
      ],
      child: _BarButton(
        icon: Icons.more_horiz,
        label: label,
        compact: compact,
        inMenu: true,
        onPressed: live ? () {} : null,
      ),
    );
  }
}

class _MenuItem extends StatelessWidget {
  const _MenuItem({required this.icon, required this.text, this.detail});

  final IconData icon;
  final String text;
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(text),
              if (detail case final detail?)
                Text(detail,
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ],
    );
  }
}

/// The top line of chat and people: their title, who is reciting, and one tap
/// back to the turn (study, "These buttons show in the recitation view only").
class RoomViewStrip extends ConsumerWidget {
  /// The strip for [title] in [sessionId]'s room.
  const RoomViewStrip(
      {super.key, required this.sessionId, required this.title});

  final String sessionId;
  final String title;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final queue = ref.watch(sessionRoomControllerProvider(sessionId)
        .select((room) => room.queueState?.queue));
    final current = currentTurn(queue);
    final turnLine = current == null
        ? null
        : current.status == 'reciting'
            ? SessionUiLabels.recitingNow(
                nameOrDeletedUser(current.studentName, rtl: rtl), rtl)
            : SessionUiLabels.upNow(
                nameOrDeletedUser(current.studentName, rtl: rtl), rtl);
    return Material(
      color: scheme.stage,
      child: Row(
        children: [
          IconButton(
            key: const Key('roomBackToTurn'),
            tooltip: rtl ? 'العودة إلى الدور' : 'Back to the recitation',
            color: scheme.onStage,
            onPressed: () => ref
                .read(roomViewProvider(sessionId).notifier)
                .show(RoomView.turn),
            icon: const BackButtonIcon(),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: theme.textTheme.titleSmall
                          ?.copyWith(color: scheme.onStage)),
                  if (turnLine != null)
                    Text(turnLine,
                        style: theme.textTheme.bodySmall
                            ?.copyWith(color: scheme.onStage)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The chat view: the circle thread under the strip, with the room's bar
/// below it. The room owns the chat, so this body neither opens nor closes it.
class RoomChatView extends StatelessWidget {
  /// The chat of [circleId] in [sessionId]'s room.
  const RoomChatView(
      {super.key, required this.sessionId, required this.circleId});

  final String sessionId;
  final String circleId;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // While typing, or on a short screen with large text, the messages and
    // the composer need the space more; the bar's chat button and Back still
    // return to the turn.
    final typing = MediaQuery.viewInsetsOf(context).bottom > 0;
    return Consumer(
      builder: (context, ref, _) => LayoutBuilder(
        builder: (context, constraints) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!typing && constraints.maxHeight >= _roomForStrip)
              RoomViewStrip(
                  sessionId: sessionId,
                  title: rtl ? 'محادثة الحلقة' : 'Circle chat'),
            Expanded(
              child: GroupChatBody(
                circleId: circleId,
                ownsChat: false,
                attachWhileTyping: false,
                onExit: () => ref
                    .read(roomViewProvider(sessionId).notifier)
                    .show(RoomView.turn),
              ),
            ),
            const RoomBarLine(),
          ],
        ),
      ),
    );
  }

  /// Below this height the strip would squeeze out the composer.
  static const _roomForStrip = 360.0;
}

/// The people view: who is present, raised hands, and a teacher's actions
/// for each person (story 4).
class RoomPeopleView extends ConsumerWidget {
  /// The people in [sessionId]'s room.
  const RoomPeopleView({super.key, required this.sessionId});

  final String sessionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final state = ref.watch(sessionRoomControllerProvider(sessionId));
    final controller =
        ref.read(sessionRoomControllerProvider(sessionId).notifier);
    final present = state.participants.where((p) => p.isCurrentlyPresent);
    // The strip scrolls with the list, so a short screen with large text
    // still shows everyone.
    final list = ListView(
      children: [
        RoomViewStrip(
          sessionId: sessionId,
          title: SessionUiLabels.peopleTitle(present.length, rtl),
        ),
        if (present.isEmpty)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(rtl
                ? SessionUiLabels.noParticipants
                : 'No participants are present yet'),
          ),
        for (final participant in present)
          // A row without an identity is an erased person: never acted on.
          if (participant
              case SessionParticipant(
                userId: final userId?,
                displayName: final storedName?
              ))
            if (localizedPersonName(storedName,
                    rtl: Directionality.of(context) == TextDirection.rtl)
                case final name)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _PersonRow(
                  participant: participant,
                  userId: userId,
                  name: name,
                  isSelf: userId == state.currentUserId,
                  isModerator: state.isModerator,
                  enabled: state.status == SessionRoomStatus.connected,
                  wasAsked: state.askedToSpeakUserIds.contains(userId),
                  onMute: () => controller.muteParticipant(userId),
                  onAskToSpeak: () => controller.askToSpeak(userId),
                  onRemove: () => _confirmRemove(context, name,
                      () => controller.removeParticipant(userId)),
                  onSafety: (action) => unawaited(runChatSafetyAction(
                      context, ref, action,
                      personId: userId, personName: name)),
                ),
              ),
      ],
    );
    return Column(
      children: [Expanded(child: list), const RoomBarLine()],
    );
  }

  Future<void> _confirmRemove(
      BuildContext context, String name, VoidCallback remove) async {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(
            rtl ? 'إزالة $name من الجلسة؟' : 'Remove $name from the session?'),
        content: Text(rtl
            ? 'ينتهي حضور هذا المشارك في الجلسة ويتوقف الصوت عنه.'
            : 'They leave the session and stop hearing it.'),
        actions: [
          TextButton(
            style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(rtl ? SessionUiLabels.cancel : 'Cancel'),
          ),
          FilledButton(
            key: const Key('confirmRemoveParticipant'),
            style: FilledButton.styleFrom(
              minimumSize: const Size(48, 48),
              backgroundColor: Theme.of(dialog).colorScheme.error,
              foregroundColor: Theme.of(dialog).colorScheme.onError,
            ),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(rtl ? SessionUiLabels.removeParticipant : 'Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) remove();
  }
}

class _PersonRow extends ConsumerWidget {
  const _PersonRow({
    required this.participant,
    required this.userId,
    required this.name,
    required this.isSelf,
    required this.isModerator,
    required this.enabled,
    required this.wasAsked,
    required this.onMute,
    required this.onAskToSpeak,
    required this.onRemove,
    required this.onSafety,
  });

  final SessionParticipant participant;
  final String userId;
  final String name;
  final bool isSelf;
  final bool isModerator;
  final bool enabled;
  final bool wasAsked;
  final VoidCallback onMute;
  final VoidCallback onAskToSpeak;
  final VoidCallback onRemove;

  /// Reports or blocks this person (T104, OQ-075).
  final ValueChanged<ChatMessageAction> onSafety;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final safety = ChatSafetyLabels(rtl);
    final hand = participant.isHandRaised
        ? Icon(Icons.pan_tool,
            size: 20, color: Theme.of(context).colorScheme.primary)
        : null;
    final role = switch (participant.role) {
      CircleRole.teacher => rtl ? SessionUiLabels.roleTeacher : 'Teacher',
      CircleRole.supervisor =>
        rtl ? SessionUiLabels.roleSupervisor : 'Supervisor',
      CircleRole.student => rtl ? SessionUiLabels.roleStudent : 'Student',
      CircleRole.unknown => unknownValueLabel(rtl),
    };
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      horizontalTitleGap: 12,
      minLeadingWidth: 28,
      shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      leading: ExcludeSemantics(
        child: CircleAvatar(
          radius: 14,
          backgroundColor: scheme.softFill,
          child: Text(name.trim().characters.firstOrNull ?? '?',
              textScaler: TextScaler.noScaling,
              style: theme.textTheme.labelLarge
                  ?.copyWith(height: 1.2, color: scheme.onSurface)),
        ),
      ),
      title: Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text(name, style: theme.textTheme.bodyLarge?.copyWith(fontSize: 15)),
          if (isSelf) const YouPill(),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(participant.isHandRaised
              ? '$role · ${rtl ? SessionUiLabels.handRaised : 'Hand raised'}'
              : role),
          if (wasAsked)
            Semantics(
              liveRegion: true,
              child: Text(rtl ? SessionUiLabels.requestSent : 'Request sent'),
            ),
        ],
      ),
      trailing: !isModerator
          ? (isSelf
              ? hand
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (hand != null) ExcludeSemantics(child: hand),
                    ChatPersonSafetyMenu(personId: userId, personName: name),
                  ],
                ))
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (participant.isHandRaised)
                  ExcludeSemantics(
                    child: Icon(Icons.pan_tool,
                        size: 20, color: Theme.of(context).colorScheme.primary),
                  ),
                TextButton(
                  onPressed: enabled ? onMute : null,
                  style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                  child: Text(
                    rtl ? SessionUiLabels.muteParticipant : 'Mute',
                    semanticsLabel: SessionUiLabels.muteNamed(name, rtl),
                  ),
                ),
                if (isSelf)
                  const SizedBox(width: 48)
                else
                  PopupMenuButton<VoidCallback>(
                    key: Key('participantMenu-$userId'),
                    tooltip: SessionUiLabels.moreActionsNamed(name, rtl),
                    // Report and block need no media connection, so the
                    // menu stays open while the room reconnects; only the
                    // room actions wait for it.
                    onOpened: () {
                      if (!ref.read(chatSafetyControllerProvider).loaded) {
                        unawaited(ref
                            .read(chatSafetyControllerProvider.notifier)
                            .load());
                      }
                    },
                    onSelected: (action) => action(),
                    itemBuilder: (_) => [
                      PopupMenuItem(
                        value: onAskToSpeak,
                        enabled: enabled && !wasAsked,
                        child: wasAsked
                            ? Text(rtl
                                ? SessionUiLabels.requestSent
                                : 'Request sent')
                            : Text(
                                SessionUiLabels.askToSpeak(rtl),
                                semanticsLabel:
                                    SessionUiLabels.askToSpeakNamed(name, rtl),
                              ),
                      ),
                      PopupMenuItem(
                        value: () => onSafety(ChatMessageAction.reportPerson),
                        child: Text(safety.reportPerson),
                      ),
                      if (ref
                          .read(chatSafetyControllerProvider)
                          .isBlocked(userId))
                        PopupMenuItem(
                          value: () =>
                              unawaited(runChatUnblock(context, ref, userId)),
                          child: Text(safety.unblock),
                        )
                      else
                        PopupMenuItem(
                          value: () => onSafety(ChatMessageAction.block),
                          child: Text(safety.block(name)),
                        ),
                      PopupMenuItem(
                        value: onRemove,
                        enabled: enabled,
                        child: Text(
                          rtl ? 'إزالة من الجلسة' : 'Remove from the session',
                          semanticsLabel:
                              SessionUiLabels.removeNamed(name, rtl),
                          style: TextStyle(
                              color: Theme.of(context).colorScheme.error),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
    );
  }
}
