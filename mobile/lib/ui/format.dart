// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Small formatting helpers, as gui/app.js writes numbers, days and sizes.
import 'dart:math' as math;

import '../l10n/app_localizations.dart';

/// "2026-12-05 18:16:26" -> "5 DEC 2026", in the app's language (shortDate, monthsShort).
String day(AppLocalizations l, String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m == null) return '';
  final mo = int.parse(m.group(2)!);
  final months = l.monthsShort.split(' ');
  if (mo < 1 || mo > 12 || months.length != 12) return '';
  return l.shortDate('${int.parse(m.group(3)!)}', months[mo - 1], m.group(1)!);
}

/// "2026-12-05 18:16:26" -> "5 DEC": the day and the month, as on a roll's box.
String dayMonth(AppLocalizations l, String s) {
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(s);
  if (m == null) return '';
  final mo = int.parse(m.group(2)!);
  final months = l.monthsShort.split(' ');
  if (mo < 1 || mo > 12 || months.length != 12) return '';
  return '${int.parse(m.group(3)!)} ${months[mo - 1]}';
}

/// 1.2 GB / 345 MB
String bytes(int? n) {
  if (n == null) return '';
  if (n >= 1e9) return '${(n / 1e9).toStringAsFixed(n >= 1e10 ? 0 : 1)} GB';
  return '${(n / 1e6).round()} MB';
}

/// KB below a megabyte (the delete plan).
String kb(int n) => n < 1e6 ? '${(n / 1e3).round().clamp(1, 1 << 30)} KB' : bytes(n);

/// 0:42, 3:05, 1:02:09
String clock(double seconds) {
  final s = seconds.isFinite ? seconds.round().clamp(0, 1 << 30) : 0;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, x = (s % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$x' : '$m:$x';
}

/// 7 -> "07"
String two(int n) => n.toString().padLeft(2, '0');

/// 9 -> "009"
String three(int n) => n.toString().padLeft(3, '0');

/// "+0.3" / "-1.0" / "0.0"
String evText(double ev) => '${ev > 0 ? '+' : ''}${ev.toStringAsFixed(1)}';

/// The last part of a path.
String baseName(String p) => p.split('/').where((e) => e.isNotEmpty).lastOrNull ?? p;

/// Stops as a darkroom says them: ±0, +⅓, −½, +1⅔ (in sixths; anything else with one decimal).
String stops(double ev) {
  final six = ev * 6;
  final n = six.round();
  if ((six - n).abs() > .01) return '${ev > 0 ? '+' : '−'}${ev.abs().toStringAsFixed(1)}';
  if (n == 0) return '±0';
  const parts = ['', '⅙', '⅓', '½', '⅔', '⅚'];
  final a = n.abs(), whole = a ~/ 6, rest = parts[a % 6];
  return '${n > 0 ? '+' : '−'}${whole > 0 ? '$whole' : ''}$rest';
}

/// The enlarger's time at the roll's and the frame's correction, as in a darkroom: a lighter print is a
/// shorter exposure. 16 s at ±0; +½ stop 11.3 s, −½ stop 22.6 s, +2 stops 4 s, +3 stops 2 s (the owner's decisions of
/// 12.12.2026 and 13.12.2026: at 8.5 s the dial was all but at 0 two stops up).
const baseSeconds = 16.0;
double exposureSeconds(double ev) => baseSeconds * math.pow(2, -ev);

/// 8.5 / 8,5 with the language's decimal mark.
String decimal(AppLocalizations l, double v, {int digits = 1}) => v.toStringAsFixed(digits).replaceAll('.', l.decimalMark);

/// 42 s, 1 min 12 s, 3 min: how long something took, in words.
String duration(AppLocalizations l, double seconds) {
  final s = seconds.isFinite ? seconds.round().clamp(0, 1 << 30) : 0;
  if (s < 60) return l.secondsShort('$s');
  final m = s ~/ 60, r = s % 60;
  return r == 0 ? l.minutesOnly(m) : l.minutesSeconds(m, r);
}
