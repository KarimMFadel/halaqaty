/// The title the server stores for a session nobody named.
const defaultSessionTitle = 'Circle Session';

const _defaultSessionTitleAr = 'جلسة الحلقة';

/// [title] in the current language: a session nobody named reads as the
/// default title of that language, and a title someone wrote stays as it is.
String localizedSessionTitle(String title, {required bool rtl}) =>
    rtl && title == defaultSessionTitle ? _defaultSessionTitleAr : title;

/// The title to store for what a form holds. An empty title and the default of
/// either language are stored as the server default, so every member reads it
/// in their own language.
String storedSessionTitle(String text) {
  final title = text.trim();
  return title.isEmpty || title == _defaultSessionTitleAr
      ? defaultSessionTitle
      : title;
}
