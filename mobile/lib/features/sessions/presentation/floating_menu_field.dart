import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:halaqaty_mobile/features/progress/presentation/progress_layout.dart';

/// One choice of a [FloatingMenuField].
typedef MenuChoice = ({String title, String? detail});

/// A field that opens a small scrolling menu over the form.
///
/// A tap anywhere else closes the menu and still does its own job, so the
/// room's microphone button answers the first tap (XF-005). Flutter's own
/// dropdowns either take that tap or can cover the button.
class FloatingMenuField extends StatefulWidget {
  const FloatingMenuField({
    super.key,
    required this.label,
    required this.value,
    this.semanticValue,
    required this.itemCount,
    required this.selectedIndex,
    this.initialIndex = 0,
    required this.choiceAt,
    required this.onSelected,
    this.isDetailBelow = false,
    this.searchLabel,
    this.matches,
    this.lastChoiceLabel,
    this.unavailable,
    this.isEnabled = true,
    this.hasError = false,
    this.rowTextScaler,
    this.minMenuWidth = 0,
    this.maxMenuHeight = 250,
  }) : assert((searchLabel == null) == (matches == null));

  final String label;
  final String value;

  /// What a screen reader says instead of a [value] that is only a sign.
  final String? semanticValue;
  final int itemCount;

  /// The menu opens at this choice.
  final int? selectedIndex;

  /// Where the menu opens while nothing is selected.
  final int initialIndex;
  final MenuChoice Function(int index) choiceAt;
  final ValueChanged<int> onSelected;

  /// Puts each detail on its own line, for details too long to share one.
  final bool isDetailBelow;

  /// Adds a search field, which keeps the choices that [matches] accepts.
  final String? searchLabel;
  final bool Function(String query, int index)? matches;

  /// Keeps a shortcut to the last choice above a long list.
  final String? lastChoiceLabel;

  /// Replaces the choices while they cannot be offered.
  final Widget? unavailable;

  final bool isEnabled;

  /// Draws the error border. The message itself goes below the field.
  final bool hasError;

  /// Set when fields share a narrow row: the closed field is tighter, keeps to
  /// one line, and uses this text size. The open menu keeps the full size.
  final TextScaler? rowTextScaler;

  /// The width the choices need when that is more than the field's own.
  final double minMenuWidth;

  /// Raised for a short list that should show whole where there is room.
  final double maxMenuHeight;

  /// What a field in a shared row takes beside its text.
  static const double rowChrome = 2 * _rowPadding + _rowIconSize;

  /// Whether Back closes an open menu instead of leaving its page.
  ///
  /// A blocked pop reaches every [PopScope] on the page, in no promised order,
  /// so a page that acts on one must ask this first.
  static bool get takesBack => FloatingMenuFieldState._takesBack;

  @override
  State<FloatingMenuField> createState() => FloatingMenuFieldState();
}

const _gap = 4.0;
const _rowPadding = 7.0;
const _rowIconSize = 18.0;

/// Below this, a menu looks for room elsewhere, and scrolls as one piece.
const _comfortableHeight = 200.0;

class FloatingMenuFieldState extends State<FloatingMenuField>
    with WidgetsBindingObserver {
  /// The only menu that may be open.
  static FloatingMenuFieldState? _openField;
  static bool _takesBack = false;

  final _menu = OverlayPortalController();
  final _focus = FocusNode();
  ValueNotifier<bool>? _formScrolling;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (!_menu.isShowing) return;
    // The keyboard takes the menu's room away, once the form has moved.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_menu.isShowing) return;
      _makeRoom();
      setState(() {});
    });
  }

  void open() {
    if (_menu.isShowing) return;
    // A screen reader or a keyboard opens this one without a tap outside.
    _openField?._close();
    _openField = this;
    _takesBack = true;
    HardwareKeyboard.instance.addHandler(_closeOnEscape);
    _makeRoom();
    // A moving form could bring its menu over the microphone button.
    _formScrolling = Scrollable.maybeOf(context)?.position.isScrollingNotifier
      ?..addListener(_close);
    setState(_menu.show);
  }

  void _close({bool returnsFocus = false}) {
    if (!_menu.isShowing) return;
    _release();
    setState(_menu.hide);
    if (returnsFocus) _focus.requestFocus();
  }

  void _release() {
    _formScrolling?.removeListener(_close);
    _formScrolling = null;
    HardwareKeyboard.instance.removeHandler(_closeOnEscape);
    if (_openField != this) return;
    _openField = null;
    // The page may hear about the same Back after this menu has closed.
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _takesBack = _openField != null);
  }

  /// Only dialogs turn Escape into Back, and the focus may be elsewhere.
  bool _closeOnEscape(KeyEvent event) {
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape) {
      return false;
    }
    _close(returnsFocus: true);
    return true;
  }

  void _select(int index) {
    _close(returnsFocus: true);
    widget.onSelected(index);
  }

  /// Scrolls the field to the top of the form when neither side has room.
  void _makeRoom() {
    final field = context.findRenderObject()! as RenderBox;
    final overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final (:above, :below) = _roomAround(
        field.localToGlobal(Offset.zero, ancestor: overlay) & field.size,
        overlay.size);
    if (max(above, below) < _comfortableHeight) {
      Scrollable.ensureVisible(context);
    }
  }

  ({double above, double below}) _roomAround(Rect field, Size overlay) {
    final view = View.of(context);
    // Dialogs hide the keyboard from MediaQuery, so ask the view.
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    // What scrolls starts under the microphone button.
    final form =
        Scrollable.maybeOf(context)?.context.findRenderObject() as RenderBox?;
    final formTop = form
            ?.localToGlobal(Offset.zero,
                ancestor: Overlay.of(context).context.findRenderObject())
            .dy ??
        0;
    return (
      above: field.top - _gap - formTop,
      below: overlay.height - keyboard - 8 - field.bottom - _gap,
    );
  }

  Widget _placeMenu(BuildContext context, OverlayChildLayoutInfo layout) {
    final field = MatrixUtils.transformRect(
        layout.childPaintTransform, Offset.zero & layout.childSize);
    final (:above, :below) = _roomAround(field, layout.overlaySize);
    final hasRoom = max(above, below) >= _comfortableHeight;
    final opensDown = below >= _comfortableHeight || below >= above;
    // Without room on either side, the menu covers its own field.
    final top = !hasRoom
        ? field.top - _gap - above
        : opensDown
            ? field.bottom + _gap
            : null;
    final height = !hasRoom
        ? above + field.height + 2 * _gap + below
        : opensDown
            ? below
            : above;
    final width = min(
      max(field.width,
          widget.searchLabel == null ? widget.minMenuWidth : 260.0),
      layout.overlaySize.width - 16,
    );
    final start = Directionality.of(context) == TextDirection.rtl
        ? field.right - width
        : field.left;
    // The layout builder gives its child the whole overlay.
    return Stack(
      children: [
        Positioned(
          left: start.clamp(8.0, layout.overlaySize.width - 8 - width),
          top: top,
          bottom:
              top == null ? layout.overlaySize.height - field.top + _gap : null,
          width: width,
          child: ConstrainedBox(
            constraints: BoxConstraints(
                maxHeight: height.clamp(0.0, widget.maxMenuHeight)),
            child: TapRegion(
              groupId: this,
              child: _Menu(field: widget, onSelected: _select),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isOpen = _menu.isShowing;
    return PopScope(
      // Back and a tap beside the dialog close only the menu.
      canPop: !isOpen,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close(returnsFocus: true);
      },
      child: TapRegion(
        groupId: this,
        // On release, so that tap still finds the menu open and spares the
        // dialog behind it.
        onTapUpOutside: (_) => _close(),
        child: OverlayPortal.overlayChildLayoutBuilder(
          controller: _menu,
          overlayChildBuilder: _placeMenu,
          child: Semantics(
            container: true,
            button: true,
            enabled: widget.isEnabled,
            expanded: isOpen,
            label: widget.label,
            value: widget.semanticValue ?? widget.value,
            child: MenuFieldFace(
              label: widget.label,
              value: widget.value,
              icon: isOpen ? Icons.expand_less : Icons.expand_more,
              isActive: isOpen,
              hasError: widget.hasError,
              rowTextScaler: widget.rowTextScaler,
              focusNode: _focus,
              onTap: !widget.isEnabled
                  ? null
                  : isOpen
                      ? _close
                      : open,
            ),
          ),
        ),
      ),
    );
  }
}

/// How a closed [FloatingMenuField] looks, for other fields beside one.
///
/// It hides its text from screen readers, so its parent names it.
class MenuFieldFace extends StatelessWidget {
  const MenuFieldFace({
    super.key,
    required this.label,
    required this.value,
    required this.icon,
    required this.onTap,
    this.isActive = false,
    this.hasError = false,
    this.rowTextScaler,
    this.focusNode,
  });

  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;
  final bool isActive;
  final bool hasError;

  /// See [FloatingMenuField.rowTextScaler].
  final TextScaler? rowTextScaler;
  final FocusNode? focusNode;

  Widget _text(String text, TextStyle? style) => switch (rowTextScaler) {
        null => Text(text, style: style),
        final scaler => _OneLine(text, style: style, textScaler: scaler),
      };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isInRow = rowTextScaler != null;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: isActive
            ? BorderSide(color: scheme.primary, width: 2)
            : BorderSide(color: hasError ? scheme.error : scheme.outline),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        focusNode: focusNode,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: EdgeInsets.symmetric(
                horizontal: isInRow ? _rowPadding : 12, vertical: 6),
            child: Row(
              spacing: isInRow ? 0 : 4,
              children: [
                Expanded(
                  child: ExcludeSemantics(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _text(
                            label,
                            theme.textTheme.bodySmall
                                ?.copyWith(color: scheme.onSurfaceVariant)),
                        _text(value, theme.textTheme.titleMedium),
                      ],
                    ),
                  ),
                ),
                Icon(icon,
                    size: isInRow ? _rowIconSize : null,
                    color: scheme.onSurfaceVariant),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A line of help, or an error a screen reader announces, under a field.
class MenuFieldMessage extends StatelessWidget {
  const MenuFieldMessage(this.text, {super.key, this.isError = true});

  final String text;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      liveRegion: isError,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: Text(
          text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: isError
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _Menu extends StatefulWidget {
  const _Menu({required this.field, required this.onSelected});

  final FloatingMenuField field;
  final ValueChanged<int> onSelected;

  @override
  State<_Menu> createState() => _MenuState();
}

class _MenuState extends State<_Menu> {
  // Keeps the search focused when the keyboard changes the menu's layout.
  final _searchField = GlobalKey();
  ScrollController? _scroll;
  String _query = '';

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  void _search(String query) {
    setState(() => _query = query);
    if (_scroll case final scroll? when scroll.hasClients) scroll.jumpTo(0);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final field = widget.field;
    return Material(
      color: scheme.surface,
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(builder: (context, constraints) {
        if (field.unavailable case final unavailable?) {
          return SingleChildScrollView(child: unavailable);
        }
        final isTight = constraints.maxHeight < _comfortableHeight;
        final content = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (field.searchLabel case final label?)
              Padding(
                key: _searchField,
                padding: const EdgeInsets.all(6),
                child: TextField(
                  key: const Key('menuSearch'),
                  onChanged: _search,
                  autocorrect: false,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: usesLargeText(context)
                        ? (rtl ? 'ابحث' : 'Search')
                        : label,
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
              ),
            if (field.lastChoiceLabel case final label?) ...[
              _row(context, field.itemCount - 1, (title: label, detail: null),
                  key: const Key('menuLast'), isShortcut: true),
              const Divider(height: 1),
            ],
            if (isTight)
              _choices(context, scrolls: false)
            else
              Flexible(child: _choices(context)),
          ],
        );
        return isTight ? SingleChildScrollView(child: content) : content;
      }),
    );
  }

  Widget _choices(BuildContext context, {bool scrolls = true}) {
    final field = widget.field;
    final indexes = [
      for (var index = 0; index < field.itemCount; index++)
        if (field.matches?.call(_query, index) ?? true) index,
    ];
    if (indexes.isEmpty) {
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Text(rtl ? 'لا توجد نتائج' : 'No results'),
        ),
      );
    }
    final extent = _rowHeight(context);
    Widget choice(BuildContext context, int position) {
      final index = indexes[position];
      return _row(context, index, field.choiceAt(index),
          key: Key('menuChoice-$index'));
    }

    if (!scrolls) {
      return ListView.builder(
        primary: false,
        physics: const NeverScrollableScrollPhysics(),
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        itemExtent: extent,
        itemCount: indexes.length,
        itemBuilder: choice,
      );
    }
    // Shows the choice before the selected one too, so the list looks long.
    final scroll = _scroll ??= ScrollController(
        initialScrollOffset:
            max(0, (field.selectedIndex ?? field.initialIndex) - 1) * extent);
    return Scrollbar(
      controller: scroll,
      thumbVisibility: true,
      child: ListView.builder(
        controller: scroll,
        padding: EdgeInsets.zero,
        shrinkWrap: true,
        itemExtent: extent,
        itemCount: indexes.length,
        itemBuilder: choice,
      ),
    );
  }

  bool _isStacked(BuildContext context) =>
      widget.field.isDetailBelow || usesLargeText(context);

  /// Rows share one height, so a long list opens at its selected choice
  /// without building the rows before it.
  double _rowHeight(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final hasDetail = widget.field.choiceAt(0).detail != null;
    return max(
      48,
      scaler.scale(26) +
          (hasDetail && _isStacked(context) ? scaler.scale(22) : 0) +
          12,
    );
  }

  Widget _row(BuildContext context, int index, MenuChoice choice,
      {required Key key, bool isShortcut = false}) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isSelected = !isShortcut && index == widget.field.selectedIndex;
    final title = _OneLine(
      choice.title,
      style: theme.textTheme.bodyLarge?.copyWith(
        color: isSelected
            ? scheme.onPrimary
            : isShortcut
                ? scheme.primary
                : scheme.onSurface,
      ),
    );
    final detail = choice.detail == null
        ? null
        : _OneLine(
            choice.detail!,
            style: theme.textTheme.bodySmall?.copyWith(
                color: isSelected ? scheme.onPrimary : scheme.onSurfaceVariant),
          );
    return MergeSemantics(
      key: key,
      child: Semantics(
        button: true,
        selected: isShortcut ? null : isSelected,
        inMutuallyExclusiveGroup: !isShortcut,
        child: Ink(
          color: isSelected ? scheme.primary : null,
          child: InkWell(
            autofocus: isSelected,
            onTap: () => widget.onSelected(index),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: detail == null || _isStacked(context)
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [title, if (detail != null) detail],
                      )
                    : Row(
                        spacing: 8,
                        children: [Expanded(child: title), detail],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Shrinks text that is too wide for its row instead of cutting it.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text, {required this.style, this.textScaler});

  final String text;
  final TextStyle? style;
  final TextScaler? textScaler;

  @override
  Widget build(BuildContext context) => FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerStart,
        child: Text(text, style: style, textScaler: textScaler, maxLines: 1),
      );
}
