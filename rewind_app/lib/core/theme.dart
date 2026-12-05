import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

/// REWIND / EDITION 01 design tokens (see 02_DESIGN.md).
class RW {
  static const ink = Color(0xFF141413);
  static const panel = Color(0xFF20201E);
  static const raised = Color(0xFF292824);
  static const paper = Color(0xFFEAE1CD);
  static const muted = Color(0xFFB0A99B);
  static const divider = Color(0xFF3B3933);
  static const accent = Color(0xFFD4B77A);
  static const success = Color(0xFF8CB89C);
  static const error = Color(0xFFF1A19A);
  static const cardPaper = Color(0xFFD5C5A3);
  static const onPaper = Color(0xFF191815);
  static const onPaperMuted = Color(0xFF5A5346);

  static const gutter = 20.0;
  static const gap = 12.0;

  static const display = 'SpaceGrotesk';
  static const body = 'Manrope';

  static const tabular = [FontFeature.tabularFigures()];

  static TextStyle displayXL(BuildContext c) => const TextStyle(
      fontFamily: display, fontSize: 38, fontWeight: FontWeight.w700, height: .98, letterSpacing: -.9, color: paper);
  static TextStyle title(BuildContext c) => const TextStyle(
      fontFamily: display, fontSize: 28, fontWeight: FontWeight.w700, height: 1.04, letterSpacing: -.6, color: paper);
  static TextStyle section(BuildContext c) => const TextStyle(
      fontFamily: display, fontSize: 19, fontWeight: FontWeight.w700, letterSpacing: -.2, color: paper);
  static TextStyle bodyStyle(BuildContext c) =>
      const TextStyle(fontFamily: body, fontSize: 15, height: 1.45, color: paper);
  static TextStyle mutedStyle(BuildContext c) =>
      const TextStyle(fontFamily: body, fontSize: 14, height: 1.45, color: muted);
  static TextStyle label(BuildContext c) => const TextStyle(
      fontFamily: body, fontSize: 12, fontWeight: FontWeight.w800, letterSpacing: 1.4, color: muted);
  static TextStyle price(BuildContext c, {double size = 15}) => TextStyle(
      fontFamily: display, fontSize: size, fontWeight: FontWeight.w700, color: paper, fontFeatures: tabular);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    primary: RW.paper,
    onPrimary: RW.ink,
    secondary: RW.accent,
    onSecondary: RW.ink,
    surface: RW.ink,
    onSurface: RW.paper,
    error: RW.error,
    onError: RW.ink,
    outline: RW.divider,
    surfaceContainer: RW.panel,
    surfaceContainerHigh: RW.raised,
  );
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    scaffoldBackgroundColor: RW.ink,
    fontFamily: RW.body,
    splashFactory: InkRipple.splashFactory,
    visualDensity: VisualDensity.standard,
  );
  return base.copyWith(
    appBarTheme: const AppBarTheme(
      backgroundColor: RW.ink,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: RW.ink,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    ),
    dividerTheme: const DividerThemeData(color: RW.divider, space: 1, thickness: 1),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: RW.panel,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      labelStyle: const TextStyle(color: RW.muted),
      hintStyle: const TextStyle(color: RW.muted),
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RW.divider)),
      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RW.divider)),
      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RW.paper, width: 1.5)),
      errorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RW.error)),
      focusedErrorBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: const BorderSide(color: RW.error, width: 1.5)),
      errorStyle: const TextStyle(color: RW.error),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: RW.paper,
      contentTextStyle: const TextStyle(color: RW.ink, fontFamily: RW.body, fontWeight: FontWeight.w700),
      behavior: SnackBarBehavior.floating,
      actionTextColor: RW.ink,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: RW.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: RW.panel,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    checkboxTheme: CheckboxThemeData(
      side: const BorderSide(color: RW.muted, width: 1.5),
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? RW.paper : Colors.transparent),
      checkColor: WidgetStateProperty.all(RW.ink),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? RW.ink : RW.muted),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? RW.paper : RW.raised),
      trackOutlineColor: WidgetStateProperty.all(RW.divider),
    ),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: RW.paper, selectionHandleColor: RW.paper),
  );
}
