import 'package:flutter/material.dart';

typedef HomeEntry = ({String label, VoidCallback onOpen});

/// Something to press that has one page for each entry. One entry opens at
/// once; several open a small menu that closes on a tap outside it.
class HomeMenu extends StatelessWidget {
  const HomeMenu({super.key, required this.entries, required this.builder});

  final List<HomeEntry> entries;
  final Widget Function(BuildContext context, VoidCallback? open) builder;

  @override
  Widget build(BuildContext context) {
    if (entries.isEmpty) return builder(context, null);
    if (entries case [final only]) return builder(context, only.onOpen);
    return MenuAnchor(
      menuChildren: [
        for (final entry in entries)
          MenuItemButton(
            onPressed: entry.onOpen,
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: 48,
                maxWidth: MediaQuery.sizeOf(context).width - 64,
              ),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                widthFactor: 1,
                heightFactor: 1,
                child: Text(entry.label),
              ),
            ),
          ),
      ],
      builder: (context, menu, _) =>
          builder(context, () => menu.isOpen ? menu.close() : menu.open()),
    );
  }
}
