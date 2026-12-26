// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Two rolls of one number and day (the camera counts from 001 again on a new card): each its own folder,
// NNN-YYYY-MM-DD and -2, its own entry in the list, its own choice and EV; the same roll read again goes back
// to its folder; an empty folder of the name is taken (lib/domain/roll_dirs.dart, as desktop/develop.py).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_exif.dart';
import 'package:mfilm_enlarger/domain/roll_dirs.dart';
import 'package:mfilm_enlarger/domain/scanner.dart';
import 'package:mfilm_enlarger/domain/selection.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/storage/directory_tree.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/storage/raw_staging.dart';

import 'support/fake_engine.dart';

final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
    tablesTxt: File('test/fixtures/TABLES.txt').readAsStringSync());

/// A print as the core writes one: a JPEG whose EXIF says when its frame was shot ("YYYY:MM:DD HH:MM:SS").
Uint8List printWithTime(String when) {
  final b = BytesBuilder();
  void u16(int v) => b.add([v & 0xFF, v >> 8]);
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, v >> 24]);
  b.add('II'.codeUnits);
  u16(42);
  u32(8);
  // IFD0: the Exif IFD's place
  u16(1);
  u16(0x8769);
  u16(4);
  u32(1);
  u32(26);
  u32(0);
  // the Exif IFD: DateTimeOriginal
  final t = [...ascii.encode(when), 0];
  u16(1);
  u16(0x9003);
  u16(2);
  u32(t.length);
  u32(44);
  u32(0);
  b.add(t);
  final tiff = b.toBytes();
  final app1 = [...'Exif'.codeUnits, 0, 0, ...tiff];
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, (app1.length + 2) >> 8, (app1.length + 2) & 0xFF, ...app1, 0xFF, 0xD9]);
}

String rollLog(String film, String loaded, List<String> shots) {
  final day = loaded.substring(0, 10);
  final b = StringBuffer('# ML film mode roll log (filmroll module)\nroll = 001\nfilm = $film\nexposures = 36\nloaded = $loaded\n\n');
  for (var i = 0; i < shots.length; i++) {
    b.write('${i + 1}  IMG_${(i + 1).toString().padLeft(4, '0')}.CR2  $day ${shots[i]}  f/5\n');
  }
  b.write('\n# rewound $day 20:00:00 after ${shots.length} of 36 frames\n');
  return b.toString();
}

void main() {
  late Directory root;
  late DirectoryLibrary library;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mfilm-rolldirs-');
    library = DirectoryLibrary('${root.path}/lib');
    await Directory('${root.path}/lib').create(recursive: true);
  });
  tearDown(() => root.delete(recursive: true));

  /// A card with roll 001 loaded at [loaded], its frames shot at [shots] (that day).
  Future<DirectoryTree> card(String name, String film, String loaded, List<String> shots) async {
    final d = Directory('${root.path}/$name/DCIM/100CANON');
    await d.create(recursive: true);
    await File('${d.path}/ROLL_001.TXT').writeAsString(rollLog(film, loaded, shots));
    for (var i = 1; i <= shots.length; i++) {
      await File('${d.path}/IMG_${i.toString().padLeft(4, '0')}.CR2').writeAsBytes(List.filled(2000, i));
    }
    return DirectoryTree('${root.path}/$name');
  }

  /// Roll 001's prints on the phone in [dir], shot at [shots] on 2026-02-10.
  Future<void> prints(String dir, List<String> shots) async {
    await Directory('${root.path}/lib/$dir').create(recursive: true);
    for (var i = 0; i < shots.length; i++) {
      await File('${root.path}/lib/$dir/IMG_${(i + 1).toString().padLeft(4, '0')}.jpg').writeAsBytes(printWithTime('2026:02:10 ${shots[i]}'));
    }
  }

  Future<ScanResult> scan(DirectoryTree source) => Scanner(films: films, library: library).scan(source);

  test("a print's shot time, from its EXIF", () {
    expect(jpegShotTime(printWithTime('2026:02:10 09:01:00')), '2026:02:10 09:01:00');
    expect(shotTime('2026:02:10 09:01:00'), shotTime('2026-02-10 09:01:00'));
    for (final n in ['001-2026-02-10', '001-2026-02-10-2', '001-2026-02-10-12']) {
      expect(rollDirName.hasMatch(n), isTrue, reason: n);
    }
    for (final n in ['001-2026-02-10-1', '001-2026-02-10-02', '001-2026-02-10-x', '01-2026-02-10']) {
      expect(rollDirName.hasMatch(n), isFalse, reason: n);
    }
  });

  test('two rolls 001 of one day: the second in -2, developed there, with its log beside its RAWs', () async {
    // the first card's roll 001, developed earlier: its prints in 001-2026-02-10
    await prints('001-2026-02-10', ['09:01:00', '09:02:00']);
    final b = await card('B', 'hp5', '2026-02-10 15:00:00', ['15:01:00', '15:02:00', '15:03:00']);
    final res = await scan(b);
    final r = res.rolls.single;
    expect((r.number, r.dirName, r.key), (1, '001-2026-02-10-2', '001-2026-02-10-2'));
    expect(r.undeveloped.length, 3, reason: 'the first roll\'s prints are not this one\'s');
    // developed with its RAWs kept: all of it into -2, nothing into the first roll's folder
    final engine = FakeEngine();
    final q = DevelopQueue(engine: engine, library: library, films: films,
        staging: RawStaging(Directory('${root.path}/cache/raw')), workDir: Directory('${root.path}/cache/develop'));
    final run = q.start(b, [DevelopJob(roll: r, only: {for (final f in r.usable) f.name})], const EnlargerSettings(keepRaw: true));
    final planned = <PlannedFrame>[];
    run.events.listen((e) {
      if (e is DevelopStarted) planned.addAll(e.frames);
    });
    final fin = await run.done;
    expect((fin.developed, fin.failed), (3, 0));
    expect({for (final p in planned) p.roll}, {'001-2026-02-10-2'});
    expect({for (final p in planned) p.number}, {1});
    final first = Directory('${root.path}/lib/001-2026-02-10').listSync().map((e) => e.path.split('/').last).toList()..sort();
    expect(first, ['IMG_0001.jpg', 'IMG_0002.jpg']);
    final second = Directory('${root.path}/lib/001-2026-02-10-2').listSync().map((e) => e.path.split('/').last).toSet();
    expect(second, {'001-2026-02-10-2-hp5', 'RAW'});
    final made = Directory('${root.path}/lib/001-2026-02-10-2/001-2026-02-10-2-hp5').listSync().map((e) => e.path.split('/').last).toSet();
    expect(made, {'IMG_0001.jpg', 'IMG_0002.jpg', 'IMG_0003.jpg'});
    expect(File('${root.path}/lib/001-2026-02-10-2/RAW/ROLL_001.TXT').existsSync(), isTrue);
    // read again: the same roll, in the same folder, nothing left to develop
    final again = (await scan(b)).rolls.single;
    expect((again.dirName, again.undeveloped.length), ('001-2026-02-10-2', 0));
  });

  test('two rolls 001 kept on the phone: two entries, each with its own choice and EV', () async {
    for (final (dir, film, loaded, shots) in [
      ('001-2026-02-10', 'portra400', '2026-02-10 09:00:00', ['09:01:00', '09:02:00']),
      ('001-2026-02-10-2', 'hp5', '2026-02-10 15:00:00', ['15:01:00']),
    ]) {
      final raw = Directory('${root.path}/lib/$dir/RAW');
      await raw.create(recursive: true);
      await File('${raw.path}/ROLL_001.TXT').writeAsString(rollLog(film, loaded, shots));
      for (var i = 1; i <= shots.length; i++) {
        await File('${raw.path}/IMG_000$i.CR2').writeAsBytes(List.filled(2000, i));
      }
    }
    final res = await scan(library.raws);
    expect([for (final r in res.rolls) (r.number, r.film, r.key, r.frames.length)], [
      (1, 'portra400', '001-2026-02-10', 2),
      (1, 'hp5', '001-2026-02-10-2', 1),
    ]);
    expect(res.newestFirst.first.key, '001-2026-02-10-2', reason: 'of one number, the later one on top');
    final a = res.rolls[0], b = res.rolls[1];
    final s = Selection()..reset(res.rolls);
    // a fresh scan chooses only the roll on the enlarger: the later of the two
    expect(s.of(a), isEmpty);
    expect(s.of(b), {'IMG_0001'});
    s.toggleRoll(a);
    expect(s.of(a), {'IMG_0001', 'IMG_0002'});
    s.toggleFrame(a, 'IMG_0001');
    s.stepRollEv(b, 1);
    s.stepEv(a, 'IMG_0002', -1 / 3);
    expect(s.of(a), {'IMG_0002'});
    expect(s.of(b), {'IMG_0001'});
    expect((s.rollEvOf(a), s.rollEvOf(b)), (0.0, 1.0));
    expect(s.frameEv(a, 'IMG_0002'), closeTo(-1 / 3, 1e-9));
    expect(s.frameEv(b, 'IMG_0002'), 0.0);
    final jobs = s.takeJobs(res.rolls);
    expect([for (final j in jobs) j.roll.key], ['001-2026-02-10', '001-2026-02-10-2']);
    expect(jobs[0].evOf('IMG_0002'), -0.33);
    expect(jobs[1].frameEv, {'IMG_0001': 1.0});
  });

  test('the same roll read again goes back to its own folder, by its prints or by its kept log', () async {
    await prints('001-2026-02-10', ['15:01:00']);
    final b = await card('B', 'hp5', '2026-02-10 15:00:00', ['15:01:00', '15:02:00']);
    var r = (await scan(b)).rolls.single;
    expect((r.dirName, r.frames.first.developed, r.frames[1].developed), ('001-2026-02-10', true, false));
    // with no print left, its log beside its RAW copies says it is the same roll
    await File('${root.path}/lib/001-2026-02-10/IMG_0001.jpg').delete();
    await Directory('${root.path}/lib/001-2026-02-10/RAW').create();
    await File('${root.path}/lib/001-2026-02-10/RAW/ROLL_001.TXT').writeAsString(rollLog('hp5', '2026-02-10 15:00:00', ['15:01:00']));
    r = (await scan(b)).rolls.single;
    expect(r.dirName, '001-2026-02-10');
    // another roll's log there: the card's roll goes to -2, and that one is listed in its own folder
    await File('${root.path}/lib/001-2026-02-10/RAW/ROLL_001.TXT').writeAsString(rollLog('portra400', '2026-02-10 09:00:00', ['09:01:00']));
    final rolls = (await scan(b)).rolls;
    expect([for (final x in rolls) (x.dirName, x.onCard, x.film)], [('001-2026-02-10-2', true, 'hp5'), ('001-2026-02-10', false, 'portra400')]);
  });

  test('an empty folder of the name is taken, not passed over', () async {
    await Directory('${root.path}/lib/001-2026-02-10').create(recursive: true);
    final b = await card('B', 'hp5', '2026-02-10 15:00:00', ['15:01:00']);
    expect((await scan(b)).rolls.single.dirName, '001-2026-02-10');
  });
}
