// (c) 2020-2021 Dian Iliev (Tuntorius)
// This code is licensed under MIT license (see LICENSE.md for details)
import 'package:flutter/material.dart';

/// Central visual tokens for the app.
///
/// These are presentation-only values: no behavior, layout metrics or touch
/// targets should be derived from them. Keeping them in one place makes the
/// dark surface / neon accent language consistent across the whole UI.
class AppColors {
  const AppColors._();

  // Surfaces (deep navy, low chroma).
  static const Color background = Color(0xFF080B11);
  static const Color surface = Color(0xFF0F141D);
  static const Color surfaceContainer = Color(0xFF141A25);
  static const Color surfaceContainerHigh = Color(0xFF1A2230);
  static const Color surfaceContainerHighest = Color(0xFF212B3B);

  // Lines.
  static const Color outline = Color(0xFF2A3546);
  static const Color outlineVariant = Color(0xFF1C2432);

  // Accent (restrained neon teal) and support colors.
  static const Color accent = Color(0xFF35E0D0);
  static const Color accentDim = Color(0xFF1E8E86);
  static const Color onAccent = Color(0xFF03110F);
  static const Color warning = Color(0xFFFFB86B);
  static const Color success = Color(0xFF3DDC97);
  static const Color error = Color(0xFFFF6B81);

  // Text.
  static const Color textPrimary = Color(0xFFE8EEF8);
  static const Color textSecondary = Color(0xFFB6C2D4);
  static const Color textMuted = Color(0xFF8C99AD);
  static const Color textDisabled = Color(0xFF566173);
}

class AppThemeConfig {
  static double dragHandlesWidth = 56;
  static Color contextMenuIconColor = AppColors.textPrimary;
  static bool allowRotation = true;

  static TextStyle ListTileHeaderStyle = const TextStyle(
      color: AppColors.textMuted,
      fontWeight: FontWeight.w700,
      letterSpacing: 0.4);
  static double toggleButtonHeight(bool hasLongNames) {
    if (hasLongNames) return 48;
    return 40;
  }
}

ThemeData getTheme() {
  const Color accent = AppColors.accent;

  final colorScheme = ColorScheme.fromSeed(
    seedColor: accent,
    brightness: Brightness.dark,
  ).copyWith(
    primary: accent,
    onPrimary: AppColors.onAccent,
    primaryContainer: const Color(0xFF0E3A37),
    onPrimaryContainer: const Color(0xFFA6F6EE),
    secondary: const Color(0xFF9BB0CC),
    onSecondary: AppColors.onAccent,
    secondaryContainer: const Color(0xFF1C2A3D),
    onSecondaryContainer: AppColors.textPrimary,
    tertiary: AppColors.warning,
    onTertiary: AppColors.onAccent,
    error: AppColors.error,
    onError: const Color(0xFF1A0408),
    surface: AppColors.surface,
    onSurface: AppColors.textPrimary,
    surfaceContainer: AppColors.surfaceContainer,
    surfaceContainerHigh: AppColors.surfaceContainerHigh,
    surfaceContainerHighest: AppColors.surfaceContainerHighest,
    outline: AppColors.outline,
    outlineVariant: AppColors.outlineVariant,
    surfaceTint: Colors.transparent,
  );

  final baseTextTheme = ThemeData.dark().textTheme.apply(
        bodyColor: AppColors.textPrimary,
        displayColor: AppColors.textPrimary,
      );

  const radius = BorderRadius.all(Radius.circular(12));

  return ThemeData(
    brightness: Brightness.dark,
    colorScheme: colorScheme,
    scaffoldBackgroundColor: AppColors.background,
    canvasColor: AppColors.surfaceContainer,
    primaryColor: accent,
    hintColor: AppColors.accent,
    disabledColor: AppColors.textDisabled,
    unselectedWidgetColor: AppColors.textMuted,
    splashColor: accent.withValues(alpha: 0.08),
    highlightColor: Colors.white.withValues(alpha: 0.04),
    hoverColor: Colors.white.withValues(alpha: 0.03),
    focusColor: accent.withValues(alpha: 0.10),
    textTheme: baseTextTheme,

    appBarTheme: AppBarTheme(
      backgroundColor: AppColors.surface,
      foregroundColor: AppColors.textPrimary,
      surfaceTintColor: Colors.transparent,
      shadowColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      titleTextStyle: baseTextTheme.titleLarge?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.2,
      ),
      iconTheme: const IconThemeData(color: AppColors.textPrimary),
      actionsIconTheme: const IconThemeData(color: AppColors.textSecondary),
      shape: const Border(
        bottom: BorderSide(color: AppColors.outlineVariant, width: 1),
      ),
    ),

    bottomNavigationBarTheme: const BottomNavigationBarThemeData(
      type: BottomNavigationBarType.fixed,
      backgroundColor: AppColors.surface,
      elevation: 0,
      selectedItemColor: accent,
      unselectedItemColor: AppColors.textMuted,
      selectedLabelStyle: TextStyle(
          color: accent, fontWeight: FontWeight.w600, letterSpacing: 0.2),
      unselectedLabelStyle: TextStyle(
          color: AppColors.textMuted,
          fontWeight: FontWeight.w500,
          letterSpacing: 0.2),
      selectedIconTheme: IconThemeData(
        size: 40,
        color: accent,
      ),
      unselectedIconTheme: IconThemeData(
        size: 30,
        color: AppColors.textMuted,
      ),
    ),

    drawerTheme: const DrawerThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
    ),

    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: AppColors.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      modalBackgroundColor: AppColors.surfaceContainer,
      modalBarrierColor: Color(0x99000000),
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        side: BorderSide(color: AppColors.outlineVariant),
      ),
    ),

    dialogTheme: DialogThemeData(
      backgroundColor: AppColors.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(18)),
        side: BorderSide(color: AppColors.outline),
      ),
      titleTextStyle: baseTextTheme.titleLarge?.copyWith(
        color: AppColors.textPrimary,
        fontWeight: FontWeight.w600,
      ),
      contentTextStyle: baseTextTheme.bodyMedium?.copyWith(
        color: AppColors.textSecondary,
        height: 1.35,
      ),
    ),

    popupMenuTheme: PopupMenuThemeData(
      color: AppColors.surfaceContainerHigh,
      surfaceTintColor: Colors.transparent,
      elevation: 6,
      shadowColor: const Color(0x66000000),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(14)),
        side: BorderSide(color: AppColors.outline),
      ),
      textStyle: baseTextTheme.bodyMedium?.copyWith(
        color: AppColors.textPrimary,
      ),
      labelTextStyle: WidgetStatePropertyAll(
        baseTextTheme.bodyMedium?.copyWith(color: AppColors.textPrimary),
      ),
    ),

    listTileTheme: ListTileThemeData(
      tileColor: Colors.transparent,
      selectedTileColor: accent.withValues(alpha: 0.10),
      textColor: AppColors.textPrimary,
      iconColor: AppColors.textSecondary,
      selectedColor: accent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),

    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: AppColors.surfaceContainerHigh,
      hintStyle: const TextStyle(color: AppColors.textMuted),
      labelStyle: const TextStyle(color: AppColors.textMuted),
      floatingLabelStyle: const TextStyle(color: accent),
      prefixIconColor: AppColors.textMuted,
      suffixIconColor: AppColors.textMuted,
      helperStyle: const TextStyle(color: AppColors.textMuted),
      errorStyle: const TextStyle(color: AppColors.error),
      border: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.outline),
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.outline),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: accent, width: 1.5),
      ),
      disabledBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.outlineVariant),
      ),
      errorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.error),
      ),
      focusedErrorBorder: const OutlineInputBorder(
        borderRadius: radius,
        borderSide: BorderSide(color: AppColors.error, width: 1.5),
      ),
    ),

    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) return Colors.transparent;
        if (states.contains(WidgetState.selected)) return accent;
        return Colors.transparent;
      }),
      checkColor: const WidgetStatePropertyAll(AppColors.onAccent),
      side: const BorderSide(color: AppColors.outline, width: 1.5),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
      overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.10)),
    ),

    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return AppColors.textDisabled;
        }
        if (states.contains(WidgetState.selected)) return accent;
        return AppColors.textMuted;
      }),
      overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.10)),
    ),

    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return AppColors.textDisabled;
        }
        if (states.contains(WidgetState.selected)) return AppColors.onAccent;
        return AppColors.textMuted;
      }),
      trackColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.disabled)) {
          return AppColors.surfaceContainerHighest;
        }
        if (states.contains(WidgetState.selected)) return accent;
        return AppColors.surfaceContainerHighest;
      }),
      trackOutlineColor: WidgetStateProperty.resolveWith((states) {
        if (states.contains(WidgetState.selected)) return Colors.transparent;
        return AppColors.outline;
      }),
      overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.10)),
    ),

    textButtonTheme: TextButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textDisabled;
          }
          return accent;
        }),
        overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.10)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
        textStyle: WidgetStatePropertyAll(
          baseTextTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ),

    outlinedButtonTheme: OutlinedButtonThemeData(
      style: ButtonStyle(
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textDisabled;
          }
          return AppColors.textPrimary;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return const BorderSide(color: AppColors.outlineVariant);
          }
          return BorderSide(color: accent.withValues(alpha: 0.55));
        }),
        overlayColor: WidgetStatePropertyAll(accent.withValues(alpha: 0.10)),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ),

    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ButtonStyle(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.surfaceContainerHighest;
          }
          return accent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textDisabled;
          }
          return AppColors.onAccent;
        }),
        overlayColor: WidgetStatePropertyAll(
          AppColors.onAccent.withValues(alpha: 0.08),
        ),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        textStyle: WidgetStatePropertyAll(
          baseTextTheme.labelLarge?.copyWith(fontWeight: FontWeight.w600),
        ),
      ),
    ),

    filledButtonTheme: FilledButtonThemeData(
      style: ButtonStyle(
        elevation: const WidgetStatePropertyAll(0),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.surfaceContainerHighest;
          }
          return accent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return AppColors.textDisabled;
          }
          return AppColors.onAccent;
        }),
        shape: WidgetStatePropertyAll(
          RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
      ),
    ),

    floatingActionButtonTheme: const FloatingActionButtonThemeData(
      backgroundColor: accent,
      foregroundColor: AppColors.onAccent,
      elevation: 0,
      focusElevation: 0,
      hoverElevation: 0,
      highlightElevation: 0,
    ),

    toggleButtonsTheme: const ToggleButtonsThemeData(
      color: AppColors.textMuted,
      selectedColor: AppColors.onAccent,
      disabledColor: AppColors.textDisabled,
      fillColor: accent,
      borderColor: AppColors.outline,
      selectedBorderColor: accent,
      disabledBorderColor: AppColors.outlineVariant,
      borderWidth: 1.2,
      borderRadius: BorderRadius.all(Radius.circular(10)),
    ),

    dividerTheme: const DividerThemeData(
      color: AppColors.outlineVariant,
      thickness: 1,
      space: 1,
      indent: 16,
      endIndent: 16,
    ),

    sliderTheme: SliderThemeData(
      activeTrackColor: accent,
      inactiveTrackColor: AppColors.surfaceContainerHighest,
      thumbColor: accent,
      overlayColor: accent.withValues(alpha: 0.12),
      trackHeight: 4,
      disabledActiveTrackColor: AppColors.surfaceContainerHighest,
      disabledInactiveTrackColor: AppColors.surfaceContainerHighest,
      disabledThumbColor: AppColors.textDisabled,
    ),

    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: accent,
      linearTrackColor: AppColors.surfaceContainerHighest,
      circularTrackColor: AppColors.surfaceContainerHighest,
    ),

    snackBarTheme: SnackBarThemeData(
      backgroundColor: AppColors.surfaceContainerHigh,
      contentTextStyle: baseTextTheme.bodyMedium?.copyWith(
        color: AppColors.textPrimary,
      ),
      actionTextColor: accent,
      elevation: 4,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),

    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: AppColors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: AppColors.outline),
      ),
      textStyle: baseTextTheme.bodySmall?.copyWith(
        color: AppColors.textPrimary,
      ),
    ),

    scrollbarTheme: ScrollbarThemeData(
      thumbColor: WidgetStatePropertyAll(
        AppColors.textMuted.withValues(alpha: 0.45),
      ),
      radius: const Radius.circular(8),
      thickness: const WidgetStatePropertyAll(6),
    ),

    cardTheme: CardThemeData(
      color: AppColors.surfaceContainer,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: AppColors.outlineVariant),
      ),
    ),
  );
}
