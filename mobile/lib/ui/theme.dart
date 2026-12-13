// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The look of the “Enlarger” redesign (docs: the B mock-ups): almost black, the safelight's red, Sofia Sans
// for text, Sofia Sans Condensed for headings and the film boxes, Overpass Mono for figures and labels;
// Oswald only in the word ENLARGER. Photos keep their own colours; the red is only around them.
import 'package:material_ui/material_ui.dart';

abstract final class C {
  static const bg = Color(0xFF0A0505);
  static const bg2 = Color(0xFF0F0807);
  static const card = Color(0xFF140A09);
  static const card2 = Color(0xFF1E0F0D);
  static const ink = Color(0xFFF2E2DC);
  static const muted = Color(0xFFB99D96);
  static const faint = Color(0xFF8E7771);
  static const line = Color(0xFF3A2522);
  static const accent = Color(0xFFE0402F);
  static const accentHi = Color(0xFFFF8A78);
  static const accentInk = Color(0xFF1A0503);
  static const red = Color(0xFFE0402F);
  static const green = Color(0xFF5CC46A);
  /// the open source is there and can be read: its name glows in this green, like the old window's lamp
  static const live = Color(0xFF7BE08F);

  // the redesign's own
  /// Text between ink and muted (ledes, explanations).
  static const soft = Color(0xFFC9B2AB);

  /// A stronger outline (buttons on the page, the frame strip's boxes).
  static const line2 = Color(0xFF4A2D29);

  /// The header's rule and the bottom bar's.
  static const rule = Color(0xFF2E1A18);

  /// The deepest black: the timer's and the strip's beds, behind a sheet.
  static const deep = Color(0xFF050202);

  /// A sheet over the page.
  static const sheet = Color(0xFF110807);

  /// The square behind a source's icon.
  static const tile = Color(0xFF221310);

  /// A warning or a note in a sheet.
  static const note = Color(0xFF2A1513);
  static const noteInk = Color(0xFFF2D6CF);

  /// Frame numbers and EV under the frames.
  static const amber = Color(0xFFE89A3C);

  /// The mount around the enlarger's frame.
  static const mount = Color(0xFF3A3230);

  // a few surfaces of the window
  static const seg = Color(0xFF0A0505);
  static const ghost = Color(0xFF140A09);
  static const drawer = Color(0xFF110807);
  static const modal = Color(0xFF140A09);
  static const toast = Color(0xFF2A1513);

  // the darkroom
  static const darkInk = Color(0xFFF2C9BB);
  static const darkHi = Color(0xFFFFD9CC);
  static const darkSub = Color(0xFFC48F80);
  static const darkKicker = Color(0xFFE2533D);
}

abstract final class F {
  static const sans = 'Sofia Sans';
  static const cond = 'Sofia Sans Condensed';
  static const mono = 'Overpass Mono';

  /// Only the word ENLARGER beside the logo.
  static const logo = 'Oswald';
}

/// Text styles of the window.
abstract final class T {
  static const body =
      TextStyle(fontFamily: F.sans, fontFamilyFallback: [F.mono], fontWeight: FontWeight.w500, fontSize: 15, height: 1.45, color: C.ink);
  static TextStyle h(double size, {Color color = C.ink}) =>
      TextStyle(fontFamily: F.cond, fontWeight: FontWeight.w800, fontSize: size, height: 1.1, color: color);
  static const kicker = TextStyle(
      fontFamily: F.mono, fontWeight: FontWeight.w500, fontSize: 11, letterSpacing: 1.1, color: C.muted, height: 1.3);

  /// Figures and short labels (Overpass Mono).
  static TextStyle mono(double size, {Color color = C.muted, FontWeight weight = FontWeight.w500, double spacing = 0}) =>
      TextStyle(fontFamily: F.mono, fontWeight: weight, fontSize: size, color: color, letterSpacing: spacing, height: 1.3);
  static const muted = TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w500, fontSize: 14, color: C.muted, height: 1.4);
  static const small = TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w500, fontSize: 12.5, color: C.muted, height: 1.4);
  static const b = TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 15, color: C.ink, height: 1.35);
}

ThemeData enlargerTheme() {
  final scheme = const ColorScheme.dark(
    primary: C.accent,
    onPrimary: C.accentInk,
    secondary: C.accent,
    onSecondary: C.accentInk,
    surface: C.bg,
    onSurface: C.ink,
    error: C.red,
    outline: C.line,
  );
  return ThemeData(
    useMaterial3: true,
    brightness: Brightness.dark,
    colorScheme: scheme,
    scaffoldBackgroundColor: C.bg,
    fontFamily: F.sans,
    // signs Sofia Sans lacks (⋯ ▾ ⅙ ⅚) come from Overpass Mono, not from whatever the system has
    fontFamilyFallback: const [F.mono],
    textTheme: const TextTheme(
      bodyMedium: T.body,
      bodyLarge: T.body,
      bodySmall: T.small,
      titleMedium: T.b,
      labelLarge: TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 14),
    ),
    dividerColor: C.line,
    splashFactory: InkSparkle.splashFactory,
    popupMenuTheme: PopupMenuThemeData(
      color: C.card,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: C.line)),
      textStyle: const TextStyle(fontFamily: F.sans, fontSize: 14, fontWeight: FontWeight.w500, color: C.ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.drawer,
      modalBackgroundColor: C.drawer,
      showDragHandle: true,
      dragHandleColor: C.line2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: C.accent,
      inactiveTrackColor: C.line,
      thumbColor: C.accent,
      overlayColor: Color(0x33E0402F),
      trackHeight: 4,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.red : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: C.muted, width: 1.5),
    ),
    radioTheme: RadioThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.accent : C.muted),
    ),
    tooltipTheme: const TooltipThemeData(
      decoration: BoxDecoration(color: C.toast, borderRadius: BorderRadius.all(Radius.circular(8))),
      textStyle: TextStyle(fontFamily: F.sans, fontSize: 13, color: C.ink),
    ),
  );
}

/// The page's background: the safelight's glow above the middle (.base's radial gradient over #0A0505).
const pageGlow = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(0, -.4),
    radius: .8,
    colors: [Color(0x29E63C28), Color(0x00E63C28)],
    stops: [0, .72],
  ),
);

/// The darkroom under the safelight (body.safelight).
const safelightGlow = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(-.2, .2),
    radius: 1.0,
    colors: [Color(0xFF2A0F0B), Color(0xFF120706), Color(0xFF0A0404)],
    stops: [0, .55, 1],
  ),
);
