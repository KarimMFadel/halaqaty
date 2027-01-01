import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/features/chat/application/chat_media_access_controller.dart';
import 'package:halaqaty_mobile/features/moderation/application/report_providers.dart';
import 'package:halaqaty_mobile/features/moderation/domain/moderation_models.dart';
import 'package:halaqaty_mobile/features/moderation/presentation/moderation_widgets.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// The reported text, picture, voice message or file.
class ReportedMessageCard extends ConsumerWidget {
  const ReportedMessageCard(
      {super.key, required this.report, required this.labels});

  final StaffReport report;
  final ProgressLabels labels;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final message = report.message;
    return ModerationCard(
      title: labels.text('الرسالة المبلَّغ عنها', 'Reported message'),
      children: message == null
          ? [
              Text(labels.text(
                  'لم تعد الرسالة موجودة.', 'The message no longer exists.'))
            ]
          : [
              if (message.content case final content? when content.isNotEmpty)
                WrittenText(content),
              ..._media(message, ref),
              if (message.isDeleted)
                ProgressNote(labels.text('حُذفت هذه الرسالة من المحادثة.',
                    'This message was deleted from the chat.')),
              ProgressNote('${labels.text('أُرسلت', 'Sent')}: '
                  '${labels.dateTime(message.sentAt)}'),
            ],
    );
  }

  List<Widget> _media(ReportedMessage message, WidgetRef ref) {
    if (message.type == ReportedMessageType.text) return const [];
    if (message.type == ReportedMessageType.unknown) {
      return [
        Text(labels.text('رسالة لا تعرضها هذه النسخة. حدّث التطبيق.',
            'This version cannot show this message. Update the app.'))
      ];
    }
    final url = message.mediaUrl;
    if (url == null) {
      return [
        Text(labels.text(
            'الملف المرفق غير متاح.', 'The attached file is not available.'))
      ];
    }
    return switch (message.type) {
      ReportedMessageType.image => [
          _ReportedImage(
            url: url,
            labels: labels,
            onRetry: () =>
                ref.read(staffReportProvider(report.id).notifier).reload(),
          )
        ],
      ReportedMessageType.voice => [
          _MediaButton(
            reportId: report.id,
            icon: Icons.play_arrow,
            label: labels.text('تشغيل الرسالة الصوتية', 'Play voice message'),
            onPressed: (controller) => controller.play(),
            labels: labels,
          )
        ],
      _ => [
          if (message.fileName case final name?) WrittenText(name),
          _MediaButton(
            reportId: report.id,
            icon: Icons.download_outlined,
            label: labels.text('تنزيل الملف', 'Download file'),
            onPressed: (controller) => controller.download(),
            labels: labels,
          )
        ],
    };
  }
}

class _ReportedImage extends StatelessWidget {
  const _ReportedImage(
      {required this.url, required this.labels, required this.onRetry});

  final String url;
  final ProgressLabels labels;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 360),
        child: Image.network(
          url,
          // A fresh link after a failure is a new picture to load.
          key: ValueKey(url),
          fit: BoxFit.contain,
          semanticLabel: labels.text('الصورة المبلَّغ عنها', 'Reported image'),
          errorBuilder: (_, __, ___) => ProgressRefreshFailed(
            message:
                labels.text('تعذر عرض الصورة.', 'Could not show the image.'),
            labels: labels,
            onRetry: onRetry,
          ),
        ),
      );
}

/// Opens the attached voice message or file, and says how it went. Sound stops
/// when the app leaves the foreground.
class _MediaButton extends ConsumerStatefulWidget {
  const _MediaButton({
    required this.reportId,
    required this.icon,
    required this.label,
    required this.onPressed,
    required this.labels,
  });

  final String reportId;
  final IconData icon;
  final String label;
  final Future<void> Function(ChatMediaAccessController) onPressed;
  final ProgressLabels labels;

  @override
  ConsumerState<_MediaButton> createState() => _MediaButtonState();
}

class _MediaButtonState extends ConsumerState<_MediaButton> {
  late final AppLifecycleListener _lifecycle;

  ChatMediaAccessController get _controller =>
      ref.read(reportMediaProvider(widget.reportId).notifier);

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (state) {
      if (state != AppLifecycleState.resumed) unawaited(_controller.stop());
    });
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(reportMediaProvider(widget.reportId));
    final status = _status(state.phase);
    final isPlaying = state.phase == ChatMediaAccessPhase.playing;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        OutlinedButton.icon(
          key: const Key('reportOpenMedia'),
          onPressed: state.phase == ChatMediaAccessPhase.loading
              ? null
              : () => unawaited(isPlaying
                  ? _controller.stop()
                  : widget.onPressed(_controller)),
          icon: Icon(isPlaying ? Icons.stop : widget.icon),
          label: Text(
              isPlaying ? widget.labels.text('إيقاف', 'Stop') : widget.label),
        ),
        if (status != null)
          Semantics(liveRegion: true, child: ProgressNote(status)),
        if (state.downloadedPath case final path?) SelectableText(path),
      ],
    );
  }

  String? _status(ChatMediaAccessPhase phase) => switch (phase) {
        ChatMediaAccessPhase.loading =>
          widget.labels.text('جارٍ الفتح…', 'Opening…'),
        ChatMediaAccessPhase.playing =>
          widget.labels.text('يعمل الآن', 'Playing'),
        ChatMediaAccessPhase.downloaded =>
          widget.labels.text('حُفظ الملف في:', 'Saved to:'),
        ChatMediaAccessPhase.failed ||
        ChatMediaAccessPhase.denied =>
          widget.labels.text('تعذر فتح الملف. حاول مرة أخرى.',
              'Could not open the file. Try again.'),
        _ => null,
      };
}
