import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/features/progress/application/progress_load_controller.dart';
import 'package:halaqaty_mobile/features/progress/domain/progress_models.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_labels.dart';

/// Chooses one circle from the student's history, or all of them.
class CircleFilter extends StatelessWidget {
  const CircleFilter({
    super.key,
    required this.circles,
    required this.selectedId,
    required this.labels,
    required this.onChanged,
    required this.onRetry,
  });

  final ProgressLoadState<List<CircleHistoryItem>> circles;
  final String? selectedId;
  final ProgressLabels labels;
  final ValueChanged<String?> onChanged;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<String?>(
            key: const Key('progressCircleFilter'),
            initialValue: selectedId,
            isExpanded: true,
            itemHeight: null,
            decoration:
                InputDecoration(labelText: labels.text('الحلقة', 'Circle')),
            items: [
              _item(null, labels.text('كل الحلقات', 'All circles')),
              for (final circle in circles.pages.expand((page) => page))
                _item(circle.circleId, _nameOf(circle)),
            ],
            onChanged: onChanged,
          ),
          if (circles.failure != null)
            Row(
              children: [
                Expanded(
                  child: Text(labels.text(
                      'تعذر تحميل الحلقات.', 'Could not load your circles.')),
                ),
                TextButton(
                  key: const Key('progressCirclesRetry'),
                  onPressed: onRetry,
                  child: Text(labels.text('إعادة المحاولة', 'Retry')),
                ),
              ],
            ),
        ],
      ),
    );
  }

  String _nameOf(CircleHistoryItem circle) => circle.isActiveMember
      ? circle.circleName
      : '${labels.name(circle.circleName)} ${labels.text('(غادرتها)', '(left)')}';

  DropdownMenuItem<String?> _item(String? id, String name) => DropdownMenuItem(
        value: id,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(name),
          ),
        ),
      );
}
