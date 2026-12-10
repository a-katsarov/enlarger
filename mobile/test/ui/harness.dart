// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A card, a library and a controller for the UI tests: the domain tests' synthetic card (test/support),
// its RAWs turned into small CR2-like files that carry a picture, so the prints in the tray have
// thumbnails; plus the app's fonts, so screenshots look like the app.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/app/app.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/domain/thumbnails.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/engine/engine.dart';
import 'package:mfilm_enlarger/ui/dev/dev_engine.dart';
import 'package:mfilm_enlarger/ui/l10n.dart';
import 'package:mfilm_enlarger/ui/ui_state.dart';

import '../support/fake_engine.dart';
import '../support/fixtures.dart';

/// A TIFF with IFD0 pointing at [jpeg] (what Cr2Header reads), padded to [size].
Uint8List fakeCr2(Uint8List jpeg, int size) {
  final b = ByteData(64);
  b.setUint8(0, 0x49);
  b.setUint8(1, 0x49);
  b.setUint16(2, 42, Endian.little);
  b.setUint32(4, 8, Endian.little);
  b.setUint16(8, 3, Endian.little);
  void entry(int i, int tag, int type, int value) {
    final p = 10 + i * 12;
    b.setUint16(p, tag, Endian.little);
    b.setUint16(p + 2, type, Endian.little);
    b.setUint32(p + 4, 1, Endian.little);
    if (type == 3) {
      b.setUint16(p + 8, value, Endian.little);
    } else {
      b.setUint32(p + 8, value, Endian.little);
    }
  }

  entry(0, 0x0111, 4, 64);
  entry(1, 0x0117, 4, jpeg.length);
  entry(2, 0x0112, 3, 1);
  final out = Uint8List(size);
  out.setAll(0, b.buffer.asUint8List());
  out.setAll(64, jpeg);
  return out;
}

class Harness {
  final Directory root;
  final EnlargerController c;
  final UiState ui;
  final FakeEngine engine;
  final FolderCardAccess access;
  Harness._(this.root, this.c, this.ui, this.engine, this.access);

  String get cardPath => '${root.path}/EOS_DIGITAL';

  /// Builds the card and library; [card]: the card is in and open (else the connect screen). The app's
/// language is the settings' (default 'system': the phone's, English in the tests unless
/// [setDeviceLocales] says otherwise).
  static Future<Harness> create({bool card = true, EnlargerSettings? settings}) async {
    final root = await Directory.systemTemp.createTemp('mfilm_ui_');
    await buildManifest(syntheticManifest(), root);
    await Directory('${root.path}/card').rename('${root.path}/EOS_DIGITAL');
    // the RAWs carry a picture: 40 times their size in the manifest, so equal sizes stay equal
    final photos = [
      for (var i = 0; i < 12; i++) File('test/ui/fixtures/photo${i.toString().padLeft(2, '0')}.jpg').readAsBytesSync(),
    ];
    var k = 0;
    for (final dir in ['${root.path}/EOS_DIGITAL', '${root.path}/lib']) {
      final files = Directory(dir).listSync(recursive: true).whereType<File>().where((f) => f.path.toUpperCase().endsWith('.CR2')).toList()
        ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        final size = f.lengthSync() * 40;
        final name = f.path.split('/').last;
        final jpeg = photos[(name.codeUnits.fold<int>(0, (a, b) => a + b) + k) % photos.length];
        f.writeAsBytesSync(size >= jpeg.length + 64 ? fakeCr2(jpeg, size) : Uint8List(size));
      }
      k++;
    }
    final settingsFile = File('${root.path}/settings.json');
    if (settings != null) await SettingsStore(settingsFile).save(settings);
    final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
        tablesTxt: File('test/fixtures/TABLES.txt').existsSync() ? File('test/fixtures/TABLES.txt').readAsStringSync() : null);
    final access = FolderCardAccess(card ? ['${root.path}/EOS_DIGITAL'] : []);
    final engine = _PictureEngine();
    final c = EnlargerController(
      engine: engine,
      access: access,
      library: DirectoryLibrary('${root.path}/lib'),
      films: films,
      settingsStore: SettingsStore(settingsFile),
      cacheDir: Directory('${root.path}/cache'),
      encoder: passthroughEncoder,
      pollInterval: Duration.zero,
    );
    await c.start(lifecycle: false);
    if (card) {
      for (var i = 0; i < 200 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }
    return Harness._(root, c, UiState(), engine, access);
  }

  Future<void> dispose() async {
    c.dispose();
    try {
      await root.delete(recursive: true);
    } catch (_) {}
  }
}

/// The app's fonts (tests use a placeholder font otherwise).
Future<void> loadAppFonts() async {
  Future<ByteData> f(String p) => rootBundle.load(p);
  final fira = FontLoader('Fira Sans')
    ..addFont(f('assets/fonts/FiraSans-Medium.ttf'))
    ..addFont(f('assets/fonts/FiraSans-SemiBold.ttf'))
    ..addFont(f('assets/fonts/FiraSans-Bold.ttf'));
  final oswald = FontLoader('Oswald')..addFont(f('assets/fonts/Oswald-SemiBold.ttf'));
  await fira.load();
  await oswald.load();
  try {
    final icons = FontLoader('MaterialIcons')..addFont(f('fonts/MaterialIcons-Regular.otf'));
    await icons.load();
  } catch (_) {
    // no icon font in the test bundle: icons show as boxes
  }
}

/// The phone's languages, most preferred first (the tests' default is en-US).
void setDeviceLocales(WidgetTester tester, List<Locale> locales) {
  tester.platformDispatcher.localesTestValue = locales;
  addTearDown(tester.platformDispatcher.clearLocalesTestValue);
}

/// A screen of [width] × [height] logical pixels.
void setScreen(WidgetTester tester, double width, double height, {double dpr = 2}) {
  tester.view.physicalSize = Size(width * dpr, height * dpr);
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.reset);
}

/// Lets real file I/O and image decoding run, then draws.
/// Each step of real I/O needs a turn of the real event loop and then a pump (the test's fake clock), so
/// many short rounds.
Future<void> settle(WidgetTester tester, {int rounds = 6}) async {
  for (var i = 0; i < rounds * 12; i++) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 4)));
    await tester.pump(const Duration(milliseconds: 5));
  }
}

const shotKey = ValueKey('shot');

/// A single screen in a bare app, with the app's localizations, in [locale].
Widget localized(Widget home, {Locale locale = const Locale('en')}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: supportedLocales,
      locale: locale,
      home: home,
    );

/// The app as main() runs it (its own localizations delegates and locale resolution).
Widget app(Harness h) => RepaintBoundary(key: shotKey, child: EnlargerApp(controller: h.c, ui: h.ui));

/// The tests' FakeEngine, whose pictures are real: the JPEG inside each fake CR2.
class _PictureEngine extends FakeEngine {
  final _dev = DevEngine();

  @override
  Future<Uint8List?> embeddedJpeg(String rawPath) async => await _dev.embeddedJpeg(rawPath) ?? super.embeddedJpeg(rawPath);

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200}) => _dev.preview(rawPath, filmKey, ev);

  @override
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options) async* {
    await for (final p in super.develop(rawPath, outPath, options)) {
      if (p.outPath != null) {
        final j = await _dev.embeddedJpeg(rawPath);
        if (j != null) await File(p.outPath!).writeAsBytes(j);
      }
      yield p;
    }
  }
}

/// Scrolls the rolls list until [f] is built and on screen.
Future<void> scrollTo(WidgetTester tester, Finder f) async {
  final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;
  await tester.scrollUntilVisible(f, 250, scrollable: list);
  await tester.pumpAndSettle();
}
