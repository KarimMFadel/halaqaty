import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/deleted_user.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_safety_controller.dart';
import 'package:halaqaty_mobile/features/chat/domain/chat_models.dart';

/// Arabic-first copy for report and block (F-004 T102, OQ-072).
class ChatSafetyLabels {
  const ChatSafetyLabels(this.rtl);

  final bool rtl;

  String get reply => rtl ? 'رد' : 'Reply';
  String get reportMessage => rtl ? 'الإبلاغ عن الرسالة' : 'Report message';
  String get reportPerson =>
      rtl ? 'الإبلاغ عن هذا الشخص' : 'Report this person';
  String block(String name) => rtl ? 'حظر $name' : 'Block $name';
  String get unblock => rtl ? 'إلغاء الحظر' : 'Unblock';
  String get moreActions => rtl ? 'خيارات' : 'More options';
  String moreActionsNamed(String name) =>
      rtl ? 'خيارات $name' : 'Options for $name';
  String get reportMessageTitle =>
      rtl ? 'الإبلاغ عن رسالة' : 'Report a message';
  String reportPersonTitle(String name) =>
      rtl ? 'الإبلاغ عن $name' : 'Report $name';
  String get reasonLabel => rtl ? 'ما المشكلة؟' : 'What is wrong?';
  String reason(ChatReportReason reason) => switch (reason) {
        ChatReportReason.spam => rtl ? 'رسائل مزعجة' : 'Spam',
        ChatReportReason.harassment =>
          rtl ? 'إساءة أو تحرش' : 'Abuse or harassment',
        ChatReportReason.inappropriate =>
          rtl ? 'محتوى غير لائق' : 'Inappropriate content',
        ChatReportReason.other => rtl ? 'سبب آخر' : 'Something else',
      };
  String get note => rtl ? 'ملاحظة (اختيارية)' : 'Note (optional)';
  String get reportPrivacy => rtl
      ? 'يراجع المسؤولون البلاغ، ولا يُخبَر الشخص به.'
      : 'Staff review the report; the person is not told.';
  String get sendReport => rtl ? 'إرسال البلاغ' : 'Send report';
  String get cancel => rtl ? 'إلغاء' : 'Cancel';
  String get reportSent =>
      rtl ? 'تم إرسال البلاغ، شكرًا لك' : 'Report sent. Thank you.';
  String get reportFailed => rtl
      ? 'تعذر إرسال البلاغ، حاول مرة أخرى'
      : 'Could not send the report. Try again.';
  String blockTitle(String name) => rtl ? 'حظر $name؟' : 'Block $name?';
  String get blockExplanation => rtl
      ? 'لن ترى رسائل هذا الشخص في محادثات الحلقات، وتتوقف الرسائل الخاصة بينكما في الاتجاهين. لا يُخبَر بالحظر، ويمكنك إلغاؤه في أي وقت.'
      : "You won't see this person's messages in circle chats, and direct messages stop both ways. They are not told, and you can unblock at any time.";
  String get confirmBlock => rtl ? 'حظر' : 'Block';
  String get blocked => rtl ? 'تم الحظر' : 'Blocked';
  String get unblocked => rtl ? 'تم إلغاء الحظر' : 'Unblocked';
  String get actionFailed => rtl
      ? 'تعذر تنفيذ الإجراء، حاول مرة أخرى'
      : 'That did not work. Try again.';
  String get blockedList => rtl ? 'المحظورون' : 'Blocked people';
  String get noneBlocked =>
      rtl ? 'لم تحظر أحدًا' : "You haven't blocked anyone";
  String get blockedPeer => rtl
      ? 'حظرت هذا الشخص، فلا تصل الرسائل بينكما.'
      : 'You blocked this person, so no messages pass between you.';
  String get memberFallback => rtl ? 'عضو' : 'Member';
  String get listFailed =>
      rtl ? 'تعذر تحميل قائمة المحظورين' : 'Could not load the blocked list.';
  String get retry => rtl ? 'إعادة المحاولة' : 'Try again';
}

/// Limits text to [max] Unicode code points, the way the server counts a
/// report note. Arabic marks count, so a long voweled note stops in time.
class CodePointLimitFormatter extends TextInputFormatter {
  const CodePointLimitFormatter(this.max);

  final int max;

  @override
  TextEditingValue formatEditUpdate(
          TextEditingValue oldValue, TextEditingValue newValue) =>
      newValue.text.runes.length <= max ? newValue : oldValue;
}

/// What a long press on someone else's message can do.
enum ChatMessageAction { reply, reportMessage, reportPerson, block }

/// The small menu a long press opens, anchored to the pressed message and
/// closed by a tap anywhere else. [canReply] is false where replying is not
/// offered.
Future<ChatMessageAction?> showChatMessageActions(
  BuildContext anchor, {
  required String personName,
  bool canReply = true,
}) {
  final labels =
      ChatSafetyLabels(Directionality.of(anchor) == TextDirection.rtl);
  final box = anchor.findRenderObject()! as RenderBox;
  final overlay =
      Navigator.of(anchor).overlay!.context.findRenderObject()! as RenderBox;
  final position = RelativeRect.fromRect(
    Rect.fromPoints(
      box.localToGlobal(Offset.zero, ancestor: overlay),
      box.localToGlobal(box.size.bottomRight(Offset.zero), ancestor: overlay),
    ),
    Offset.zero & overlay.size,
  );
  PopupMenuItem<ChatMessageAction> item(
          ChatMessageAction action, IconData icon, String text) =>
      PopupMenuItem(
        value: action,
        child: Row(children: [
          Icon(icon),
          const SizedBox(width: 12),
          Flexible(child: Text(text)),
        ]),
      );
  return showMenu<ChatMessageAction>(
    context: anchor,
    position: position,
    items: [
      if (canReply) item(ChatMessageAction.reply, Icons.reply, labels.reply),
      item(ChatMessageAction.reportMessage, Icons.flag_outlined,
          labels.reportMessage),
      item(ChatMessageAction.reportPerson, Icons.report_outlined,
          labels.reportPerson),
      item(ChatMessageAction.block, Icons.block, labels.block(personName)),
    ],
  );
}

/// A report the person filled in.
typedef ChatReportInput = ({ChatReportReason reason, String note});

/// Asks for a reason and an optional note. Null when cancelled.
Future<ChatReportInput?> showChatReportSheet(BuildContext context,
    {required String title}) {
  return showModalBottomSheet<ChatReportInput>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _ChatReportSheet(title: title),
  );
}

class _ChatReportSheet extends StatefulWidget {
  const _ChatReportSheet({required this.title});

  final String title;

  @override
  State<_ChatReportSheet> createState() => _ChatReportSheetState();
}

class _ChatReportSheetState extends State<_ChatReportSheet> {
  ChatReportReason? _reason;
  final _note = TextEditingController();

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels =
        ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(
          left: 16,
          right: 16,
          bottom: MediaQuery.viewInsetsOf(context).bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text(widget.title, style: theme.textTheme.titleLarge),
            ),
            const SizedBox(height: 8),
            Text(labels.reasonLabel, style: theme.textTheme.titleSmall),
            RadioGroup<ChatReportReason>(
              groupValue: _reason,
              onChanged: (value) => setState(() => _reason = value),
              child: Column(
                children: [
                  for (final reason in ChatReportReason.values)
                    RadioListTile<ChatReportReason>(
                      value: reason,
                      title: Text(labels.reason(reason)),
                    ),
                ],
              ),
            ),
            TextField(
              controller: _note,
              inputFormatters: const [
                CodePointLimitFormatter(chatReportNoteMaxLength)
              ],
              buildCounter: (context,
                      {required currentLength,
                      required isFocused,
                      maxLength}) =>
                  Text('${_note.text.runes.length}/$chatReportNoteMaxLength',
                      style: theme.textTheme.bodySmall),
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(labelText: labels.note),
            ),
            Text(labels.reportPrivacy, style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(labels.cancel),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: _reason == null
                      ? null
                      : () => Navigator.pop<ChatReportInput>(
                          context, (reason: _reason!, note: _note.text)),
                  child: Text(labels.sendReport),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Asks before blocking, and says what a block does.
Future<bool> confirmChatBlock(BuildContext context, String name) async {
  final labels =
      ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(labels.blockTitle(name)),
      content: Text(labels.blockExplanation),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(labels.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(labels.confirmBlock),
        ),
      ],
    ),
  );
  return confirmed ?? false;
}

/// Runs report or block for one person, and says how it went. [messageId]
/// is the reported message, or null to report the person. Returns true when
/// a block or report went through.
Future<bool> runChatSafetyAction(
  BuildContext context,
  WidgetRef ref,
  ChatMessageAction action, {
  required String personId,
  required String personName,
  String? messageId,
}) async {
  final labels =
      ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
  final safety = ref.read(chatSafetyControllerProvider.notifier);
  final messenger = ScaffoldMessenger.maybeOf(context);
  void say(String text) =>
      messenger?.showSnackBar(SnackBar(content: Text(text)));
  switch (action) {
    case ChatMessageAction.reply:
      return false;
    case ChatMessageAction.reportMessage || ChatMessageAction.reportPerson:
      final byMessage =
          action == ChatMessageAction.reportMessage && messageId != null;
      final input = await showChatReportSheet(context,
          title: byMessage
              ? labels.reportMessageTitle
              : labels.reportPersonTitle(personName));
      if (input == null) return false;
      final sent = byMessage
          ? await safety.reportMessage(messageId, input.reason,
              note: input.note)
          : await safety.reportPerson(personId, input.reason, note: input.note);
      say(sent ? labels.reportSent : labels.reportFailed);
      return sent;
    case ChatMessageAction.block:
      if (!await confirmChatBlock(context, personName)) return false;
      final blocked = await safety.block(personId, displayName: personName);
      say(blocked ? labels.blocked : labels.actionFailed);
      return blocked;
  }
}

/// Unblocks and says how it went.
Future<bool> runChatUnblock(
    BuildContext context, WidgetRef ref, String personId) async {
  final labels =
      ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final done =
      await ref.read(chatSafetyControllerProvider.notifier).unblock(personId);
  messenger?.showSnackBar(
      SnackBar(content: Text(done ? labels.unblocked : labels.actionFailed)));
  return done;
}

/// The caller's block list, each with an unblock button. [onUnblocked] runs
/// after a successful unblock so the conversation can reload.
Future<void> showChatBlockedList(BuildContext context,
    {VoidCallback? onUnblocked}) {
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (context) => _ChatBlockedList(onUnblocked: onUnblocked),
  );
}

class _ChatBlockedList extends ConsumerStatefulWidget {
  const _ChatBlockedList({this.onUnblocked});

  final VoidCallback? onUnblocked;

  @override
  ConsumerState<_ChatBlockedList> createState() => _ChatBlockedListState();
}

class _ChatBlockedListState extends ConsumerState<_ChatBlockedList> {
  @override
  void initState() {
    super.initState();
    unawaited(ref.read(chatSafetyControllerProvider.notifier).load());
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final labels = ChatSafetyLabels(rtl);
    // New when the account becomes known: it has loaded nothing yet.
    ref.listen(chatSafetyControllerProvider.notifier,
        (_, controller) => unawaited(controller.load()));
    final safety = ref.watch(chatSafetyControllerProvider);
    final blocked = safety.blocked;
    return SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Semantics(
              header: true,
              child: Text(labels.blockedList,
                  style: Theme.of(context).textTheme.titleLarge),
            ),
          ),
          if (safety.failed && blocked.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(labels.listFailed),
                TextButton(
                  onPressed: () => unawaited(
                      ref.read(chatSafetyControllerProvider.notifier).load()),
                  child: Text(labels.retry),
                ),
              ]),
            )
          else if (!safety.loaded && blocked.isEmpty)
            const Flexible(
              child: SingleChildScrollView(
                child: HalaqatyLoading(words: (
                  ar: 'جارٍ تحميل قائمة المحظورين...',
                  en: 'Loading blocked people...'
                ), offersWayBack: false),
              ),
            )
          else if (blocked.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(labels.noneBlocked),
            )
          else
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final person in blocked)
                    ListTile(
                      title: Text(person.displayName == null
                          ? labels.memberFallback
                          : localizedPersonName(person.displayName!, rtl: rtl)),
                      trailing: TextButton(
                        onPressed: () async {
                          if (await runChatUnblock(
                              context, ref, person.userId)) {
                            widget.onUnblocked?.call();
                          }
                        },
                        child: Text(labels.unblock),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Shown instead of a direct conversation with a blocked person.
class ChatBlockedPeerView extends ConsumerWidget {
  const ChatBlockedPeerView(
      {super.key, required this.peerId, required this.onUnblocked});

  final String peerId;
  final VoidCallback onUnblocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels =
        ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.block, size: 40),
            const SizedBox(height: 12),
            Text(labels.blockedPeer, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            OutlinedButton(
              onPressed: () async {
                if (await runChatUnblock(context, ref, peerId)) onUnblocked();
              },
              child: Text(labels.unblock),
            ),
          ],
        ),
      ),
    );
  }
}

/// Report or block one person outside chat: from the circle member list and
/// the live room (F-004 T104, OQ-075). A blocked person is offered unblock
/// instead of block. The block list loads the first time a menu opens; until
/// it arrives block is offered, which is harmless, since the server keeps one
/// block per pair.
class ChatPersonSafetyMenu extends ConsumerWidget {
  const ChatPersonSafetyMenu(
      {super.key, required this.personId, required this.personName});

  final String personId;
  final String personName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final labels =
        ChatSafetyLabels(Directionality.of(context) == TextDirection.rtl);
    // The list is read when the menu opens, so a screen that shows this menu
    // does not build the controller until someone uses it.
    return PopupMenuButton<_PersonSafetyAction>(
      key: Key('personSafetyMenu-$personId'),
      tooltip: labels.moreActionsNamed(personName),
      icon: const Icon(Icons.more_vert),
      onOpened: () {
        final state = ref.read(chatSafetyControllerProvider);
        if (!state.loaded) {
          unawaited(ref.read(chatSafetyControllerProvider.notifier).load());
        }
      },
      onSelected: (action) => unawaited(switch (action) {
        _PersonSafetyAction.report => runChatSafetyAction(
            context, ref, ChatMessageAction.reportPerson,
            personId: personId, personName: personName),
        _PersonSafetyAction.block => runChatSafetyAction(
            context, ref, ChatMessageAction.block,
            personId: personId, personName: personName),
        _PersonSafetyAction.unblock => runChatUnblock(context, ref, personId),
      }),
      itemBuilder: (context) => [
        PopupMenuItem(
          value: _PersonSafetyAction.report,
          child: Text(labels.reportPerson),
        ),
        if (ref.read(chatSafetyControllerProvider).isBlocked(personId))
          PopupMenuItem(
            value: _PersonSafetyAction.unblock,
            child: Text(labels.unblock),
          )
        else
          PopupMenuItem(
            value: _PersonSafetyAction.block,
            child: Text(labels.block(personName)),
          ),
      ],
    );
  }
}

enum _PersonSafetyAction { report, block, unblock }
