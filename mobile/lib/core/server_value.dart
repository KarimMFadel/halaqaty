/// Reads a server value that may be newer than this version of the app.
extension ServerValues<T extends Enum> on List<T> {
  /// The member named [value], or [unknown], so that one new value cannot fail
  /// the list around it.
  T byNameOr(Object? value, T unknown) => asNameMap()[value] ?? unknown;
}

/// Shown in place of a value that only a newer version of the app knows.
String unknownValueLabel(bool rtl) => rtl ? 'غير معروف' : 'Unknown';
