import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';
import 'package:halaqaty_mobile/features/progress/data/report_sharer.dart';
import 'package:halaqaty_mobile/features/progress/domain/next_assignment.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_report.dart';
import 'package:halaqaty_mobile/features/progress/domain/session_summary.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/progress/presentation/session_report_card.dart';

/// Longest text of one's own that staff can add.
const maxReportWords = 300;

/// Shows staff the picture about one student, lets them add a word, and opens
/// the phone's own share list with it. What they add is kept nowhere.
class SessionReportScreen extends ConsumerStatefulWidget {
  const SessionReportScreen({
    super.key,
    required this.student,
    required this.assignment,
    required this.onShareOpened,
    this.circleName,
    this.startedAt,
  });

  final SessionStudent student;
  final OpenParts assignment;
  final VoidCallback onShareOpened;
  final String? circleName;
  final DateTime? startedAt;

  @override
  ConsumerState<SessionReportScreen> createState() =>
      _SessionReportScreenState();
}

class _SessionReportScreenState extends ConsumerState<SessionReportScreen> {
  final _picture = GlobalKey();
  final _ownWords = TextEditingController();
  final _phrases = <ReportPhrase>{};

  /// Null until chosen: the app's language.
  ReportLanguage? _language;
  String _sharedWords = '';
  bool _isSharing = false;

  bool get _hasUnsharedWords {
    final words = _ownWords.text.trim();
    return words.isNotEmpty && words != _sharedWords;
  }

  @override
  void dispose() {
    _ownWords.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final labels = watchMyProgressLabels(context, ref);
    final report = SessionReport(
      student: widget.student,
      language: _language ??
          (labels.rtl ? ReportLanguage.arabic : ReportLanguage.english),
      timezone: labels.timezone,
      circleName: widget.circleName,
      startedAt: widget.startedAt,
      assignment: widget.assignment,
      phrases: _phrases,
      ownWords: _ownWords.text,
    );
    return PopScope(
      canPop: !_hasUnsharedWords,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) unawaited(_confirmLeaving(labels));
      },
      child: Scaffold(
        appBar: AppBar(
            title: Text(labels.text('تقرير المتابعة', 'Follow-up report'))),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: FilledButton.icon(
            key: const Key('reportShare'),
            onPressed: _isSharing ? null : () => _share(labels),
            icon: const Icon(Icons.share_outlined),
            label: Text(labels.text('مشاركة', 'Share')),
          ),
        ),
        // Not a lazy list: the picture must stay drawn while scrolled away.
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              _Notice(labels: labels),
              ProgressSegments(
                name: labels.text('لغة التقرير', 'Report language'),
                keyPrefix: 'reportLanguage',
                labels: const {
                  ReportLanguage.arabic: 'العربية',
                  ReportLanguage.english: 'English',
                },
                selected: report.language,
                onSelected: (language) => setState(() => _language = language),
              ),
              _Preview(
                boundary: _picture,
                report: report,
                onEnlarge: () => _enlarge(report),
              ),
              Align(
                alignment: AlignmentDirectional.center,
                child: TextButton.icon(
                  key: const Key('reportEnlarge'),
                  onPressed: () => _enlarge(report),
                  icon: const Icon(Icons.zoom_in),
                  label: Text(labels.text('تكبير الصورة', 'Enlarge')),
                ),
              ),
              _noteFields(labels),
            ],
          ),
        ),
      ),
    );
  }

  Widget _noteFields(ProgressLabels labels) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text(
                labels.text(
                    'كلمة المعلم (اختياري)', "The teacher's word (optional)"),
                style: Theme.of(context).textTheme.titleMedium),
          ),
          for (final phrase in ReportPhrase.values)
            CheckboxListTile(
              key: Key('reportPhrase-${phrase.name}'),
              contentPadding: EdgeInsets.zero,
              controlAffinity: ListTileControlAffinity.leading,
              title: Text(phrase.text(rtl: labels.rtl)),
              value: _phrases.contains(phrase),
              onChanged: (isChosen) => setState(() => isChosen == true
                  ? _phrases.add(phrase)
                  : _phrases.remove(phrase)),
            ),
          const SizedBox(height: 8),
          TextField(
            key: const Key('reportOwnWords'),
            controller: _ownWords,
            maxLength: maxReportWords,
            minLines: 2,
            maxLines: 6,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: labels.text('كلماتك', 'Your own words'),
              alignLabelWithHint: true,
            ),
          ),
        ],
      );

  Future<void> _share(ProgressLabels labels) async {
    final words = _ownWords.text.trim();
    setState(() => _isSharing = true);
    var isOpen = false;
    try {
      // The last change may not be drawn yet.
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _picture.currentContext?.findRenderObject();
      if (boundary is! RenderRepaintBoundary) return;
      final png = await captureReport(boundary);
      isOpen = await ref.read(reportSharerProvider).share(png);
    } catch (error) {
      // The phone could not draw the picture; the screen says so below.
      debugPrint('Report picture failed: ${error.runtimeType}');
    } finally {
      if (mounted) setState(() => _isSharing = false);
    }
    if (!mounted) return;
    if (!isOpen) {
      showHalaqatyError(
          context,
          labels.text('تعذّر فتح المشاركة. حاول مرة أخرى.',
              'Could not open sharing. Try again.'));
      return;
    }
    setState(() => _sharedWords = words);
    widget.onShareOpened();
  }

  Future<void> _confirmLeaving(ProgressLabels labels) async {
    final leaves = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        scrollable: true,
        title: Text(labels.text('هل تترك ما كتبته؟', 'Discard your words?')),
        content: Text(labels.text('لم تشارك كلماتك بعد، ولن تُحفظ.',
            'You have not shared your words yet. They will not be kept.')),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(labels.text('متابعة الكتابة', 'Keep writing')),
          ),
          FilledButton(
            key: const Key('reportDiscard'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(labels.text('ترك', 'Discard')),
          ),
        ],
      ),
    );
    if (leaves == true && mounted) Navigator.of(context).pop();
  }

  void _enlarge(SessionReport report) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          fullscreenDialog: true, builder: (_) => _LargeReport(report)));
}

class _Notice extends StatelessWidget {
  const _Notice({required this.labels});

  final ProgressLabels labels;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.softFill,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(labels.text(
            'شارك التقرير مع ولي أمر الطالب فقط. التطبيق لا يرسله، ويحذف نسخته المؤقتة بعد المشاركة.',
            "Share the report only with the student's parent. The app does not send it, and deletes its temporary copy after sharing.")),
      );
}

/// The picture itself, scaled to the screen. Its rounded frame is not part of
/// what is shared.
class _Preview extends StatelessWidget {
  const _Preview({
    required this.boundary,
    required this.report,
    required this.onEnlarge,
  });

  final GlobalKey boundary;
  final SessionReport report;
  final VoidCallback onEnlarge;

  @override
  Widget build(BuildContext context) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: reportWidth),
          // Screen readers have the button below, and read the texts one by
          // one here.
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: onEnlarge,
            child: Container(
              clipBehavior: Clip.antiAlias,
              foregroundDecoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: Theme.of(context).colorScheme.outlineVariant),
              ),
              decoration:
                  BoxDecoration(borderRadius: BorderRadius.circular(16)),
              child: FittedBox(
                fit: BoxFit.fitWidth,
                child: RepaintBoundary(
                    key: boundary, child: SessionReportCard(report)),
              ),
            ),
          ),
        ),
      );
}

/// The picture on a page of its own, larger and with zoom.
class _LargeReport extends StatefulWidget {
  const _LargeReport(this.report);

  final SessionReport report;

  @override
  State<_LargeReport> createState() => _LargeReportState();
}

class _LargeReportState extends State<_LargeReport> {
  TransformationController? _view;

  @override
  void dispose() {
    _view?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return Scaffold(
      appBar: AppBar(title: Text(rtl ? 'تقرير المتابعة' : 'Follow-up report')),
      body: LayoutBuilder(builder: (context, constraints) {
        final width = constraints.maxWidth;
        final textScale = MediaQuery.textScalerOf(context).scale(1);
        final fitted = width / reportWidth;
        final scale = (fitted * textScale).clamp(fitted, 3.0);
        // Starts at the side where the report's lines start.
        _view ??= TransformationController(Matrix4.identity()
          ..translateByDouble(
              widget.report.rtl ? width - reportWidth * scale : 0, 0, 0, 1)
          ..scaleByDouble(scale, scale, 1, 1));
        return InteractiveViewer(
          transformationController: _view,
          constrained: false,
          minScale: fitted < 1 ? fitted : 1,
          maxScale: 4,
          child: SessionReportCard(widget.report),
        );
      }),
    );
  }
}
