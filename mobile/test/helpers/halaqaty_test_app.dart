import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:halaqaty_mobile/core/theme/halaqaty_theme.dart';

/// A [MaterialApp] that always carries the app's real light and dark themes.
///
/// Device journeys must use it instead of a bare [MaterialApp], which shows
/// Flutter's default purple. Without [brightness] it follows the device, as
/// the real app does.
class HalaqatyTestApp extends StatelessWidget {
  const HalaqatyTestApp({
    super.key,
    this.home,
    this.routes = const {},
    this.initialRoute,
    this.builder,
    this.brightness,
  })  : routerConfig = null,
        locale = null;

  const HalaqatyTestApp.router({
    super.key,
    required RouterConfig<Object> this.routerConfig,
    this.builder,
    this.brightness,
    this.locale,
  })  : home = null,
        routes = const {},
        initialRoute = null;

  final Widget? home;
  final Map<String, WidgetBuilder> routes;
  final String? initialRoute;
  final RouterConfig<Object>? routerConfig;
  final TransitionBuilder? builder;

  /// The language of the app. A screen reader takes its direction from it.
  final Locale? locale;

  /// Forces one appearance; null follows the device setting.
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final theme = halaqatyLightTheme();
    final darkTheme = halaqatyDarkTheme();
    final themeMode = switch (brightness) {
      Brightness.light => ThemeMode.light,
      Brightness.dark => ThemeMode.dark,
      null => ThemeMode.system,
    };
    final router = routerConfig;
    if (router != null) {
      return MaterialApp.router(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: darkTheme,
        themeMode: themeMode,
        builder: builder,
        routerConfig: router,
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
      );
    }
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: darkTheme,
      themeMode: themeMode,
      builder: builder,
      routes: routes,
      initialRoute: initialRoute,
      home: home,
    );
  }
}
