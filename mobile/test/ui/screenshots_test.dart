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
import 'package:mfilm_enlarger/ui/rolls/roll_parts.dart';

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

Future<void> _scenes(WidgetTester tester, String p, {required bool tablet}) async {
  final h = await _start(tester, settings: const EnlargerSettings(keepRaw: true, thumbSize: 'm'));
  await shot(tester, '${p}_rolls');
  if (tablet) {
    await tester.tap(find.text(_l.frames).first);
    await tester.pumpAndSettle();
    await shot(tester, '${p}_roll_open');
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await shot(tester, '${p}_menu');
    await tester.tapAt(const Offset(4, 4));
    await tester.pumpAndSettle();
  } else {
    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    await shot(tester, '${p}_menu');
    Navigator.of(tester.element(find.byType(ListTile).first)).pop();
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Kodak Ektar 100'));
    await tester.tap(find.text('Kodak Ektar 100'));
    await tester.pumpAndSettle();
    await shot(tester, '${p}_roll_open');
    await tester.longPress(find.byType(FrameTile).first);
    await tester.pumpAndSettle();
    await shot(tester, '${p}_frame_menu');
    Navigator.of(tester.element(find.byType(ListTile).first)).pop();
    await tester.pumpAndSettle();
  }
  // the delete confirmation
  final trash = find.byTooltip(_l.deleteFromCardTip);
  await tester.tap(trash.first);
  await settle(tester, rounds: 40);
  await tester.pumpAndSettle();
  await shot(tester, '${p}_delete');
  await tester.tap(find.text(_l.cancel));
  await tester.pumpAndSettle();
  // from the phone
  final phone = find.byTooltip(_l.deleteFromPhoneTip);
  if (phone.evaluate().isNotEmpty) {
    await tester.ensureVisible(phone.first);
    await tester.tap(phone.first);
    await tester.pumpAndSettle();
    await shot(tester, '${p}_delete_phone');
    await tester.tap(find.text(_l.cancel));
    await tester.pumpAndSettle();
  }
  // settings
  await tester.tap(find.byTooltip(_l.settings));
  await tester.pumpAndSettle();
  await shot(tester, '${p}_settings');
  await tester.tap(find.byTooltip(_l.close).last);
  await tester.pumpAndSettle();
  // the develop drawer
  await tester.tap(find.text(_l.developEllipsis));
  await tester.pumpAndSettle();
  await shot(tester, '${p}_develop');
  h.engine.delay = const Duration(seconds: 4);
  h.engine.failing.add('010-'); // the error list in the darkroom and with the lights on
  await tester.tap(find.text(_l.startDeveloping));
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
    setScreen(tester, 412, 915);
    await _scenes(tester, 'phone', tablet: false);
  }, skip: _dir == null);

  testWidgets('phone landscape', (tester) async {
    setScreen(tester, 915, 412);
    await _start(tester);
    await shot(tester, 'phone_land_rolls');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);

  testWidgets('tablet screens', (tester) async {
    setScreen(tester, 1280, 800);
    await _scenes(tester, 'tablet', tablet: true);
  }, skip: _dir == null);

  testWidgets('tablet portrait', (tester) async {
    setScreen(tester, 800, 1280);
    await _start(tester);
    await tester.tap(find.text(_l.frames).first);
    await tester.pumpAndSettle();
    await shot(tester, 'tablet_port_rolls');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);

  testWidgets('connect', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, card: false);
    await shot(tester, 'phone_connect');
    setScreen(tester, 1280, 800);
    await tester.pump();
    await shot(tester, 'tablet_connect');
    await tester.pump(const Duration(seconds: 61));
  }, skip: _dir == null);
}
