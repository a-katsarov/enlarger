// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Small formatting helpers, as gui/app.js writes numbers, days and sizes.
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
