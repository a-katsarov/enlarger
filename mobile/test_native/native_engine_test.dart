// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// NativeDarkroomEngine (lib/engine/native_engine.dart) on the host build of the shared core
// (../core, the same library the desktop app develops with): the Dart FFI side must give the
// same bytes as the mfdev tool.
//
//   tools/test_engine_host.sh            (builds core/build/host/libmfdev.so + mfdev, then runs this)
//
// Needs a real CR2: MFDEV_TEST_RAW (default: the first card's IMG_8893.CR2). Skipped without it.
import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/engine/engine.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/look.dart';
import 'package:mfilm_enlarger/domain/papers.dart';
import 'package:mfilm_enlarger/domain/print_exif.dart';
import 'package:mfilm_enlarger/domain/print_format.dart';
import 'package:mfilm_enlarger/engine/native_engine.dart';

final root = Directory.current.path;
final raw = Platform.environment['MFDEV_TEST_RAW'] ?? '${Platform.environment['HOME']}/Photos/M-Film/001-2026-12-05/RAW/IMG_8893.CR2';
final cli = Platform.environment['MFDEV_CLI'] ?? '$root/../core/build/host/mfdev';
final data = '$root/../core/data';

Future<List<int>> cliOut(List<String> args, String out) async {
  final r = await Process.run(cli, [...args, '--data', data]);
  if (r.exitCode != 0) throw Exception('mfdev: ${r.stderr}');
  return File(out).readAsBytes();
}

/// The width in a JPEG's frame header (SOF0..SOF15, not DHT/JPG/DAC).
int jpegWidth(List<int> b) {
  var i = 2;
  while (i + 9 < b.length) {
    if (b[i] != 0xFF) return -1;
    final m = b[i + 1];
    final len = (b[i + 2] << 8) | b[i + 3];
    if (m >= 0xC0 && m <= 0xCF && m != 0xC4 && m != 0xC8 && m != 0xCC) return (b[i + 7] << 8) | b[i + 8];
    i += 2 + len;
  }
  return -1;
}

Future<List<DevelopProgress>> run(NativeDarkroomEngine e, String rawPath, String out, DevelopOptions o) =>
    e.develop(rawPath, out, o).toList();

void main() {
  final missing = <String>[
    if (Platform.environment['MFDEV_LIB'] == null) 'MFDEV_LIB not set',
    if (!File(raw).existsSync()) 'no RAW at $raw',
    if (!File(cli).existsSync()) 'no $cli (core/tools/build_host.sh)',
  ];
  final skip = missing.isEmpty ? null : missing.join(', ');
  late Directory tmp;
  late NativeDarkroomEngine engine;

  setUpAll(() async {
    if (skip != null) return;
    tmp = await Directory.systemTemp.createTemp('mfdev_test_');
    engine = NativeDarkroomEngine();
    await engine.init(data);
  });
  tearDownAll(() async {
    if (skip == null) await tmp.delete(recursive: true);
  });

  test('develop (--half) gives the mfdev bytes, with progress', () async {
    final want = await cliOut(['develop', raw, '${tmp.path}/cli.jpg', '--film', 'portra400', '--half'], '${tmp.path}/cli.jpg');
    final out = '${tmp.path}/dart.jpg';
    final ps = await run(engine, raw, out, const DevelopOptions(filmKey: 'portra400', half: true));
    expect(ps.last.stage, 'done', reason: '${ps.last.error}');
    expect(ps.last.outPath, out);
    for (var i = 1; i < ps.length; i++) {
      expect(ps[i].fraction, greaterThanOrEqualTo(ps[i - 1].fraction));
    }
    expect(ps.map((p) => p.stage).toSet().length, greaterThan(3));
    expect(await File(out).readAsBytes(), want);
    // half the RAW's width, whichever camera the test RAW is from (the CLI's JPEG says it)
    expect(engine.lastInfo?['w'], jpegWidth(want));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('a staged copy under another name keeps the grain with frameName', () async {
    final staged = '${tmp.path}/3f9a0c1d2e4b.CR2';
    await Link(staged).create(raw);
    final ref = await File('${tmp.path}/dart.jpg').readAsBytes();
    final a = '${tmp.path}/named.jpg', b = '${tmp.path}/unnamed.jpg';
    final o = DevelopOptions(filmKey: 'portra400', half: true, frameName: raw.split('/').last);
    expect((await run(engine, staged, a, o)).last.stage, 'done');
    expect(await File(a).readAsBytes(), ref);
    expect((await run(engine, staged, b, const DevelopOptions(filmKey: 'portra400', half: true))).last.stage, 'done');
    expect(await File(b).readAsBytes(), isNot(ref));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('preview gives the mfdev bytes; again from the cache', () async {
    final want = await cliOut(['preview', raw, '${tmp.path}/pv.jpg', '--film', 'trix400', '--long-edge', '1296'], '${tmp.path}/pv.jpg');
    final pv = await engine.preview(raw, 'trix400', 0, longEdge: 1296);
    expect(pv, want);
    final pv2 = await engine.preview(raw, 'trix400', 0.5, longEdge: 1296);
    expect(pv2.sublist(0, 2), [0xff, 0xd8]);
    expect(pv2, isNot(want));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('another paper gives the mfdev bytes; the usual one, asked for by its key, the same print as none', () async {
    final want = await cliOut(['preview', raw, '${tmp.path}/pp.jpg', '--film', 'hp5', '--long-edge', '700', '--paper', 'kodak-ektalure'], '${tmp.path}/pp.jpg');
    final plain = await engine.preview(raw, 'hp5', 0, longEdge: 700);
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'paper': 'kodak-ektalure'}), want);
    expect(want, isNot(plain));
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'paper': 'ilford-multigrade-iv-rc'}), plain);
    final t = await engine.paperTones('hp5');
    expect(t.length, 9);
    expect(PaperTones.fromJson(t['ilford-multigrade-iv-rc'])!.r, [for (var i = 0; i < 256; i++) i]);
    expect(PaperTones.fromJson(t['kodak-ektalure'])!.r.first, greaterThan(20), reason: 'a lighter black');
    expect(await engine.paperTones('velvia50'), isEmpty, reason: 'a slide');
    await expectLater(engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'paper': 'kodak-endura-premier'}), throwsException);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('a colour filter gives the mfdev bytes; none, or on a colour film, the same print as without', () async {
    final want = await cliOut(
        ['preview', raw, '${tmp.path}/pf.jpg', '--film', 'hp5', '--long-edge', '700', '--filter', '25', '--paper', 'kodak-ektalure'], '${tmp.path}/pf.jpg');
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'filter': '25', 'paper': 'kodak-ektalure'}), want);
    final plain = await engine.preview(raw, 'hp5', 0, longEdge: 700);
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'paper': 'kodak-ektalure'}), isNot(want));
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'filter': Look.noFilter}), plain);
    expect(await engine.preview(raw, 'portra400', 0, longEdge: 700, options: {'filter': '25'}), await engine.preview(raw, 'portra400', 0, longEdge: 700));
    await expectLater(engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'filter': '29'}), throwsException);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('the filters the app offers for each film are the core\'s own', () async {
    final films = FilmCatalog.parse(File('$data/films.json').readAsStringSync(), filtersJson: File('$data/filters.json').readAsStringSync());
    for (final f in films.films) {
      expect([for (final x in await engine.filters(f.key)) (x['key'], x['name'], x['number'], x['factor'])],
          [for (final x in films.filters.forFilm(f)) (x.key, x.name, x.number, x.factor)], reason: f.key);
    }
    expect(await engine.filters('hp5'), hasLength(8));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('a print through a filter says so after the film, and the film is read back from it', () async {
    final films = FilmCatalog.parse(File('$data/films.json').readAsStringSync(), papersJson: File('$data/papers.json').readAsStringSync());
    for (final (extra, says) in [
      ({'filter': '25', 'paper': 'kodak-ektalure'}, ' through a red filter on a paper like KODAK Ektalure'),
      ({'filter': '21'}, ' through an orange filter'),
      ({'filter': 'collodion'}, ' like wet collodion'),
      (const <String, Object?>{}, ''),
    ]) {
      final out = '${tmp.path}/says.jpg';
      final last = (await run(engine, raw, out, DevelopOptions(filmKey: 'hp5', half: true, filmNote: films['hp5']!.exifTitle, extra: extra))).last;
      expect(last.error, isNull);
      final desc = jpegDescription(await File(out).readAsBytes());
      expect(desc, 'Enlarger, like ILFORD HP5 Plus$says');
      expect(films.byTitle(desc!)?.key, 'hp5');
    }
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('the date in the corner gives the mfdev bytes; not asked for, the preview without it', () async {
    final want = await cliOut(
        ['preview', raw, '${tmp.path}/date.jpg', '--film', 'hp5', '--long-edge', '700', '--date', '--when', '2026-12-06 10:20:30'], '${tmp.path}/date.jpg');
    final plain = await engine.preview(raw, 'hp5', 0, longEdge: 700);
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'date': true, 'when': '2026-12-06 10:20:30'}), want);
    expect(want, isNot(plain));
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'when': '2026-12-06 10:20:30'}), plain);
    expect(await engine.preview(raw, 'hp5', 0, longEdge: 700, options: {'date': true}), isNot(plain), reason: "the RAW's own date");
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('a frame read ahead: kept for its preview, the same print; cancelled, not kept', () async {
    final copy = '${tmp.path}/ahead.CR2', other = '${tmp.path}/other.CR2';
    await File(raw).copy(copy);
    await File(raw).copy(other);
    final want = await cliOut(['preview', copy, '${tmp.path}/ahead.jpg', '--film', 'trix400', '--long-edge', '1100'],
        '${tmp.path}/ahead.jpg');
    expect(await engine.prefetchPreview(copy, 'trix400', longEdge: 1100).done, isTrue, reason: 'read');
    expect(await engine.prefetchPreview(copy, 'trix400', longEdge: 1100).done, isFalse, reason: 'kept already');
    expect(await engine.preview(copy, 'trix400', 0, longEdge: 1100), want);
    final p = engine.prefetchPreview(other, 'trix400', longEdge: 1100)..cancel();
    expect(await p.done, isFalse, reason: 'cancelled');
    expect(await engine.prefetchPreview(other, 'trix400', longEdge: 1100).done, isTrue, reason: 'not kept when cancelled');
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('the print size from the tags is the one develop gives, with the border at half size', () async {
    final size = await engine.frameSize(raw);
    expect(size, isNotNull);
    final r = await engine.developWithInfo(
        raw, '${tmp.path}/sized.jpg', const DevelopOptions(filmKey: 'portra400', half: true, border: true));
    expect(r.status, 0, reason: r.error);
    expect(printSize(size!, half: true, border: true), (r.info['w'], r.info['h']));
    await File('${tmp.path}/not-a-raw.CR2').writeAsString('not a RAW');
    expect(await engine.frameSize('${tmp.path}/not-a-raw.CR2'), isNull);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('embedded JPEG', () async {
    final j = await engine.embeddedJpeg(raw);
    expect(j, isNotNull);
    expect(j!.sublist(0, 2), [0xff, 0xd8]);
    expect(j.length, greaterThan(100000));
  }, skip: skip);

  test('cancel leaves no print', () async {
    final out = '${tmp.path}/cancelled.jpg';
    final first = Completer<void>();
    final sub = engine.develop(raw, out, const DevelopOptions(filmKey: 'portra400')).listen((p) {
      if (!first.isCompleted) first.complete();
    });
    await first.future;
    await sub.cancel();
    // the worker stops at its next check; give it time, then nothing may be left
    await Future<void>.delayed(const Duration(seconds: 8));
    expect(File(out).existsSync(), isFalse);
    expect(File('$out.part').existsSync(), isFalse);
  }, skip: skip, timeout: const Timeout(Duration(minutes: 2)));
}
