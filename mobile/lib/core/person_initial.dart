import 'package:flutter/material.dart';

/// A round badge with the first letter of [name], shown where a profile
/// picture would be: the first release has no pictures (F-001 T157). A person
/// erased without a kept name (null) gets a plain person icon, as in
/// [DeletedUserLabel]. The name is always shown next to it, so the badge is
/// hidden from screen readers.
class PersonInitial extends StatelessWidget {
  const PersonInitial(this.name, {super.key, this.radius = 20});

  final String? name;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final trimmed = name?.trim() ?? '';
    return ExcludeSemantics(
      child: CircleAvatar(
        radius: radius,
        backgroundColor: scheme.brightness == Brightness.dark
            ? scheme.primaryContainer
            : Color.alphaBlend(
                scheme.primary.withValues(alpha: 0.1), scheme.surface),
        foregroundColor: scheme.primary,
        child: trimmed.isEmpty
            ? Icon(Icons.person_outline, size: radius)
            : Text(trimmed.characters.first.toUpperCase()),
      ),
    );
  }
}
