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
import 'package:mfilm_enlarger/domain/models.dart';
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
  /// [legacy]: roll folders of prints in an older place (Pictures/M-Film), to be moved.
  /// [cfg]: the camera's settings file on the card (ML/SETTINGS/FILMOS.CFG).
  /// [using]: another engine than the one whose pictures are the JPEG inside each RAW.
  /// [unrolled]: that many RAW photos of another make (DCIM/100NIKON/DSC_000N.NEF) that no roll's log names.
  static Future<Harness> create(
      {bool card = true, EnlargerSettings? settings, List<String> legacy = const [], String? cfg, int unrolled = 0, FakeEngine? using}) async {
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
    for (final d in legacy) {
      await Directory('${root.path}/old/$d').create(recursive: true);
      for (final n in ['IMG_0001.jpg', 'IMG_0002.jpg']) {
        await File('${root.path}/old/$d/$n').writeAsBytes(photos[0]);
      }
    }
    for (var i = 1; i <= unrolled; i++) {
      final d = Directory('${root.path}/EOS_DIGITAL/DCIM/100NIKON');
      await d.create(recursive: true);
      final f = File('${d.path}/DSC_000$i.NEF');
      await f.writeAsBytes(fakeCr2(photos[i % photos.length], photos[i % photos.length].length + 200));
      await f.setLastModified(DateTime(2026, 12, 1, 10, 0, 10 - i));
    }
    if (cfg != null) {
      await Directory('${root.path}/EOS_DIGITAL/ML/SETTINGS').create(recursive: true);
      await File('${root.path}/EOS_DIGITAL/ML/SETTINGS/FILMOS.CFG').writeAsString(cfg);
    }
    final settingsFile = File('${root.path}/settings.json');
    if (settings != null) await SettingsStore(settingsFile).save(settings);
    final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
        tablesTxt: File('test/fixtures/TABLES.txt').existsSync() ? File('test/fixtures/TABLES.txt').readAsStringSync() : null,
        papersJson: File('assets/data/papers.json').readAsStringSync(),
        filtersJson: File('assets/data/filters.json').readAsStringSync());
    final access = FolderCardAccess(card ? ['${root.path}/EOS_DIGITAL'] : []);
    final engine = using ?? PictureEngine();
    final c = EnlargerController(
      engine: engine,
      access: access,
      library: DirectoryLibrary('${root.path}/lib', legacy: '${root.path}/old'),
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
  for (final (family, files) in const [
    ('Sofia Sans', ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']),
    ('Sofia Sans Condensed', ['SemiBold', 'Bold', 'ExtraBold']),
    ('Overpass Mono', ['Regular', 'Medium', 'SemiBold', 'Bold']),
    ('Oswald', ['Bold']),
  ]) {
    final loader = FontLoader(family);
    for (final w in files) {
      loader.addFont(f('assets/fonts/${family.replaceAll(' ', '')}-$w.ttf'));
    }
    await loader.load();
  }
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
/// The rolls by their numbers, as the fixtures' cards have one roll of each number.
extension RollsByNumber on Harness {
  /// The roll numbered [n], or null.
  Roll? rollNo(int n) => c.scan?.rolls.where((r) => r.number == n).firstOrNull;

  /// The key ([Roll.key]) of the roll numbered [n].
  String rk(int n) => rollNo(n)!.key;
}

Widget app(Harness h) => RepaintBoundary(key: shotKey, child: EnlargerApp(controller: h.c, ui: h.ui));

/// The tests' FakeEngine, whose pictures are real: the JPEG inside each fake CR2.
class PictureEngine extends FakeEngine {
  final _dev = DevEngine();

  @override
  Future<Uint8List?> embeddedJpeg(String rawPath) async => await _dev.embeddedJpeg(rawPath) ?? super.embeddedJpeg(rawPath);

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}}) {
    previewOptions.add(options);
    return _dev.preview(rawPath, filmKey, ev);
  }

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

/// [n] photos of another make on the card ([Harness.create]'s unrolled) loaded by hand as a roll of [film], put on the
/// enlarger: more frames than any roll of the fixtures has.
Future<Roll> loadedRoll(WidgetTester tester, Harness h, {String film = 'hp5'}) async {
  late int n;
  await tester.runAsync(() async => n = await h.c.loadRoll(film, [for (final p in h.c.scan!.unrolled) if (p.path.contains('NIKON')) p.path]));
  h.ui.phoneRoll = h.c.manualRoll(n)!.key;
  h.ui.touch();
  await settle(tester, rounds: 3);
  return h.c.manualRoll(n)!;
}

/// Scrolls the rolls list until [f] is built and on screen.
Future<void> scrollTo(WidgetTester tester, Finder f) async {
  final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last;
  await tester.scrollUntilVisible(f, 250, scrollable: list);
  await tester.pumpAndSettle();
}
