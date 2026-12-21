import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// Search field that keeps its text in step with [query].
class ProgressSearchField extends StatefulWidget {
  const ProgressSearchField({
    super.key,
    required this.fieldKey,
    required this.label,
    required this.query,
    required this.onChanged,
    this.keyboardType,
  });

  final Key fieldKey;
  final String label;
  final String query;
  final ValueChanged<String> onChanged;
  final TextInputType? keyboardType;

  @override
  State<ProgressSearchField> createState() => _ProgressSearchFieldState();
}

class _ProgressSearchFieldState extends State<ProgressSearchField> {
  late final _text = TextEditingController(text: widget.query);

  @override
  void didUpdateWidget(ProgressSearchField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.query != _text.text) _text.text = widget.query;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MergeSemantics(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            // Above the field, so large text wraps instead of being cut.
            ProgressNote(widget.label),
            TextField(
              key: widget.fieldKey,
              controller: _text,
              onChanged: widget.onChanged,
              keyboardType: widget.keyboardType,
              // A focused field scrolls itself back into view on Back,
              // which would lose the reader's place.
              onTapOutside: (_) =>
                  FocusManager.instance.primaryFocus?.unfocus(),
              autocorrect: false,
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search)),
            ),
          ],
        ),
      );
}

/// Says that a search matched nothing and offers to clear it.
class ProgressNoResults extends StatelessWidget {
  const ProgressNoResults({
    super.key,
    required this.hint,
    required this.labels,
    required this.onClear,
  });

  final String hint;
  final ProgressLabels labels;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => ProgressMessage(
        title: labels.text('لا توجد نتائج لهذا البحث', 'No results'),
        hint: hint,
        action: OutlinedButton(
          onPressed: onClear,
          child: Text(labels.text('مسح البحث', 'Clear search')),
        ),
      );
}
