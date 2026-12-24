import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:go_router/go_router.dart';
import 'package:halaqaty_mobile/core/design/halaqaty_components.dart';

/// Routes under this prefix open in every sign-in state, so a person can read
/// both texts before creating an account (FR-070).
const legalPathPrefix = '/legal/';

/// The two texts the app carries (OQ-078). Their files in `assets/legal/` are
/// the only copy.
enum LegalText {
  terms,
  privacy;

  String get path => '$legalPathPrefix$name';
  String asset({required bool rtl}) =>
      'assets/legal/${name}_${rtl ? 'ar' : 'en'}.md';
  String title({required bool rtl}) => switch (this) {
        terms => rtl ? 'الشروط الكاملة' : 'Full terms of use',
        privacy => rtl ? 'سياسة الخصوصية' : 'Privacy policy',
      };
}

/// The routes of both texts.
List<GoRoute> legalTextRoutes() => [
      for (final text in LegalText.values)
        GoRoute(
          path: text.path,
          builder: (context, state) => LegalTextScreen(text: text),
        ),
    ];

enum _BlockKind { title, heading, summary, paragraph, bullet, tableRow }

class _Block {
  const _Block(this.kind, this.text, {this.labels = const []});

  final _BlockKind kind;

  /// The text; for a table row, its cells joined by [_cellSeparator].
  final String text;

  /// The column names of a table row.
  final List<String> labels;
}

const _cellSeparator = '\u0000';

List<String> _cells(String line) => line
    .substring(1, line.length - 1)
    .split('|')
    .map((cell) => cell.trim())
    .toList();

/// Reads the part of Markdown the four texts use: headings, "in short" lines,
/// paragraphs, bullets and tables.
List<_Block> _parse(String source) {
  final blocks = <_Block>[];
  List<String>? columns;
  for (final raw in source.split('\n')) {
    final line = raw.trim();
    if (!line.startsWith('|')) columns = null;
    if (line.isEmpty) continue;
    if (line.startsWith('## ')) {
      blocks.add(_Block(_BlockKind.heading, line.substring(3)));
    } else if (line.startsWith('# ')) {
      blocks.add(_Block(_BlockKind.title, line.substring(2)));
    } else if (line.startsWith('- ')) {
      blocks.add(_Block(_BlockKind.bullet, line.substring(2)));
    } else if (line.startsWith('|')) {
      final cells = _cells(line);
      if (columns == null) {
        columns = cells;
      } else if (!cells.every((cell) => cell.startsWith('---'))) {
        blocks.add(_Block(_BlockKind.tableRow, cells.join(_cellSeparator),
            labels: columns));
      }
    } else if (line.startsWith('**') &&
        blocks.isNotEmpty &&
        blocks.last.kind == _BlockKind.heading) {
      blocks.add(_Block(_BlockKind.summary, line));
    } else {
      blocks.add(_Block(_BlockKind.paragraph, line));
    }
  }
  return blocks;
}

/// Shows one legal text in the app's language, without a connection.
class LegalTextScreen extends StatefulWidget {
  const LegalTextScreen({super.key, required this.text});

  final LegalText text;

  @override
  State<LegalTextScreen> createState() => _LegalTextScreenState();
}

class _LegalTextScreenState extends State<LegalTextScreen> {
  final _tableOfContents = ExpansibleController();
  late final _openPrivacy = TapGestureRecognizer()
    ..onTap = () => context.push(LegalText.privacy.path);
  bool? _rtl;
  late Future<List<_Block>> _blocks;
  final _headingKeys = <int, GlobalKey>{};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (rtl == _rtl) return;
    _rtl = rtl;
    _headingKeys.clear();
    _blocks = DefaultAssetBundle.of(context)
        .loadString(widget.text.asset(rtl: rtl), cache: false)
        .then(_parse);
  }

  @override
  void dispose() {
    _openPrivacy.dispose();
    _tableOfContents.dispose();
    super.dispose();
  }

  Future<void> _goTo(int index) async {
    _tableOfContents.collapse();
    // The list closes without motion; the section's place is known after that.
    await WidgetsBinding.instance.endOfFrame;
    final target = _headingKeys[index]?.currentContext;
    if (target == null || !target.mounted) return;
    await Scrollable.ensureVisible(target);
    if (!target.mounted) return;
    // The line the screen reader was on is gone; it goes on from the section.
    target.findRenderObject()?.sendSemanticsEvent(const FocusSemanticEvent());
  }

  @override
  Widget build(BuildContext context) {
    final rtl = _rtl!;
    return Scaffold(
      appBar: AppBar(title: Text(widget.text.title(rtl: rtl))),
      body: SafeArea(
        child: FutureBuilder<List<_Block>>(
          future: _blocks,
          builder: (context, snapshot) {
            if (snapshot.hasError) {
              return Center(
                child: Text(rtl
                    ? 'تعذر فتح النص. أعد تشغيل التطبيق وحاول مرة أخرى.'
                    : 'Could not open the text. Restart the app and try again.'),
              );
            }
            final blocks = snapshot.data;
            if (blocks == null) {
              return const HalaqatyLoading(
                  words: (ar: 'جارٍ فتح النص...', en: 'Opening the text...'));
            }
            return SingleChildScrollView(
              key: const Key('legalTextBody'),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _contents(blocks, rtl),
                  for (final (index, block) in blocks.indexed)
                    if (block.kind != _BlockKind.title)
                      _buildBlock(context, index, block),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _contents(List<_Block> blocks, bool rtl) => Card(
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: const Key('legalTextContents'),
          controller: _tableOfContents,
          expansionAnimationStyle: AnimationStyle.noAnimation,
          title: Text(rtl ? 'محتويات الصفحة' : 'On this page'),
          children: [
            for (final (index, block) in blocks.indexed)
              if (block.kind == _BlockKind.heading)
                ListTile(
                  key: Key('legalTextLink$index'),
                  title: Text(block.text),
                  onTap: () => _goTo(index),
                ),
          ],
        ),
      );

  Widget _buildBlock(BuildContext context, int index, _Block block) {
    final theme = Theme.of(context);
    final body = theme.textTheme.bodyLarge!;
    switch (block.kind) {
      case _BlockKind.heading:
        return Padding(
          padding: const EdgeInsets.only(top: 28, bottom: 8),
          child: Semantics(
            key: _headingKeys.putIfAbsent(index, GlobalKey.new),
            header: true,
            child: Text(block.text, style: theme.textTheme.titleLarge),
          ),
        );
      case _BlockKind.summary:
        return Container(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: theme.colorScheme.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(8),
          ),
          child: _rich(context, block.text, body),
        );
      case _BlockKind.bullet:
        return Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ExcludeSemantics(child: Text('•  ', style: body)),
              Expanded(child: _rich(context, block.text, body)),
            ],
          ),
        );
      case _BlockKind.tableRow:
        final cells = block.text.split(_cellSeparator);
        return Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            border: Border(
                bottom: BorderSide(color: theme.colorScheme.outlineVariant)),
          ),
          child: MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _rich(context, cells.first,
                    body.copyWith(fontWeight: FontWeight.w700)),
                for (var i = 1; i < cells.length; i++)
                  _rich(
                      context,
                      // With two columns the second needs no name.
                      cells.length > 2
                          ? '${block.labels[i]}: ${cells[i]}'
                          : cells[i],
                      body),
              ],
            ),
          ),
        );
      case _BlockKind.title:
      case _BlockKind.paragraph:
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: _rich(context, block.text, body),
        );
    }
  }

  /// Bold text, the link to the privacy policy, and `{placeholders}`, which
  /// are marked so that nobody takes a draft for a final text (FR-077).
  Widget _rich(BuildContext context, String text, TextStyle style) {
    final scheme = Theme.of(context).colorScheme;
    final spans = <InlineSpan>[];
    var end = 0;
    for (final match in _inline.allMatches(text)) {
      spans.add(TextSpan(text: text.substring(end, match.start)));
      end = match.end;
      if (match[1] case final bold?) {
        spans.add(TextSpan(
            text: bold, style: const TextStyle(fontWeight: FontWeight.w700)));
      } else if (match[2] case final label?) {
        spans.add(TextSpan(
          text: label,
          style: TextStyle(
              color: scheme.primary, decoration: TextDecoration.underline),
          recognizer: _openPrivacy,
        ));
      } else {
        spans.add(TextSpan(
          text: match[0],
          style: TextStyle(
              backgroundColor: scheme.tertiaryContainer,
              color: scheme.onTertiaryContainer),
        ));
      }
    }
    spans.add(TextSpan(text: text.substring(end)));
    return Text.rich(TextSpan(children: spans), style: style);
  }
}

final _inline = RegExp(r'\*\*(.+?)\*\*|\[([^\]]+)\]\([^)]+\)|\{[a-z_]+\}');
