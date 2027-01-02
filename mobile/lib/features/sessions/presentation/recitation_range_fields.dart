import 'package:flutter/material.dart';
import 'package:halaqaty_mobile/core/quran/quran_surahs.dart';
import 'package:halaqaty_mobile/core/quran/recitation_range.dart';
import 'package:halaqaty_mobile/features/progress/domain/quran_divisions.dart';
import 'package:halaqaty_mobile/features/progress/domain/surah_search.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/division_range_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/session_ui_labels.dart';

/// What the teacher chooses a range by.
enum _RangeUnit {
  surah(null),
  juz(DivisionLevel.juz),
  hizb(DivisionLevel.hizb),
  rub(DivisionLevel.rub);

  const _RangeUnit(this.level);

  final DivisionLevel? level;
}

/// Both ends of a range, chosen from menus that only offer a possible range.
class RecitationRangeFields extends StatefulWidget {
  const RecitationRangeFields({
    super.key,
    required this.initialRange,
    required this.onChanged,
    required this.isAssigning,
  });

  /// Where the fields start. When assigning, they follow a later value until
  /// the teacher touches them, since it may depend on what is still loading.
  final RecitationRange initialRange;

  /// Receives null while the last Ayah is not chosen yet.
  final ValueChanged<RecitationRange?> onChanged;

  /// Whether this sets a round. Then a whole Surah, Juz, Hizb, or Rub' takes
  /// one choice. When recording what was recited, nothing fills the end in,
  /// since that would claim Ayahs nobody read.
  final bool isAssigning;

  @override
  State<RecitationRangeFields> createState() => _RecitationRangeFieldsState();
}

class _RecitationRangeFieldsState extends State<RecitationRangeFields> {
  final _divisionMenu = GlobalKey<FloatingMenuFieldState>();
  final _endSurahMenu = GlobalKey<FloatingMenuFieldState>();
  final _toAyahMenu = GlobalKey<FloatingMenuFieldState>();

  var _unit = _RangeUnit.surah;
  late int _surah;
  late int _fromAyah;
  late int _endSurah;
  late int? _toAyah;

  /// Whether the end Surah has its own field.
  late bool _showsEndSurah;

  bool _isTouched = false;

  @override
  void initState() {
    super.initState();
    _fill(widget.initialRange);
    if (!widget.isAssigning) _openNext(_toAyahMenu);
  }

  @override
  void didUpdateWidget(RecitationRangeFields oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isAssigning && !_isTouched) _fill(widget.initialRange);
  }

  RecitationRange? get _range => switch (_toAyah) {
        null => null,
        final toAyah => (
            surahId: _surah,
            fromAyah: _fromAyah,
            toSurahId: _endSurah,
            toAyah: toAyah,
          ),
      };

  void _fill(RecitationRange range) {
    _surah = range.surahId;
    _fromAyah = range.fromAyah;
    _endSurah = range.toSurahId;
    _toAyah = range.toAyah;
    _showsEndSurah = _surah != _endSurah;
  }

  void _change(VoidCallback change) {
    _isTouched = true;
    setState(change);
    widget.onChanged(_range);
  }

  /// Opens a menu once its field is in place.
  void _openNext(GlobalKey<FloatingMenuFieldState> menu) =>
      WidgetsBinding.instance
          .addPostFrameCallback((_) => menu.currentState?.open());

  void _chooseUnit(_RangeUnit unit) {
    setState(() => _unit = unit);
    if (unit.level != null) _openNext(_divisionMenu);
  }

  void _chooseSurah(int surah) => _change(() {
        if (widget.isAssigning) {
          _fill((
            surahId: surah,
            fromAyah: 1,
            toSurahId: surah,
            toAyah: _ayahCount(surah),
          ));
        } else if (surah != _surah) {
          _surah = surah;
          _fromAyah = 1;
          _showsEndSurah = _surah != _endSurah;
        }
      });

  void _chooseFromAyah(int ayah) => _change(() {
        _fromAyah = ayah;
        final toAyah = _toAyah;
        if (_surah == _endSurah && toAyah != null && ayah > toAyah) {
          _toAyah = _ayahCount(_endSurah);
        }
      });

  void _chooseEndSurah(int surah) {
    _change(() {
      _showsEndSurah = surah != _surah;
      if (surah == _endSurah) return;
      _endSurah = surah;
      _toAyah = widget.isAssigning ? _ayahCount(surah) : null;
    });
    if (_toAyah == null) _openNext(_toAyahMenu);
  }

  void _showEndSurah() {
    _change(() => _showsEndSurah = true);
    _openNext(_endSurahMenu);
  }

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final level = _unit.level;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        if (widget.isAssigning)
          ProgressSegments(
            name: rtl ? 'طريقة الاختيار' : 'Choose by',
            keyPrefix: 'rangeUnit',
            labels: {
              for (final unit in _RangeUnit.values)
                unit: switch (unit) {
                  _RangeUnit.surah => rtl ? 'سورة' : 'Surah',
                  _RangeUnit.juz => rtl ? 'جزء' : 'Juz',
                  _RangeUnit.hizb => rtl ? 'حزب' : 'Hizb',
                  _RangeUnit.rub => rtl ? 'ربع' : "Rub'",
                },
            },
            selected: _unit,
            onSelected: _chooseUnit,
            largeTextColumns: 2,
          ),
        if (level != null)
          DivisionRangeField(
            menuKey: _divisionMenu,
            level: level,
            range: _range,
            onSelected: (range) => _change(() => _fill(range)),
          )
        else
          ..._surahFields(rtl),
        Semantics(
          container: true,
          liveRegion: true,
          child: Text(
            switch (_range) {
              null => rtl
                  ? 'اختر الآية التي توقف عندها الطالب'
                  : 'Choose the Ayah the student stopped at',
              final range when widget.isAssigning =>
                '${rtl ? 'النطاق' : 'Range'}: ${range.text(rtl: rtl)}',
              final range => range.text(rtl: rtl),
            },
            key: const Key('chosenRange'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
      ],
    );
  }

  List<Widget> _surahFields(bool rtl) {
    final isOneSurah = _surah == _endSurah;
    final surah = _SurahMenu(
      key: const Key('rangeSurah'),
      label: _showsEndSurah
          ? (rtl ? 'من سورة' : 'From Surah')
          : (rtl ? SessionUiLabels.surah : 'Surah'),
      selected: _surah,
      first: 1,
      last: widget.isAssigning ? quranSurahs.length : _endSurah,
      onSelected: _chooseSurah,
    );
    final fromAyah = _AyahMenu(
      key: const Key('rangeFromAyah'),
      label: rtl ? SessionUiLabels.fromAyah : 'From Ayah',
      selected: _fromAyah,
      first: 1,
      // A recited end never moves, so the start stays before it.
      last: widget.isAssigning || !isOneSurah
          ? _ayahCount(_surah)
          : _toAyah ?? _ayahCount(_surah),
      onSelected: _chooseFromAyah,
    );
    final toAyah = _AyahMenu(
      key: const Key('rangeToAyah'),
      menuKey: _toAyahMenu,
      label: rtl ? SessionUiLabels.toAyah : 'To Ayah',
      selected: _toAyah,
      first: isOneSurah ? _fromAyah : 1,
      last: _ayahCount(_endSurah),
      onSelected: (ayah) => _change(() => _toAyah = ayah),
      hasLastShortcut: true,
    );
    if (_showsEndSurah) {
      final endSurah = _SurahMenu(
        key: const Key('rangeEndSurah'),
        menuKey: _endSurahMenu,
        label: rtl ? 'إلى سورة' : 'To Surah',
        selected: _endSurah,
        first: _surah,
        last: quranSurahs.length,
        onSelected: _chooseEndSurah,
      );
      return [
        _FieldPair(surah, fromAyah, isFirstWider: true),
        _FieldPair(endSurah, toAyah, isFirstWider: true),
      ];
    }
    return [
      surah,
      _FieldPair(fromAyah, toAyah),
      if (_surah < quranSurahs.length)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const Key('rangeEndsElsewhere'),
            onPressed: _showEndSurah,
            child: Text(rtl ? 'ينتهي في سورة أخرى' : 'Ends in another Surah'),
          ),
        ),
    ];
  }
}

/// Offers the Surahs from [first] to [last].
class _SurahMenu extends StatelessWidget {
  const _SurahMenu({
    super.key,
    this.menuKey,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onSelected,
  });

  final GlobalKey<FloatingMenuFieldState>? menuKey;
  final String label;
  final int selected;
  final int first;
  final int last;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    String nameOf(int surah) =>
        '$surah. ${isolatedName(surahName(surah, rtl: rtl))}';
    return FloatingMenuField(
      key: menuKey,
      label: label,
      value: nameOf(selected),
      itemCount: last - first + 1,
      selectedIndex: selected - first,
      choiceAt: (index) => (
        title: nameOf(first + index),
        detail: '${rtl ? 'آخر آية' : 'Last Ayah'} ${_ayahCount(first + index)}',
      ),
      searchLabel: rtl ? 'ابحث عن سورة' : 'Search Surahs',
      matches: (query, index) => matchesSurah(
        query,
        number: first + index,
        nameArabic: surahName(first + index, rtl: true),
        nameTransliterated: surahName(first + index, rtl: false),
      ),
      onSelected: (index) => onSelected(first + index),
    );
  }
}

/// Offers the Ayahs from [first] to [last].
class _AyahMenu extends StatelessWidget {
  const _AyahMenu({
    super.key,
    this.menuKey,
    required this.label,
    required this.selected,
    required this.first,
    required this.last,
    required this.onSelected,
    this.hasLastShortcut = false,
  });

  final GlobalKey<FloatingMenuFieldState>? menuKey;
  final String label;
  final int? selected;
  final int first;
  final int last;
  final ValueChanged<int> onSelected;
  final bool hasLastShortcut;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return FloatingMenuField(
      key: menuKey,
      label: label,
      value: switch (selected) {
        null => rtl ? 'اختر' : 'Choose',
        final ayah => '$ayah',
      },
      itemCount: last - first + 1,
      selectedIndex: switch (selected) {
        null => null,
        final ayah => ayah - first,
      },
      choiceAt: (index) => (title: '${first + index}', detail: null),
      lastChoiceLabel:
          hasLastShortcut ? '${rtl ? 'آخر آية' : 'Last Ayah'} ($last)' : null,
      onSelected: (index) => onSelected(first + index),
    );
  }
}

/// What the student recited, prefilled with [assignedRange]. It stays one line
/// until the teacher wants to change it.
class RecitedRangeEditor extends StatefulWidget {
  const RecitedRangeEditor({
    super.key,
    required this.assignedRange,
    required this.onChanged,
  });

  final RecitationRange assignedRange;

  /// Receives the shown range once the teacher starts to change it, then every
  /// change.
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
        if (_isEditing) ...[
          Text(rtl ? 'المقروء' : 'Recited', style: textTheme.titleSmall),
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: RecitationRangeFields(
              initialRange: widget.assignedRange,
              onChanged: widget.onChanged,
              isAssigning: false,
            ),
          )
        ] else
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                  '${rtl ? 'المقروء' : 'Recited'}: '
                  '${widget.assignedRange.text(rtl: rtl)}',
                  style: textTheme.bodyMedium),
              TextButton(
                key: const Key('recitedRangeEdit'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: () {
                  setState(() => _isEditing = true);
                  widget.onChanged(widget.assignedRange);
                },
                child: Text(
                  rtl ? 'تغيير' : 'Change',
                  semanticsLabel:
                      rtl ? 'تغيير المقروء' : 'Change what was recited',
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Two fields side by side, or stacked with large text.
class _FieldPair extends StatelessWidget {
  const _FieldPair(this.first, this.second, {this.isFirstWider = false});

  final Widget first;
  final Widget second;
  final bool isFirstWider;

  @override
  Widget build(BuildContext context) => usesLargeText(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [first, second],
        )
      : Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(flex: isFirstWider ? 3 : 1, child: first),
            Expanded(flex: isFirstWider ? 2 : 1, child: second),
          ],
        );
}

int _ayahCount(int surahId) => quranSurahs[surahId - 1].ayahCount;
