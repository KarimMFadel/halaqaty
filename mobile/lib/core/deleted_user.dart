import 'package:flutter/material.dart';

/// What a history screen shows for a person erased without a kept name: the
/// server sends null for their ID and name (FR-056).
String deletedUserName({required bool rtl}) =>
    rtl ? 'مستخدم محذوف' : 'Deleted user';

/// The name the server sends for a person who gave no name.
const serverMemberName = 'Member';

/// What a screen shows for a person who gave no name.
String memberName({required bool rtl}) => rtl ? 'عضو' : 'Member';

/// [name] as shown in the current language: the server's English "Member"
/// for a person who gave no name becomes «عضو» on Arabic screens.
String localizedPersonName(String name, {required bool rtl}) =>
    name == serverMemberName ? memberName(rtl: rtl) : name;

/// [name] in the current language, or the deleted-user label when the server
/// sent none.
String nameOrDeletedUser(String? name, {required bool rtl}) => name == null
    ? deletedUserName(rtl: rtl)
    : localizedPersonName(name, rtl: rtl);

/// The deleted-user label in muted text with a plain person icon. It is never
/// a link and shows no initial or picture.
class DeletedUserLabel extends StatelessWidget {
  const DeletedUserLabel({super.key, this.style});

  /// Text style to match the name it replaces; muted color is always applied.
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final label =
        deletedUserName(rtl: Directionality.of(context) == TextDirection.rtl);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.person_outline, size: 18, color: muted),
        const SizedBox(width: 4),
        Flexible(
          child: Text(label,
              style: (style ?? theme.textTheme.bodyMedium)
                  ?.copyWith(color: muted)),
        ),
      ]),
    );
  }
}

/// [name] as plain text in the current language, or the muted deleted-user label without its icon, for
/// rows whose leading badge already shows a plain person icon.
class PersonNameText extends StatelessWidget {
  const PersonNameText(this.name, {super.key, this.style});

  /// Null for a person erased without a kept name.
  final String? name;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    if (name case final name?) {
      return Text(localizedPersonName(name, rtl: rtl), style: style);
    }
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Text(
      deletedUserName(rtl: rtl),
      style: (style ?? const TextStyle()).copyWith(color: muted),
    );
  }
}
