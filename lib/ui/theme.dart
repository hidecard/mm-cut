import 'package:flutter/material.dart';

import 'design_system.dart';

/// Mm Cut theme on the v0.8.0 design system (design_system.dart):
/// spacing 4/8/12/16/24, radius 8/12/16/20, type scale, >=48px
/// touch targets, AA-contrast text colors in light and dark.
/// Dark is the default professional editor look (near-black stage,
/// teal accent, CapCut-like); light via the top-bar toggle.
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
          // Explicit AA text colors (seed variants were too pale):
          // primary #0E7C66 on white ~4.9:1, variant #3F4C57 ~8:1.
          primary: accentDeep,
          onPrimary: Colors.white,
          onSurface: const Color(0xFF141B21),
          onSurfaceVariant: const Color(0xFF3F4C57),
          error: const Color(0xFFB3261E),
          surface: const Color(0xFFF7F9FA),
          surfaceContainerLow: const Color(0xFFEFF4F3),
          surfaceContainer: const Color(0xFFE7EFEC),
        );
    return _base(scheme);
  }

  static ThemeData _base(ColorScheme scheme) {
    final radius = MmRadius.control;
    return ThemeData(
      colorScheme: scheme,
      useMaterial3: true,
      fontFamily: 'Roboto',
      fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
      scaffoldBackgroundColor: scheme.surface,
      visualDensity: VisualDensity.standard,
      textTheme: const TextTheme(
        displaySmall: TextStyle(
          fontSize: MmType.display,
          fontWeight: FontWeight.w800,
          height: 1.35,
        ),
        titleLarge: TextStyle(
          fontSize: MmType.title,
          fontWeight: FontWeight.w700,
          height: 1.4,
        ),
        titleMedium: TextStyle(
          fontSize: MmType.subtitle,
          fontWeight: FontWeight.w700,
          height: 1.45,
        ),
        titleSmall: TextStyle(
          fontSize: MmType.body,
          fontWeight: FontWeight.w700,
          height: 1.45,
        ),
        bodyLarge: TextStyle(fontSize: 15, height: 1.4),
        bodyMedium: TextStyle(fontSize: MmType.body, height: 1.4),
        bodySmall: TextStyle(fontSize: MmType.caption, height: 1.4),
        labelLarge: TextStyle(
          fontSize: MmType.body,
          fontWeight: FontWeight.w700,
          height: 1.35,
        ),
        labelMedium: TextStyle(
          fontSize: MmType.caption,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
        labelSmall: TextStyle(
          fontSize: MmType.label,
          fontWeight: FontWeight.w600,
          height: 1.35,
        ),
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
          minimumSize: const Size(MmSpace.touch, MmSpace.touch),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(MmSpace.touch, MmSpace.touch),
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
          minimumSize: const Size(MmSpace.touch, MmSpace.touch),
          shape: RoundedRectangleBorder(borderRadius: radius),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(MmSpace.touch, MmSpace.touch),
        ),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        side: BorderSide(color: scheme.outlineVariant),
        backgroundColor: scheme.surfaceContainer,
        selectedColor: scheme.primaryContainer,
        checkmarkColor: scheme.onPrimaryContainer,
        disabledColor: scheme.surfaceContainerHighest,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        labelStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          fontWeight: FontWeight.w600,
          fontSize: 13.5,
          height: 1.35,
          color: scheme.onSurface,
        ),
        secondaryLabelStyle: TextStyle(
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          fontWeight: FontWeight.w700,
          fontSize: 13.5,
          height: 1.35,
          color: scheme.onPrimaryContainer,
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        indicatorColor: scheme.primaryContainer,
        height: 76,
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => TextStyle(
            fontFamily: 'Roboto',
            fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
            fontSize: 12,
            height: 1.3,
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
        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 11),
        overlayShape: const RoundSliderOverlayShape(overlayRadius: 24),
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
          borderRadius: MmRadius.card,
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      dividerTheme: DividerThemeData(color: scheme.outlineVariant, space: 1),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: TextStyle(
          color: scheme.onInverseSurface,
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
          fontSize: MmType.body,
          height: 1.35,
        ),
        closeIconColor: scheme.onInverseSurface,
        shape: RoundedRectangleBorder(borderRadius: MmRadius.control),
        insetPadding: const EdgeInsets.fromLTRB(
          MmSpace.lg,
          0,
          MmSpace.lg,
          MmSpace.md,
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: MmRadius.card),
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: MmType.subtitle,
          fontWeight: FontWeight.w700,
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: MmRadius.sheet),
        showDragHandle: true,
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
      listTileTheme: ListTileThemeData(
        minTileHeight: 56,
        contentPadding: const EdgeInsets.symmetric(horizontal: MmSpace.lg),
        titleTextStyle: TextStyle(
          color: scheme.onSurface,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
        ),
        subtitleTextStyle: TextStyle(
          color: scheme.onSurfaceVariant,
          fontSize: MmType.caption,
          height: 1.35,
          fontFamily: 'Roboto',
          fontFamilyFallback: const ['Noto Sans Myanmar', 'sans-serif'],
        ),
      ),
      menuTheme: MenuThemeData(
        style: MenuStyle(
          backgroundColor: WidgetStatePropertyAll(scheme.surfaceContainer),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: MmRadius.control),
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: scheme.surfaceContainer,
        shape: RoundedRectangleBorder(borderRadius: MmRadius.control),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          minimumSize: const Size(MmSpace.touch, MmSpace.touch),
          shape: RoundedRectangleBorder(borderRadius: MmRadius.control),
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected)
              ? scheme.onPrimary
              : scheme.onSurfaceVariant,
        ),
        trackColor: WidgetStateProperty.resolveWith(
          (st) => st.contains(WidgetState.selected)
              ? scheme.primary
              : scheme.surfaceContainerHighest,
        ),
      ),
      expansionTileTheme: ExpansionTileThemeData(
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: MmSpace.sm),
        iconColor: scheme.primary,
        collapsedIconColor: scheme.onSurfaceVariant,
        shape: const Border(),
        collapsedShape: const Border(),
      ),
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
