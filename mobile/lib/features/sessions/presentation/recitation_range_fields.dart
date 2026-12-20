import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/labeled_number_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// Both ends of a range, typed by hand.
class RecitationRangeFields extends StatefulWidget {
  const RecitationRangeFields({
    super.key,
    required this.initialRange,
    required this.onChanged,
    this.fillsWholeSurah = false,
    this.onPickDivision,
  });

  final RecitationRange initialRange;

  /// Receives null while the fields do not hold a possible range.
  final ValueChanged<RecitationRange?> onChanged;

  /// Whether choosing a Surah also fills its Ayahs, so assigning one Surah
  /// takes one number. Leave it off when recording what was recited, where a
  /// filled end would claim Ayahs nobody read.
  final bool fillsWholeSurah;

  /// Offers the optional division picker, which fills both ends.
  final Future<RecitationRange?> Function()? onPickDivision;

  @override
  State<RecitationRangeFields> createState() => _RecitationRangeFieldsState();
}

class _RecitationRangeFieldsState extends State<RecitationRangeFields> {
  final _surah = TextEditingController();
  final _fromAyah = TextEditingController();
  final _endSurah = TextEditingController();
  final _toAyah = TextEditingController();

  /// True until the teacher chooses another end Surah.
  late bool _endFollowsStart;

  @override
  void initState() {
    super.initState();
    _fill(widget.initialRange);
  }

  @override
  void dispose() {
    for (final controller in [_surah, _fromAyah, _endSurah, _toAyah]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _fill(RecitationRange range) {
    _endFollowsStart = range.surahId == range.toSurahId;
    _surah.text = '${range.surahId}';
    _fromAyah.text = '${range.fromAyah}';
    _endSurah.text = '${range.toSurahId}';
    _toAyah.text = '${range.toAyah}';
  }

  Future<void> _pickDivision() async {
    final range = await widget.onPickDivision!();
    if (range == null || !mounted) return;
    _fill(range);
    _report();
  }

  void _startSurahChanged() {
    final start = _surahIn(_surah);
    final end = _surahIn(_endSurah);
    if (widget.fillsWholeSurah &&
        start != null &&
        (_endFollowsStart || end == null || end < start)) {
      // Not the start Surah itself: setting a field loses its cursor.
      _fromAyah.text = '1';
      _endSurah.text = '$start';
      _toAyah.text = '${_ayahCount(start)}';
      _endFollowsStart = true;
    }
    _report();
  }

  void _endSurahChanged() {
    final end = _surahIn(_endSurah);
    if (widget.fillsWholeSurah && end != null) {
      _endFollowsStart = end == _surahIn(_surah);
      _toAyah.text = '${_ayahCount(end)}';
    }
    _report();
  }

  void _report() {
    setState(() {});
    widget.onChanged(_problem == null
        ? (
            surahId: _surahIn(_surah)!,
            fromAyah: int.parse(_fromAyah.text),
            toSurahId: _surahIn(_endSurah)!,
            toAyah: int.parse(_toAyah.text),
          )
        : null);
  }

  /// Why the fields cannot be a range, or null when they can.
  ({String arabic, String english})? get _problem {
    final start = _surahIn(_surah);
    final end = _surahIn(_endSurah);
    if (start == null || end == null) {
      return (
        arabic: SessionUiLabels.invalidSurah,
        english: 'Surah number must be between 1 and 114',
      );
    }
    final from = int.tryParse(_fromAyah.text) ?? 0;
    final to = int.tryParse(_toAyah.text) ?? 0;
    if (from <= 0 || to <= 0) {
      return (
        arabic: SessionUiLabels.invalidAyah,
        english: 'Ayah numbers must be positive',
      );
    }
    if (end < start) {
      return (
        arabic: SessionUiLabels.invalidSurahOrder,
        english: 'The end surah must not come before the start',
      );
    }
    for (final (surah, ayah) in [(start, from), (end, to)]) {
      if (ayah > _ayahCount(surah)) {
        final count = _ayahCount(surah);
        return (
          arabic: 'عدد آيات سورة ${surahName(surah, rtl: true)}: $count',
          english: '${surahName(surah, rtl: false)} has $count ayahs',
        );
      }
    }
    if (start == end && from > to) {
      return (
        arabic: SessionUiLabels.invalidAyahRange,
        english: 'From ayah must not exceed to ayah',
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final problem = _problem;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.onPickDivision != null)
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              key: const Key('roundDivisionPicker'),
              onPressed: _pickDivision,
              icon: const Icon(Icons.menu_book_outlined),
              label: Text(rtl
                  ? SessionUiLabels.pickDivision
                  : "Pick by Juz, Hizb, or Rub'"),
            ),
          ),
        _FieldPair(
          LabeledNumberField(
            label: rtl ? SessionUiLabels.surahNumber : 'Surah number',
            controller: _surah,
            helper: _nameIn(_surah, rtl),
            onChanged: (_) => _startSurahChanged(),
          ),
          LabeledNumberField(
            label: rtl ? SessionUiLabels.fromAyah : 'From ayah',
            controller: _fromAyah,
            onChanged: (_) => _report(),
          ),
        ),
        const SizedBox(height: 8),
        _FieldPair(
          LabeledNumberField(
            label: rtl ? SessionUiLabels.endSurahNumber : 'End surah number',
            controller: _endSurah,
            helper: _nameIn(_endSurah, rtl),
            onChanged: (_) => _endSurahChanged(),
          ),
          LabeledNumberField(
            label: rtl ? SessionUiLabels.toAyah : 'To ayah',
            controller: _toAyah,
            onChanged: (_) => _report(),
          ),
        ),
        if (problem != null)
          Semantics(
            container: true,
            excludeSemantics: true,
            liveRegion: true,
            label: rtl ? problem.arabic : problem.english,
            child: Text(
              rtl ? problem.arabic : problem.english,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }
}

/// What the student recited, prefilled with the round. It stays one line until
/// the teacher wants to change it.
class RecitedRangeEditor extends StatefulWidget {
  const RecitedRangeEditor({
    super.key,
    required this.assignedRange,
    required this.onChanged,
  });

  final RecitationRange assignedRange;
  final ValueChanged<RecitationRange?> onChanged;

  @override
  State<RecitedRangeEditor> createState() => _RecitedRangeEditorState();
}

class _RecitedRangeEditorState extends State<RecitedRangeEditor> {
  bool _isEditing = false;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(rtl ? 'ما تلاه الطالب' : 'What the student recited',
            style: textTheme.titleSmall),
        if (_isEditing)
          RecitationRangeFields(
            initialRange: widget.assignedRange,
            onChanged: widget.onChanged,
          )
        else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(widget.assignedRange.text(rtl: rtl),
                  style: textTheme.bodyLarge),
              TextButton(
                key: const Key('recitedRangeEdit'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () => setState(() => _isEditing = true),
                child: Text(
                  rtl ? 'تعديل' : 'Change',
                  semanticsLabel: rtl
                      ? 'تعديل ما تلاه الطالب'
                      : 'Change what the student recited',
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// A Surah and its Ayah side by side, or stacked with large text.
class _FieldPair extends StatelessWidget {
  const _FieldPair(this.surah, this.ayah);

  final Widget surah;
  final Widget ayah;

  @override
  Widget build(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(10) > 13
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [surah, ayah],
            )
          : Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 16,
              children: [Expanded(child: surah), Expanded(child: ayah)],
            );
}

int? _surahIn(TextEditingController field) =>
    switch (int.tryParse(field.text)) {
      final id? when id >= 1 && id <= quranSurahs.length => id,
      _ => null,
    };

String? _nameIn(TextEditingController field, bool rtl) =>
    switch (_surahIn(field)) {
      null => null,
      final id => surahName(id, rtl: rtl),
    };

int _ayahCount(int surahId) => quranSurahs[surahId - 1].ayahCount;
