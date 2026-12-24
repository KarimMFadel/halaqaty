import 'package:halaqaty_mobile/core/quran/recitation_range.dart';

/// Where people write to the Halaqaty team. Empty until there is an address.
const supportEmail = String.fromEnvironment('SUPPORT_EMAIL');

/// How to object to a warning or a closure (F-022).
String objectionText({required bool rtl, String email = supportEmail}) {
  if (email.isEmpty) {
    return rtl
        ? 'إذا كان القرار غير صحيح في رأيك، فيمكنك الاعتراض عليه بمراسلة فريق حلقتي خلال 30 يومًا من تاريخه.'
        : 'If you think this decision is wrong, you can object by writing to the Halaqaty team within 30 days of its date.';
  }
  final address = isolatedName(email);
  return rtl
      ? 'إذا كان القرار غير صحيح في رأيك، فيمكنك الاعتراض عليه خلال 30 يومًا من تاريخه برسالة إلى $address.'
      : 'If you think this decision is wrong, you can object within 30 days of its date by email to $address.';
}
