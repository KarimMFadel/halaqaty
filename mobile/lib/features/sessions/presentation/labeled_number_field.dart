import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/core/text/ascii_digits.dart';

/// A number field with a visible caption and one spoken label.
class LabeledNumberField extends StatelessWidget {
  const LabeledNumberField({
    super.key,
    required this.label,
    required this.controller,
    this.helper,
    this.onChanged,
  });

  final String label;
  final TextEditingController controller;

  /// What the number stands for, such as the name of a Surah.
  final String? helper;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) => Semantics(
        container: true,
        label: label,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // Visible caption; the accessible name stays on the wrapper so the
            // label is never announced twice.
            ExcludeSemantics(
              child: Text(label, style: Theme.of(context).textTheme.bodySmall),
            ),
            TextFormField(
              controller: controller,
              keyboardType: TextInputType.number,
              inputFormatters: [
                // Arabic keyboards type Arabic digits; the app shows Western.
                TextInputFormatter.withFunction((_, value) =>
                    value.copyWith(text: withAsciiDigits(value.text))),
              ],
              decoration: InputDecoration(helperText: helper),
              onChanged: onChanged,
            ),
          ],
        ),
      );
}
