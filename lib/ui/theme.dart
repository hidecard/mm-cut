import 'package:flutter/material.dart';

/// Mm Cut editor theme (v0.1.29 UI polish).
///
/// Dark is the default professional editor look (near-black stage,
/// teal accent, CapCut-like); light remains fully supported via the
/// top-bar toggle. Consistent 12–16 radius, 44px touch targets.
abstract final class MmCutTheme {
  static const accent = Color(0xFF2DD4BF);
  static const accentDeep = Color(0xFF0E7C66);

  static ThemeData dark() {
    const scheme = ColorScheme(
      brightness: Brightness.dark,
      primary: accent,
      onPrimary: Color(0xFF04211B),
      primaryContainer: Color(0xFF0B3D34),
      onPrimaryContainer: Color(0xFF99F6E4),
      secondary: Color(0xFF7DD3FC),
      onSecondary: Color(0xFF082F49),
      secondaryContainer: Color(0xFF1E3A4C),
      onSecondaryContainer: Color(0xFFBAE6FD),
      tertiary: Color(0xFFFBBF24),
      onTertiary: Color(0xFF451A03),
      tertiaryContainer: Color(0xFF4A2E05),
      onTertiaryContainer: Color(0xFFFDE68A),
      error: Color(0xFFFCA5A5),
      onError: Color(0xFF450A0A),
      errorContainer: Color(0xFF5B1A1A),
      onErrorContainer: Color(0xFFFECACA),
      surface: Color(0xFF0B0E12),
      onSurface: Color(0xFFF2F5F7),
      onSurfaceVariant: Color(0xFFA7B0BA),
      surfaceContainerLowest: Color(0xFF07090C),
      surfaceContainerLow: Color(0xFF11161C),
      surfaceContainer: Color(0xFF161D25),
      surfaceContainerHigh: Color(0xFF1D2631),
      surfaceContainerHighest: Color(0xFF25313F),
      outline: Color(0xFF3A4654),
      outlineVariant: Color(0xFF27313D),
      shadow: Colors.black,
      scrim: Colors.black,
      inverseSurface: Color(0xFFE6EDF3),
      onInverseSurface: Color(0xFF11161C),
      inversePrimary: accentDeep,
    );
    return _base(scheme);
  }

  static ThemeData light() {
    final scheme =
        ColorScheme.fromSeed(
          seedColor: accentDeep,
          brightness: Brightness.light,
        ).copyWith(
          surface: const Color(0xFFF7F9FA),
          surfaceContainerLow: const Color(0xFFEFF4F3),
          surfaceContainer: const Color(0xFFE7EFEc),
        );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    final radius = BorderRadius.circular(12);
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      textTheme: const TextTheme(
        titleLarge: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
        titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
        bodyMedium: TextStyle(fontSize: 14, height: 1.35),
        bodySmall: TextStyle(fontSize: 12.5, height: 1.35),
        labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
        labelMedium: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.surfaceContainerLow,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        toolbarHeight: 60,
        shape: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          minimumSize: const Size(44, 44),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          shape: RoundedRectangleBorder(borderRadius: radius),
          textStyle: const TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(44, 44),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(color: scheme.outlineVariant),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        labelStyle: const TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          fontWeight: FontWeight.w600,
          fontSize: 13,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        height: 68,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
            fontSize: 11,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w700
                : FontWeight.w500,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 23,
            color: states.contains(WidgetState.selected)
                ? scheme.primary
                : scheme.onSurfaceVariant,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        selectedIconTheme: IconThemeData(color: scheme.primary, size: 24),
        unselectedIconTheme: IconThemeData(
          color: scheme.onSurfaceVariant,
          size: 24,
        ),
        selectedLabelTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          color: scheme.primary,
          fontWeight: FontWeight.w700,
          fontSize: 11.5,
        ),
        unselectedLabelTextStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          color: scheme.onSurfaceVariant,
          fontSize: 11.5,
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: scheme.primary,
        thumbColor: scheme.primary,
        inactiveTrackColor: scheme.surfaceContainerHighest,
        trackHeight: 4,
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 20),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: scheme.surfaceContainerLow,
        border: OutlineInputBorder(borderRadius: radius),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
      ),
      cardTheme: CardThemeData(
        color: scheme.surfaceContainerLow,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
      tooltipTheme: TooltipThemeData(
        decoration: BoxDecoration(
          color: scheme.inverseSurface,
          borderRadius: BorderRadius.circular(8),
        ),
        textStyle: TextStyle(color: scheme.onInverseSurface, fontSize: 12.5),
      ),
    );
  }
}
