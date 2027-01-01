import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/core/text/arabic_count.dart';
import 'package:halaqaty_mobile/core/text/ascii_digits.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';

const _minutesPerDay = 1440;
const _maxDuration = 44640; // 31 days

/// The ready durations in minutes. Any other length is typed.
const _durations = [
  (minutes: 30, ar: '30 دقيقة', en: '30 minutes'),
  (minutes: 45, ar: '45 دقيقة', en: '45 minutes'),
  (minutes: 60, ar: 'ساعة', en: '1 hour'),
  (minutes: 90, ar: 'ساعة ونصف', en: '1.5 hours'),
  (minutes: 120, ar: 'ساعتان', en: '2 hours'),
  (minutes: 180, ar: '3 ساعات', en: '3 hours'),
];

int _readyIndex(String? duration) =>
    _durations.indexWhere((ready) => '${ready.minutes}' == duration);

/// `HH:MM`, as the server takes a clock time.
String formatClock(TimeOfDay time) => '${time.hour.toString().padLeft(2, '0')}:'
    '${time.minute.toString().padLeft(2, '0')}';

/// The minutes of a typed duration, or null when the server would refuse it.
int? durationMinutes(String? text) {
  final minutes = int.tryParse(text ?? '');
  return minutes != null && minutes >= 1 && minutes <= _maxDuration
      ? minutes
      : null;
}

String durationErrorText(bool rtl) => rtl
    ? 'أدخل مدة من دقيقة إلى 31 يوماً (44640 دقيقة)'
    : 'Enter a duration from 1 minute to 31 days (44640 minutes)';

int _endMinutes(TimeOfDay start, int duration) =>
    start.hour * 60 + start.minute + duration;

/// The clock time at which a plan ends. Daylight saving does not count here:
/// the server wants this sum, and works out the real end of each day itself.
TimeOfDay endClock(TimeOfDay start, int duration) {
  final ofDay = _endMinutes(start, duration) % _minutesPerDay;
  return TimeOfDay(hour: ofDay ~/ 60, minute: ofDay % 60);
}

String _endText(TimeOfDay start, int duration, bool rtl) {
  final clock = formatClock(endClock(start, duration));
  final days = _endMinutes(start, duration) ~/ _minutesPerDay;
  if (rtl) {
    final unit = arabicCounted(days, few: 'أيام', many: 'يوماً', other: 'يوم');
    return 'تنتهي الساعة $clock${switch (days) {
      0 => '',
      1 => ' في اليوم التالي',
      2 => ' بعد يومين',
      _ => ' بعد $days $unit',
    }}';
  }
  return 'Ends at $clock${switch (days) {
    0 => '',
    1 => ' the next day',
    _ => ', $days days later',
  }}';
}

/// The start time and the duration of a plan in one row, with the end time
/// they give below it.
class StartAndDurationFields extends StatefulWidget {
  const StartAndDurationFields({
    super.key,
    required this.start,
    required this.duration,
    required this.onStartChanged,
    required this.onDurationChanged,
    this.isReplacement = false,
    this.startError,
    this.durationError,
    this.attempts = 0,
  });

  /// Null while a replacement keeps the time it has.
  final TimeOfDay? start;

  /// Minutes as typed, or null while a replacement keeps the length it has.
  final String? duration;
  final ValueChanged<TimeOfDay> onStartChanged;
  final ValueChanged<String> onDurationChanged;

  /// Whether the fields replace the times of one planned session.
  final bool isReplacement;
  final String? startError;
  final String? durationError;

  /// How often the form was submitted. Each refusal brings the error into view.
  final int attempts;

  @override
  State<StartAndDurationFields> createState() => _StartAndDurationFieldsState();
}

class _StartAndDurationFieldsState extends State<StartAndDurationFields> {
  late final _minutes = TextEditingController(text: widget.duration);
  final _minutesFocus = FocusNode();

  /// Stays on while a ready number such as 60 is typed.
  late bool _isTyped =
      widget.duration != null && _readyIndex(widget.duration) < 0;

  @override
  void didUpdateWidget(StartAndDurationFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.duration == null) _isTyped = false;
    if (widget.attempts == oldWidget.attempts) return;
    if (widget.durationError == null && widget.startError == null) return;
    if (widget.durationError != null) _minutesFocus.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Scrollable.ensureVisible(context);
    });
  }

  @override
  void dispose() {
    _minutes.dispose();
    _minutesFocus.dispose();
    super.dispose();
  }

  Future<void> _pickStart() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: widget.start ?? const TimeOfDay(hour: 18, minute: 0),
    );
    if (picked != null) widget.onStartChanged(picked);
  }

  void _chooseDuration(int index) {
    final isTyped = index == _durations.length;
    setState(() => _isTyped = isTyped);
    if (!isTyped) {
      widget.onDurationChanged('${_durations[index].minutes}');
      return;
    }
    final text = widget.duration ?? '';
    _minutes.value = TextEditingValue(
      text: text,
      selection: TextSelection(baseOffset: 0, extentOffset: text.length),
    );
    widget.onDurationChanged(text);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _minutesFocus.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final start = widget.start;
    final minutes = durationMinutes(widget.duration);
    final ready = _readyIndex(widget.duration);
    // New times go together, so one without the other is still to be chosen.
    final empty = start == null && widget.duration == null
        ? (rtl ? 'بدون تغيير' : 'No change')
        : (rtl ? 'اختر' : 'Choose');
    final other = rtl ? 'مدة أخرى' : 'Other';
    String title(int index) => index == _durations.length
        ? other
        : rtl
            ? _durations[index].ar
            : _durations[index].en;

    final startLabel = widget.isReplacement
        ? (rtl ? 'بداية جديدة' : 'New start')
        : (rtl ? 'البداية' : 'Start');
    final startValue = start == null ? empty : formatClock(start);
    final startField = Semantics(
      container: true,
      button: true,
      label: startLabel,
      value: startValue,
      child: MenuFieldFace(
        key: const Key('startTimeField'),
        label: startLabel,
        value: startValue,
        icon: Icons.schedule_outlined,
        hasError: widget.startError != null,
        onTap: _pickStart,
      ),
    );
    final durationField = FloatingMenuField(
      key: const Key('durationField'),
      label: widget.isReplacement
          ? (rtl ? 'مدة جديدة' : 'New duration')
          : (rtl ? 'المدة' : 'Duration'),
      value: _isTyped
          ? other
          : ready < 0
              ? empty
              : title(ready),
      itemCount: _durations.length + 1,
      selectedIndex: _isTyped
          ? _durations.length
          : ready < 0
              ? null
              : ready,
      choiceAt: (index) => (title: title(index), detail: null),
      onSelected: _chooseDuration,
      minMenuWidth: 180,
      // All choices, so that Other is not hidden below the edge.
      maxMenuHeight: 48.0 * (_durations.length + 1),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (usesLargeText(context)) ...[
          startField,
          const SizedBox(height: 12),
          durationField,
        ] else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: startField),
              const SizedBox(width: 12),
              Expanded(child: durationField),
            ],
          ),
        if (widget.startError case final error?) MenuFieldMessage(error),
        if (_isTyped) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('durationMinutesField'),
            controller: _minutes,
            focusNode: _minutesFocus,
            keyboardType: TextInputType.number,
            inputFormatters: [
              // Arabic keyboards type Arabic digits.
              TextInputFormatter.withFunction((_, value) =>
                  value.copyWith(text: withAsciiDigits(value.text))),
              FilteringTextInputFormatter.digitsOnly,
            ],
            decoration: InputDecoration(
              labelText: rtl ? 'المدة بالدقائق' : 'Duration in minutes',
              errorText: widget.durationError,
              errorMaxLines: 4,
            ),
            onChanged: widget.onDurationChanged,
          ),
        ],
        if (start != null && minutes != null)
          Semantics(
            // Silent while the number is typed.
            liveRegion: !_isTyped,
            child: MenuFieldMessage(_endText(start, minutes, rtl),
                key: const Key('planEnd'), isError: false),
          ),
      ],
    );
  }
}
