// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Screenshots of every screen at phone and tablet size, rendered on the host:
//   SHOTS_DIR=/some/folder flutter test test/ui/screenshots_test.dart
// Skipped without SHOTS_DIR. In English; SHOTS_LANG=bg for Bulgarian.
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/look.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/phone/sheet.dart';
import 'package:mfilm_enlarger/ui/widgets/film_box.dart';
import 'package:mfilm_enlarger/ui/widgets/filter_box.dart';
import 'package:mfilm_enlarger/ui/widgets/paper_box.dart';

import '../support/fake_engine.dart';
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

Future<File> _picture() async {
  final jpg = File('test/ui/fixtures/photo03.jpg').readAsBytesSync();
  final dir = await Directory.systemTemp.createTemp('mfilm_shot_');
  addTearDown(() => dir.deleteSync(recursive: true));
  return File('${dir.path}/a.CR2')..writeAsBytesSync(fakeCr2(jpg, jpg.length + 64));
}

Future<Harness> _start(WidgetTester tester, {bool card = true, EnlargerSettings? settings, FakeEngine? using, int unrolled = 0}) async {
  late Harness h;
  settings = (settings ?? const EnlargerSettings()).copyWith(language: _lang);
  await tester.runAsync(() async => h = await Harness.create(card: card, settings: settings, using: using, unrolled: unrolled));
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
    await tester.ensureVisible(find.byKey(open));
    await tester.pumpAndSettle();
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
  await sheet(const ValueKey('roll-ev'), 'phone_roll_ev');
  // the film: from the roll's ⋯
  await tester.ensureVisible(find.byKey(const ValueKey('roll-more')));
  await tester.pumpAndSettle();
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
    await tester.ensureVisible(find.byKey(open));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(open));
    await tester.pumpAndSettle();
    await shot(tester, name);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
  }

  await sheet(const ValueKey('roll-more'), '${p}_roll');
  await sheet(const ValueKey('look-film'), '${p}_film');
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

/// Pictures in black and white, as the film sees them through each filter: a rough mix of the three colours, so that the
/// screens can be told apart. (The core works it out from whole spectra.)
class _GreyEngine extends PictureEngine {
  static const _mix = <Object?, (double, double, double)>{
    null: (.3, .5, .2), '8': (.35, .6, .05), '15': (.45, .55, 0), '21': (.7, .3, 0), '25': (1, 0, 0), //
    '11': (.2, .75, .05), '58': (0, 1, 0), '47': (0, .1, .9), 'collodion': (0, .25, .75),
  };

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}}) async {
    final jpg = await super.preview(rawPath, filmKey, ev, longEdge: longEdge, options: options);
    if (filmKey != 'hp5') return jpg;
    final (r, g, b) = _mix[options['filter']]!;
    final codec = await ui.instantiateImageCodec(jpg);
    final img = (await codec.getNextFrame()).image;
    final rec = ui.PictureRecorder();
    final row = [r, g, b, 0.0, 0.0];
    Canvas(rec).drawImage(img, Offset.zero, Paint()..colorFilter = ColorFilter.matrix([...row, ...row, ...row, 0, 0, 0, 1, 0]));
    final out = await rec.endRecording().toImage(img.width, img.height);
    return (await out.toByteData(format: ui.ImageByteFormat.png))!.buffer.asUint8List();
  }
}

/// The filter, the film and the paper: closed, and each list down, for the whole roll and frame by frame.
Future<void> _lookScenes(WidgetTester tester, String p) async {
  final h = await _start(tester, using: _GreyEngine(), unrolled: 8);
  final r = await loadedRoll(tester, h);
  Future<void> made() async {
    for (var i = 0; i < 6; i++) {
      await settle(tester);
    }
  }

  Future<void> tap(String key) async {
    await tester.tap(find.byKey(ValueKey(key)));
    await tester.pumpAndSettle();
    await made();
  }

  h.c.setFilter(r, '25');
  h.ui.setFocus(r.key, r.frames[1].name);
  await made();
  await shot(tester, '${p}_look');
  await tester.ensureVisible(find.byKey(const ValueKey('look-paper')));
  await tap('look-paper');
  await shot(tester, '${p}_look_papers');
  await tap('look-paper');
  await tester.ensureVisible(find.byKey(const ValueKey('look-mode-frame')));
  await tap('look-mode-frame');
  h.c.setFilter(r, '15', frame: r.frames[1].name);
  await tap('look-filter');
  await shot(tester, '${p}_look_filters');
  await tap('look-filter');
  h.c.applyLook(r, r.frames[1].name);
  await made();
  await shot(tester, '${p}_look_applied');
  h.c.undoLook(r);
  h.c.setLookMode(r, LookMode.roll);
  await made();
  await shot(tester, '${p}_look_kept');
  h.c.setLookMode(r, LookMode.frame);
  h.c.setFilm(r, 'portra400');
  await made();
  await shot(tester, '${p}_look_colour');
  h.c.setFilm(r, 'velvia50');
  await made();
  await shot(tester, '${p}_look_slide');
  await tester.pump(const Duration(seconds: 61));
}

void main() {
  setUpAll(loadAppFonts);

  for (final (p, w, h) in const [('phone', 390.0, 844.0), ('phone_narrow', 320.0, 568.0), ('phone_land', 915.0, 412.0), ('tablet', 1280.0, 800.0), ('tablet_port', 800.0, 1280.0)]) {
    testWidgets('$p: the filter, the film and the paper', (tester) async {
      setScreen(tester, w, h);
      await _lookScenes(tester, p);
    }, skip: _dir == null);
  }

  testWidgets('the filters\' sleeves', (tester) async {
    setScreen(tester, 960, 640);
    late Uint8List jpg;
    await tester.runAsync(() async => jpg = await _GreyEngine().preview((await _picture()).path, 'hp5', 0));
    final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
        papersJson: File('assets/data/papers.json').readAsStringSync(), filtersJson: File('assets/data/filters.json').readAsStringSync());
    final pic = Image.memory(jpg, fit: BoxFit.cover, width: double.infinity, height: double.infinity);
    await tester.pumpWidget(RepaintBoundary(
      key: shotKey,
      child: localized(
        locale: Locale(_lang),
        Scaffold(
          backgroundColor: const Color(0xFF0A0505),
          body: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              SizedBox(width: 190, child: FilterBox(films.filters.filters[3], picture: pic)),
              SizedBox(width: 280, child: FilmBox(film: films['hp5'], filmKey: 'hp5', top: 'ILFORD')),
              SizedBox(width: 190, child: PaperBox(films.papers.papers.first, picture: pic)),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final f in [null, ...films.filters.filters]) SizedBox(width: 90, child: FilterBox(f, picture: pic)),
            ]),
            Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final f in [null, ...films.filters.filters]) SizedBox(width: 58, child: FilterBox(f, picture: pic, small: true)),
            ]),
          ]),
        ),
      ),
    ));
    await shot(tester, 'filter_boxes');
  }, skip: _dir == null);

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
