import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// Halaqaty brand color tokens from `docs/engineering/design/DESIGN.md`.
///
/// These are the only color literals allowed in the app; screens must read
/// colors from `Theme.of(context).colorScheme`.
abstract final class HalaqatyColors {
  /// Primary — Islamic Green.
  static const Color primary = Color(0xFF1B7E3C);

  /// Primary light variant for light-mode containers.
  static const Color primaryLight = Color(0xFF4CB368);

  /// Primary dark variant for light-mode focus states.
  static const Color primaryDark = Color(0xFF0F5627);

  /// Text/icons on the light primary container (#4CB368) — 5.83:1.
  static const Color onPrimaryContainerLight = Color(0xFF062B14);

  /// Dark-mode green primary and its readable foreground.
  static const Color darkPrimary = Color(0xFF75CE8D);
  static const Color darkOnPrimary = Color(0xFF102419);
  static const Color darkPrimaryContainer = Color(0xFF383F47);
  static const Color darkOnPrimaryContainer = Color(0xFFF4F5F6);

  /// Secondary — Quranic Gold (accent only, never large fills).
  static const Color secondary = Color(0xFFD4A574);

  /// Secondary light variant.
  static const Color secondaryLight = Color(0xFFE8C8A0);

  // Token amendment 2026-09-22 (UI review, F-019 Wave 2): the
  // secondaryContainer/onSecondaryContainer pairs measured 2.96:1 in both
  // schemes and dark onPrimary 3.34:1 — below the 4.5:1 text-on-fill floor.
  // Dark appearance uses separate roles.

  /// Text/icons on the light secondary container (#E8C8A0) — 8.16:1.
  static const Color onSecondaryContainerLight = Color(0xFF3F2E1B);

  /// Muted gold roles for the dark appearance.
  static const Color darkSecondary = Color(0xFFD6C08A);
  static const Color darkOnSecondary = Color(0xFF302A1F);
  static const Color darkSecondaryContainer = Color(0xFF493F2C);
  static const Color darkOnSecondaryContainer = Color(0xFFE8D8B1);

  // Semantic (light, dark) per DESIGN.md.
  static const Color successLight = Color(0xFF2E7D32);
  static const Color successDark = Color(0xFFA3C58F);
  static const Color warningLight = Color(0xFFF57C00);
  static const Color warningDark = Color(0xFFD6B27B);
  static const Color errorLight = Color(0xFFC62828);
  static const Color errorDark = Color(0xFFF0958C);
  static const Color infoLight = Color(0xFF0277BD);
  static const Color infoDark = Color(0xFF91B9C2);

  // Neutrals (light, dark) per DESIGN.md.
  static const Color surfaceLight = Color(0xFFFFFFFF);
  static const Color surfaceDark = Color(0xFF2A2F35);
  static const Color surfaceVariantLight = Color(0xFFF5F5F5);
  static const Color surfaceVariantDark = Color(0xFF383F47);

  /// Soft green fill for icons, chips, and progress tracks in light mode.
  static const Color softGreenLight = Color(0xFFE3EFE6);
  static const Color backgroundLight = Color(0xFFF8F6F0);
  static const Color backgroundDark = Color(0xFF191B1E);
  static const Color neutralLight = Color(0xFF616161);
  static const Color neutralDark = Color(0xFFC5C9CE);
  static const Color outlineLight = Color(0xFF79747E);
  static const Color outlineDark = Color(0xFF9AA3AC);
  static const Color outlineVariantLight = Color(0xFFCAC7D0);
  static const Color outlineVariantDark = Color(0xFF6A737D);

  /// Home's session block, its inner panel, and the small text on the panel.
  static const Color homeSessionDark = Color(0xFF1B3426);
  static const Color homePanelLight = Color(0xFF1A6A37);
  static const Color homePanelDark = Color(0xFF264A36);
  static const Color goldOnPanel = Color(0xFFFFE2B8);

  /// Care — what deserves attention without being an error.
  static const Color careLight = Color(0xFF955010);
  static const Color careDark = Color(0xFFE5A55C);
  static const Color onCareDark = Color(0xFF241503);

  /// Quiet neutral fill of a chart mark, a switch, and a loading shape.
  static const Color neutralFillLight = Color(0xFFE8E6DF);
  static const Color neutralFillDark = Color(0xFF444B54);

  static const Color onSurfaceLight = Color(0xFF1C1C1E);
  static const Color onSurfaceDark = Color(0xFFF4F5F6);
}

/// Brand fills that Material's color roles do not cover.
extension HalaqatyFills on ColorScheme {
  /// Quiet fill behind icons, chips, and progress tracks.
  Color get softFill => brightness == Brightness.light
      ? HalaqatyColors.softGreenLight
      : surfaceContainerHighest;

  /// Icons and letters on [softFill]: 7.46:1 in light mode, 5.57:1 in dark.
  Color get onSoftFill =>
      brightness == Brightness.light ? HalaqatyColors.primaryDark : primary;

  /// Page and dialog titles.
  Color get pageTitle => brightness == Brightness.light ? primary : onSurface;
}

/// Colors that Home (F-024) needs beyond Material's roles.
extension HomeColors on ColorScheme {
  bool get _isLight => brightness == Brightness.light;

  /// The session block. Its text is [onSessionFill]: 8.8:1 in light mode,
  /// 12.3:1 in dark.
  Color get sessionFill =>
      _isLight ? HalaqatyColors.primaryDark : HalaqatyColors.homeSessionDark;
  Color get onSessionFill => _isLight ? onPrimary : onSurface;

  /// The panel inside the block.
  Color get sessionPanel =>
      _isLight ? HalaqatyColors.homePanelLight : HalaqatyColors.homePanelDark;

  /// The one gold button of Home.
  Color get goldAction => _isLight ? secondaryContainer : secondary;
  Color get onGoldAction => _isLight ? onSecondaryContainer : onSecondary;

  /// Text, and with [onCare] a fill, for what deserves attention.
  Color get care =>
      _isLight ? HalaqatyColors.careLight : HalaqatyColors.careDark;
  Color get onCare => _isLight ? onPrimary : HalaqatyColors.onCareDark;

  Color get neutralFill => _isLight
      ? HalaqatyColors.neutralFillLight
      : HalaqatyColors.neutralFillDark;

  /// A started, unfinished chart mark.
  Color get partialFill =>
      Color.alphaBlend(primary.withValues(alpha: 0.42), surface);
}

/// The live room's circle area (F-020): green in light mode, charcoal in dark.
/// Every role reuses an existing token.
extension RoomStageColors on ColorScheme {
  bool get _isLight => brightness == Brightness.light;

  /// Behind the header, the notices, and the circle.
  Color get stage => _isLight ? primary : surface;

  /// Names and actions on [stage]: 5.1:1 in light mode, 12.4:1 in dark.
  Color get onStage => _isLight ? onPrimary : onSurface;

  /// Captions on [stage]: 4.7:1 in light mode, 8.1:1 in dark.
  Color get onStageMuted =>
      _isLight ? surfaceContainerHighest : onSurfaceVariant;

  /// A person's seat, and the letter on it is [onStage].
  Color get stageSeat =>
      _isLight ? HalaqatyColors.primaryDark : surfaceContainerHighest;

  /// The ring that joins the seats.
  Color get stageRing => _isLight ? primaryContainer : outlineVariant;

  /// The person whose turn it is, and the mark of a finished seat.
  Color get stageNow => _isLight ? secondaryContainer : primary;

  /// Letters and marks on [stageNow].
  Color get onStageNow => _isLight ? onSecondaryContainer : onPrimary;
}

/// Font family names declared in `pubspec.yaml`.
abstract final class HalaqatyFonts {
  /// Latin headings/body.
  static const String primary = 'Poppins';

  /// Arabic UI text — used as glyph fallback for Arabic script.
  static const String arabic = 'Cairo';

  /// Fallback chain so Arabic glyphs inside primary-font text render in Cairo.
  static const List<String> fallback = [arabic];
}

/// Builds the Halaqaty light theme (reference theme).
ThemeData halaqatyLightTheme() => _buildTheme(_lightScheme);

/// Builds the Halaqaty dark theme (per DESIGN.md dark column).
ThemeData halaqatyDarkTheme() => _buildTheme(_darkScheme);

/// Keeps the focus border visible on dark tonal button fills.
WidgetStateProperty<BorderSide?>? tonalButtonFocusSide(BuildContext context) {
  final scheme = Theme.of(context).colorScheme;
  if (scheme.brightness == Brightness.light) return null;
  return WidgetStateProperty.resolveWith((states) =>
      states.contains(WidgetState.focused)
          ? BorderSide(color: scheme.onSurface, width: 2)
          : null);
}

final ColorScheme _lightScheme = ColorScheme.light(
  primary: HalaqatyColors.primary,
  onPrimary: Colors.white,
  primaryContainer: HalaqatyColors.primaryLight,
  onPrimaryContainer: HalaqatyColors.onPrimaryContainerLight,
  secondary: HalaqatyColors.secondary,
  onSecondary: HalaqatyColors.onSecondaryContainerLight,
  secondaryContainer: HalaqatyColors.secondaryLight,
  onSecondaryContainer: HalaqatyColors.onSecondaryContainerLight,
  error: HalaqatyColors.errorLight,
  surface: HalaqatyColors.surfaceLight,
  surfaceTint: Colors.transparent,
  onSurface: HalaqatyColors.onSurfaceLight,
  surfaceContainerHighest: HalaqatyColors.surfaceVariantLight,
  onSurfaceVariant: HalaqatyColors.neutralLight,
  outline: HalaqatyColors.outlineLight,
  outlineVariant: HalaqatyColors.outlineVariantLight,
);

final ColorScheme _darkScheme = ColorScheme.dark(
  primary: HalaqatyColors.darkPrimary,
  onPrimary: HalaqatyColors.darkOnPrimary,
  primaryContainer: HalaqatyColors.darkPrimaryContainer,
  onPrimaryContainer: HalaqatyColors.darkOnPrimaryContainer,
  secondary: HalaqatyColors.darkSecondary,
  onSecondary: HalaqatyColors.darkOnSecondary,
  secondaryContainer: HalaqatyColors.darkSecondaryContainer,
  onSecondaryContainer: HalaqatyColors.darkOnSecondaryContainer,
  error: HalaqatyColors.errorDark,
  surface: HalaqatyColors.surfaceDark,
  surfaceDim: HalaqatyColors.backgroundDark,
  surfaceBright: HalaqatyColors.surfaceVariantDark,
  surfaceContainerLowest: HalaqatyColors.backgroundDark,
  surfaceContainerLow: HalaqatyColors.surfaceDark,
  surfaceContainer: HalaqatyColors.surfaceDark,
  surfaceContainerHigh: HalaqatyColors.surfaceVariantDark,
  surfaceTint: Colors.transparent,
  onSurface: HalaqatyColors.onSurfaceDark,
  surfaceContainerHighest: HalaqatyColors.surfaceVariantDark,
  onSurfaceVariant: HalaqatyColors.neutralDark,
  outline: HalaqatyColors.outlineDark,
  outlineVariant: HalaqatyColors.outlineVariantDark,
);

ThemeData _buildTheme(ColorScheme scheme) {
  final isLight = scheme.brightness == Brightness.light;

  // Visible keyboard-focus indication (DESIGN.md: Primary Dark #0F5627 is the
  // focus-state token; dark mode uses the lifted primary for contrast). The
  // default 10% state-layer overlay is indistinguishable on filled buttons.
  final focusedSide = WidgetStateProperty.resolveWith<BorderSide?>(
    (states) => states.contains(WidgetState.focused)
        ? BorderSide(
            color: isLight
                ? HalaqatyColors.primaryDark
                : HalaqatyColors.darkPrimary,
            width: 2,
          )
        : null,
  );

  // Bundled-font mapping (spec clarification 2026-09-22): title/label get
  // w600 (Poppins SemiBold / Cairo Bold), the rest w400; height 1.5 keeps
  // Arabic diacritics unclipped. No new font assets, no synthesized weights.
  final baseTypography =
      Typography.material2021(platform: defaultTargetPlatform);
  final baseTextTheme = isLight ? baseTypography.black : baseTypography.white;
  TextStyle? emphasis(TextStyle? style) =>
      style?.copyWith(fontWeight: FontWeight.w600, height: 1.5);
  TextStyle? regular(TextStyle? style) =>
      style?.copyWith(fontWeight: FontWeight.w400, height: 1.5);
  final textTheme = baseTextTheme
      .copyWith(
        displayLarge: regular(baseTextTheme.displayLarge),
        displayMedium: regular(baseTextTheme.displayMedium),
        displaySmall: regular(baseTextTheme.displaySmall),
        headlineLarge: regular(baseTextTheme.headlineLarge),
        headlineMedium: regular(baseTextTheme.headlineMedium),
        headlineSmall: regular(baseTextTheme.headlineSmall),
        titleLarge: emphasis(baseTextTheme.titleLarge),
        titleMedium: emphasis(baseTextTheme.titleMedium),
        titleSmall: emphasis(baseTextTheme.titleSmall),
        bodyLarge: regular(baseTextTheme.bodyLarge),
        bodyMedium: regular(baseTextTheme.bodyMedium),
        bodySmall: regular(baseTextTheme.bodySmall),
        labelLarge: emphasis(baseTextTheme.labelLarge),
        labelMedium: emphasis(baseTextTheme.labelMedium),
        labelSmall: emphasis(baseTextTheme.labelSmall),
        // The material2021 platform bases hard-code 'Roboto'; apply() overrides
        // every role so the bundled Poppins family (Cairo fallback) actually wins.
      )
      .apply(
        fontFamily: HalaqatyFonts.primary,
        fontFamilyFallback: HalaqatyFonts.fallback,
      );

  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: HalaqatyFonts.primary,
    fontFamilyFallback: HalaqatyFonts.fallback,
    textTheme: textTheme,
    scaffoldBackgroundColor: isLight
        ? HalaqatyColors.backgroundLight
        : HalaqatyColors.backgroundDark,
    appBarTheme: AppBarTheme(
      backgroundColor: isLight
          ? HalaqatyColors.backgroundLight
          : HalaqatyColors.backgroundDark,
      foregroundColor: scheme.onSurface,
      // The base text theme has no sizes yet, so titles state theirs.
      titleTextStyle:
          textTheme.titleLarge?.copyWith(fontSize: 22, color: scheme.pageTitle),
      centerTitle: false,
    ),
    dialogTheme: DialogThemeData(
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: isLight
              ? BorderSide.none
              : BorderSide(color: scheme.outlineVariant)),
      titleTextStyle:
          textTheme.titleLarge?.copyWith(fontSize: 20, color: scheme.pageTitle),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surface,
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
      ),
      // Filled fields otherwise take a heavier edge than the buttons.
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: scheme.outline),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: scheme.primary, width: 2),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surface,
      shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: scheme.outlineVariant)),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ).copyWith(
        side: WidgetStateProperty.resolveWith(
            (states) => states.contains(WidgetState.focused)
                ? BorderSide(
                    color: isLight ? scheme.onSurface : scheme.onPrimary,
                    width: 2,
                  )
                : null),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ).copyWith(side: focusedSide),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ).copyWith(side: focusedSide),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: const Size(64, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ).copyWith(side: focusedSide),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(48, 48)),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surface,
      indicatorColor: isLight ? scheme.secondaryContainer : scheme.primary,
      iconTheme: isLight
          ? null
          : WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected)
                  ? scheme.onPrimary
                  : scheme.onSurfaceVariant)),
      labelTextStyle: WidgetStateProperty.resolveWith((states) => TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: states.contains(WidgetState.selected)
                ? scheme.onSurface
                : scheme.onSurfaceVariant,
          )),
    ),
  );
}
