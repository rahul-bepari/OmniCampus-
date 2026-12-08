import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'tokens.dart';

/// Dark-first theme. Per-university accent replaces the primary container only.
ThemeData buildTheme({required Brightness brightness, Color? accent}) {
  final dark = brightness == Brightness.dark;
  final seed = accent ?? OmniColors.primaryContainer;
  final scheme = dark
      ? ColorScheme.dark(
          primary: OmniColors.primary,
          onPrimary: const Color(0xFF1D00A5),
          primaryContainer: seed,
          onPrimaryContainer: Colors.white,
          secondary: OmniColors.secondary,
          tertiary: OmniColors.tertiary,
          error: OmniColors.error,
          surface: OmniColors.surface,
          onSurface: OmniColors.onSurface,
          onSurfaceVariant: OmniColors.onSurfaceVariant,
          outline: OmniColors.outline,
          outlineVariant: OmniColors.outlineVariant,
          surfaceContainerLow: OmniColors.surfaceLow,
          surfaceContainer: OmniColors.surfaceContainer,
          surfaceContainerHigh: OmniColors.surfaceHigh,
          surfaceContainerHighest: OmniColors.surfaceHighest,
        )
      : ColorScheme.fromSeed(seedColor: seed, brightness: Brightness.light);
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, brightness: brightness);
  final text = GoogleFonts.interTextTheme(base.textTheme).apply(
    bodyColor: scheme.onSurface,
    displayColor: scheme.onSurface,
  );
  return base.copyWith(
    scaffoldBackgroundColor: scheme.surface,
    textTheme: text,
    cardTheme: CardThemeData(
      color: scheme.surfaceContainerLow,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OmniRadius.lg),
        side: BorderSide(color: dark ? OmniColors.hairline : scheme.outlineVariant),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OmniRadius.base),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OmniRadius.base),
        borderSide: BorderSide(color: scheme.outlineVariant),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(OmniRadius.base),
        borderSide: BorderSide(color: scheme.primaryContainer, width: 2),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: scheme.primaryContainer,
        foregroundColor: Colors.white,
        minimumSize: const Size(44, 44),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(OmniRadius.base)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        minimumSize: const Size(44, 44),
        side: BorderSide(color: scheme.outlineVariant),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(OmniRadius.base)),
      ),
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: scheme.surface,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: text.titleMedium?.copyWith(fontWeight: FontWeight.w600, letterSpacing: -0.2),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: scheme.surfaceContainerLow,
      indicatorColor: scheme.primaryContainer.withOpacity(0.25),
    ),
    dividerTheme: DividerThemeData(color: dark ? OmniColors.hairline : scheme.outlineVariant, space: 1),
    bottomSheetTheme: BottomSheetThemeData(
      backgroundColor: scheme.surfaceContainerHigh,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(OmniRadius.xl))),
    ),
  );
}

/// Tabular figures for GPAs, times, balances (DESIGN.md typography rule).
const tabularFigures = [FontFeature.tabularFigures()];
