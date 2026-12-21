/// Replaces Arabic and Persian digits with 0 to 9, keeping the length.
String withAsciiDigits(String text) => text.replaceAllMapped(
    RegExp('[٠-٩۰-۹]'), (digit) => '${digit[0]!.runes.single & 0xF}');
