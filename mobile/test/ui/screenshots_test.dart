// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Screenshots of every screen at phone and tablet size, rendered on the host:
//   SHOTS_DIR=/some/folder flutter test test/ui/screenshots_test.dart
// Skipped without SHOTS_DIR. In English; SHOTS_LANG=bg for Bulgarian.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/phone/sheet.dart';

import 'harness.dart';

final _dir = Platform.environment['SHOTS_DIR'];
final _lang = Platform.environment['SHOTS_LANG'] ?? 'en';
final _l = lookupAppLocalizations(Locale(_lang));

Future<void> shot(WidgetTester tester, String name) async {
  await settle(tester);
  final ro = tester.renderObject<RenderRepaintBoundary>(find.byKey(shotKey));
  await tester.runAsync(() async {
    final img = await ro.toImage(pixelRatio: 1.5);
    final bd = await img.toByteData(format: ui.ImageByteFormat.png);
    File('$_dir/$name.png').writeAsBytesSync(bd!.buffer.asUint8List());
  });
}

Future<Harness> _start(WidgetTester tester, {bool card = true, EnlargerSettings? settings}) async {
  late Harness h;
  settings = (settings ?? const EnlargerSettings()).copyWith(language: _lang);
  await tester.runAsync(() async => h = await Harness.create(card: card, settings: settings));
  addTearDown(() => tester.runAsync(h.dispose));
  await tester.pumpWidget(app(h));
  await settle(tester);
  return h;
}

/// Frames already developed chosen again: a new version, or in place of the old.
Future<void> _again(WidgetTester tester, Harness h, String name) async {
  final r = h.rollNo(9)!, was = h.ui.phoneRoll;
  h.c.selection.toggleRoll(r);
  h.ui.phoneRoll = r.key;
  h.ui.touch();
  await shot(tester, name);
  h.c.selection.toggleRoll(r);
  h.ui.phoneRoll = was;
  h.ui.touch();
  await settle(tester);
}

/// The phone's screens, one per mock-up (B1–B8 at 390 × 844), and the sheets.
Future<void> _phoneScenes(WidgetTester tester) async {
  final h = await _start(tester, settings: const EnlargerSettings(keepRaw: true, dust: true));
  await shot(tester, 'phone_B3_enlarger');
  await _again(tester, h, 'phone_again');
  Future<void> sheet(Key open, String name) async {
    await tester.tap(find.byKey(open));
    await tester.pumpAndSettle();
    await shot(tester, name);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
  }

  await sheet(const ValueKey('roll-box'), 'phone_rolls');
  await sheet(const ValueKey('roll-more'), 'phone_B8_roll');
  await sheet(const ValueKey('source-button'), 'phone_B2_source');
  await sheet(const ValueKey('print-settings'), 'phone_print');
  await sheet(const ValueKey('paper-card'), 'phone_paper');
  await sheet(const ValueKey('roll-ev'), 'phone_roll_ev');
  // the film: from the roll's ⋯
  await tester.tap(find.byKey(const ValueKey('roll-more')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(_l.otherFilmMenu));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('film-ektar100')));
  await tester.pumpAndSettle();
  await shot(tester, 'phone_B4_film');
  Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
  await tester.pumpAndSettle();
  // settings
  await tester.tap(find.byTooltip(_l.settings));
  await tester.pumpAndSettle();
  await shot(tester, 'phone_B7_settings');
  await tester.tap(find.byTooltip(_l.back));
  await tester.pumpAndSettle();
  // developing
  h.engine.delay = const Duration(seconds: 4);
  h.engine.failing.add('010-');
  await tester.tap(find.byKey(const ValueKey('expose')));
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await settle(tester, rounds: 1);
  }
  await shot(tester, 'phone_B5_develop');
  h.engine.delay = Duration.zero;
  for (var i = 0; i < 60 && !(h.ui.session?.lit ?? false); i++) {
    await settle(tester, rounds: 1);
    await tester.pump(const Duration(milliseconds: 1300));
  }
  await tester.pump(const Duration(seconds: 2));
  await shot(tester, 'phone_B6_done');
  await tester.pump(const Duration(seconds: 61));
}

/// The tablet: the desktop window's three columns, its sheets, and developing.
Future<void> _tabletScenes(WidgetTester tester, String p) async {
  final h = await _start(tester, settings: const EnlargerSettings(keepRaw: true));
  await shot(tester, '${p}_enlarger');
  await _again(tester, h, '${p}_again');
  Future<void> sheet(Key open, String name) async {
    await tester.tap(find.byKey(open));
    await tester.pumpAndSettle();
    await shot(tester, name);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
  }

  await sheet(const ValueKey('roll-more'), '${p}_roll');
  await sheet(const ValueKey('tablet-film'), '${p}_film');
  await sheet(const ValueKey('paper-card'), '${p}_paper');
  await sheet(const ValueKey('source-button'), '${p}_source');
  h.engine.delay = const Duration(seconds: 4);
  h.engine.failing.add('010-'); // the error list in the darkroom and with the lights on
  await tester.tap(find.byKey(const ValueKey('expose')));
  await tester.pump();
  for (var i = 0; i < 6; i++) {
    await settle(tester, rounds: 1);
  }
  await shot(tester, '${p}_darkroom');
  h.engine.delay = Duration.zero;
  for (var i = 0; i < 60 && !(h.ui.session?.lit ?? false); i++) {
    await settle(tester, rounds: 1);
    await tester.pump(const Duration(milliseconds: 1300));
  }
  await tester.pump(const Duration(seconds: 2));
  await shot(tester, '${p}_lit');
  await tester.pump(const Duration(seconds: 61));
}

void main() {
  setUpAll(loadAppFonts);

  testWidgets('phone screens', (tester) async {
    setScreen(tester, 390, 844);
    await _phoneScenes(tester);
  }, skip: _dir == null);

  testWidgets('phone landscape', (tester) async {
    setScreen(tester, 915, 412);
    await _start(tester);
    await shot(tester, 'phone_land_rolls');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);

  testWidgets('tablet screens', (tester) async {
    setScreen(tester, 1280, 800);
    await _tabletScenes(tester, 'tablet');
  }, skip: _dir == null);

  testWidgets('tablet portrait', (tester) async {
    setScreen(tester, 800, 1280);
    await _start(tester);
    await shot(tester, 'tablet_port_enlarger');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);

  testWidgets('start', (tester) async {
    setScreen(tester, 390, 844);
    await _start(tester, card: false);
    await shot(tester, 'phone_B1_start');
    setScreen(tester, 1280, 800);
    await tester.pump();
    await shot(tester, 'tablet_connect');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);
}
