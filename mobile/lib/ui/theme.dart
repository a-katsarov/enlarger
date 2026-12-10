// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The desktop window's look (gui/app.css): warm black, safelight red, Fira Sans and Oswald.
import 'package:material_ui/material_ui.dart';

abstract final class C {
  static const bg = Color(0xFF0F0E0D);
  static const bg2 = Color(0xFF171513);
  static const card = Color(0xFF1A1816);
  static const card2 = Color(0xFF211E1B);
  static const ink = Color(0xFFEFE9E1);
  static const muted = Color(0xFFA39A8F);
  static const faint = Color(0xFF6C645B);
  static const line = Color(0xFF2A2725);
  static const accent = Color(0xFFE5483A);
  static const accentHi = Color(0xFFF0675A);
  static const accentInk = Color(0xFF1C0705);
  static const red = Color(0xFFE0442F);
  static const green = Color(0xFF5CC46A);

  // a few surfaces of the window
  static const seg = Color(0xFF141210);
  static const ghost = Color(0xFF1D1A17);
  static const drawer = Color(0xFF141210);
  static const modal = Color(0xFF181614);
  static const toast = Color(0xFF2A2420);

  // the darkroom
  static const darkInk = Color(0xFFF2C9BB);
  static const darkHi = Color(0xFFFFD9CC);
  static const darkSub = Color(0xFFC48F80);
  static const darkKicker = Color(0xFFE2533D);
}

abstract final class F {
  static const sans = 'Fira Sans';
  static const cond = 'Oswald';
}

/// Text styles of the window.
abstract final class T {
  static const body = TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w500, fontSize: 15, height: 1.45, color: C.ink);
  static TextStyle h(double size, {Color color = C.ink}) =>
      TextStyle(fontFamily: F.cond, fontWeight: FontWeight.w600, fontSize: size, height: 1.05, letterSpacing: size * .01, color: color);
  static const kicker = TextStyle(
      fontFamily: F.sans, fontWeight: FontWeight.w600, fontSize: 12, letterSpacing: 1.92, color: C.faint, height: 1.3);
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
      color: const Color(0xFF1D1A18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10), side: const BorderSide(color: C.line)),
      textStyle: const TextStyle(fontFamily: F.sans, fontSize: 14, fontWeight: FontWeight.w500, color: C.ink),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: C.drawer,
      modalBackgroundColor: C.drawer,
      showDragHandle: true,
      dragHandleColor: Color(0xFF3A3430),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    ),
    sliderTheme: const SliderThemeData(
      activeTrackColor: C.accent,
      inactiveTrackColor: Color(0xFF34302C),
      thumbColor: C.accent,
      overlayColor: Color(0x33E5483A),
      trackHeight: 4,
    ),
    checkboxTheme: CheckboxThemeData(
      fillColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? C.red : Colors.transparent),
      checkColor: const WidgetStatePropertyAll(Colors.white),
      side: const BorderSide(color: Color(0xFFFFC7B8), width: 1.5),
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

/// The page's background: a warm glow at the top (body's radial gradient).
const pageGlow = BoxDecoration(
  gradient: RadialGradient(
    center: Alignment(0, -1.25),
    radius: 1.1,
    colors: [Color(0xFF1D1915), C.bg],
    stops: [0, .6],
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
