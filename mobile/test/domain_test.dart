// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The domain logic on fake cards: logs, rewinding, deleting, copying RAWs, developing, thumbnails,
// selection, settings and the card's presence.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/card_ops.dart';
import 'package:mfilm_enlarger/engine/engine.dart';
import 'package:mfilm_enlarger/domain/cr2_header.dart';
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_dirs.dart';
import 'package:mfilm_enlarger/domain/roll_log.dart';
import 'package:mfilm_enlarger/domain/scanner.dart';
import 'package:mfilm_enlarger/domain/selection.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/domain/thumbnails.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';
import 'package:mfilm_enlarger/storage/directory_tree.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/storage/raw_staging.dart';
import 'package:mfilm_enlarger/storage/tree_index.dart';

import 'support/fake_engine.dart';
import 'support/fixtures.dart';

final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
    tablesTxt: File('test/fixtures/TABLES.txt').readAsStringSync());

void main() {
  late Directory root;
  late DirectoryTree card;
  late DirectoryLibrary library;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mfilm-test-');
    await buildManifest(syntheticManifest(), root);
    card = DirectoryTree('${root.path}/card');
    library = DirectoryLibrary('${root.path}/lib');
  });
  tearDown(() => root.delete(recursive: true));

  Future<ScanResult> scan() => Scanner(films: films, library: library).scan(card);

  group('roll logs', () {
    test('header, frames, rewound line, CRLF and a damaged log', () async {
      final rolls = {for (final r in await readRolls(TreeIndex(card))) r.number: r};
      final r9 = rolls[9]!;
      expect(r9.film, 'ektar100');
      expect(r9.exposures, 12);
      expect(r9.loaded, '2026-10-12 08:30:00');
      expect(r9.rewound, isTrue);
      expect(r9.note, 'rewound 2026-10-12 08:30:00 after 3 of 12 frames');
      expect(r9.rewoundAfter, (shot: 3, of: 12));
      expect(r9.frames.map((f) => f.fstop), ['2.8', '2.8', '5.6']);
      expect(r9.dirName, '009-2026-10-12');
      // no f-stop on the line
      expect(rolls[10]!.frames.last.fstop, '');
      expect(rolls[10]!.rewound, isFalse);
      // the camera kept only the last line: broken, but rewound
      final r11 = rolls[11]!;
      expect(r11.broken, isTrue);
      expect(r11.rewound, isTrue);
      expect(r11.dirName, '011-0000-00-00');
      // CRLF and Adobe RGB: the frame is found as _MG_
      expect(rolls[7]!.frames.first.path, 'DCIM/100CANON/_MG_0701.CR2');
      expect(rolls[7]!.frames.last.path, 'DCIM/100CANON/IMG_0702.CR2');
      // two folders, one roll, frames in order
      expect(rolls[8]!.logs, ['DCIM/100CANON/ROLL_008.TXT', 'DCIM/101CANON/ROLL_008.TXT']);
      expect(rolls[8]!.frames.map((f) => f.no), [1, 2, 3, 4]);
    });

    test('the earliest loaded line wins; a log without header takes its day from the first frame', () {
      final r = RollLog(3);
      parseRollLog(r, 'loaded = 2026-12-05 21:22:34\nloaded = 2026-12-04 10:00:00\r', logDir: 'D', has: (_) => true);
      expect(r.loaded, '2026-12-04 10:00:00');
      final b = RollLog(4);
      parseRollLog(b, '1  IMG_1.CR2  2026-12-07 10:00:00  f/4\r\n', logDir: 'D', has: (_) => true);
      expect(b.broken, isFalse);
      expect(b.film, '');
      expect(b.dirName, '004-2026-12-07');
    });
  });

  group('scan', () {
    test('card rolls and the rolls only on the phone, with their places', () async {
      final res = await scan();
      expect(res.source, ScanSource.card);
      expect(res.newestFirst.map((r) => r.number), [12, 11, 10, 9, 8, 7, 6, 5]);
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      String place(PlaceTag p) => '${p.kind.name}${p.partial ? ' ${p.count}/${p.of}' : ''}';
      expect(r9.places.map(place), ['card', 'developed 1/3', 'rawCopy 1/3']);
      expect(r9.frames[1].read, LocalFile('${root.path}/lib/009-2026-10-12/RAW/IMG_0902.CR2'));
      expect(r9.frames[2].read, const CardFile('DCIM/100CANON/IMG_0903.CR2'));
      final r5 = res.rolls.firstWhere((r) => r.number == 5);
      expect(r5.onCard, isFalse);
      expect(r5.origin, RollOrigin.library);
      expect(r5.places.map(place), ['developed', 'rawCopy 1/2']);
      expect(res.rolls.firstWhere((r) => r.number == 10).inCamera, isTrue);
      expect(res.rolls.firstWhere((r) => r.number == 7).known, isFalse);
      expect(res.hasBothPlaces, isTrue);
    });

    test('a folder without DCIM is not a card', () async {
      await Directory('${root.path}/empty').create();
      expect(() => Scanner(films: films, library: library).scan(DirectoryTree('${root.path}/empty')),
          throwsA(isA<ScanException>().having((e) => e.code, 'code', 'no_dcim')));
    });
  });

  group('rewind', () {
    test('writes only filmroll.loaded = 0 and the rewound line', () async {
      final cfg = File('${root.path}/card/ML/SETTINGS/FILMOS.CFG');
      final before = cfg.readAsStringSync();
      final ops = CardOps(library: library, now: () => DateTime(2026, 12, 6, 9, 5, 7));
      final res = await ops.rewind(card, 10);
      expect(res.rewound, isTrue);
      expect(res.shot, 2);
      expect(res.left, 34);
      expect(cfg.readAsStringSync(), before.replaceFirst('filmroll.loaded = 1\r\n', 'filmroll.loaded = 0\r\n'));
      expect(File('${root.path}/card/DCIM/100CANON/ROLL_010.TXT').readAsStringSync(),
          endsWith('f/2.8\n2  IMG_1002.CR2  2026-10-21 18:11:00\n\n# rewound 2026-12-06 09:05:07 after 2 of 36 frames\n'));
      expect(File('${cfg.path}.tmp').existsSync(), isFalse);
      // and now it can be deleted
      expect((await ops.rewind(card, 10)).error, 'already');
      expect((await ops.deletePlan(card, [10])).first.ok, isTrue);
    });

    test('a roll the camera has not loaded: only the log, its own frame count', () async {
      final cfg = File('${root.path}/card/ML/SETTINGS/FILMOS.CFG');
      cfg.writeAsStringSync(cfg.readAsStringSync().replaceFirst('filmroll.roll = 10', 'filmroll.roll = 3'));
      final before = cfg.readAsStringSync();
      final res = await CardOps(library: library).rewind(card, 10);
      expect(res.rewound, isTrue);
      expect(res.cfg, isNull);
      expect(cfg.readAsStringSync(), before);
    });

    test('the log in the camera\'s current folder (filmroll.logdir)', () async {
      // roll 13 in the camera, across 100CANON and 101CANON, the camera writing into 101
      File('${root.path}/card/DCIM/100CANON/ROLL_013.TXT').writeAsStringSync('roll = 013\nfilm = gold200\nexposures = 12\nloaded = 2026-12-01 10:00:00\n');
      File('${root.path}/card/DCIM/101CANON/ROLL_013.TXT').writeAsStringSync('roll = 013\nfilm = gold200\nexposures = 12\nloaded = 2026-12-01 10:00:00\n');
      final cfg = File('${root.path}/card/ML/SETTINGS/FILMOS.CFG');
      cfg.writeAsStringSync('filmroll.loaded = 1\nfilmroll.roll = 13\nfilmroll.shot = 40\nfilmroll.logdir = 100\n');
      final dry = await CardOps(library: library).rewind(card, 13, dry: true);
      expect(dry.log, 'DCIM/100CANON/ROLL_013.TXT');
      expect(dry.shot, 12, reason: 'never more than the exposures');
      cfg.writeAsStringSync('filmroll.loaded = 1\nfilmroll.roll = 13\nfilmroll.logdir = 101\n');
      expect((await CardOps(library: library).rewind(card, 13, dry: true)).log, 'DCIM/101CANON/ROLL_013.TXT');
    });

    test('config helpers keep everything else', () {
      const t = '# c\r\n\r\nfilmroll.loaded = 1\r\nfilmroll.loaded2 = 1\r\nx = filmroll.loaded = 1\r\n';
      expect(CardOps.unloadedCfg(t), t.replaceFirst('filmroll.loaded = 1\r\n', 'filmroll.loaded = 0\r\n'));
      expect(CardOps.unloadedCfg('filmroll.loaded = 10\n'), 'filmroll.loaded = 10\n');
      expect(CardOps.cfgValues('a = 1\r\n b.c =  x y \r\n'), {'a': '1', 'b.c': 'x y'});
    });
  });

  group('delete from the card', () {
    test('refuses a roll in the camera and keeps everything outside its files', () async {
      final ops = CardOps(library: library);
      final res = await ops.delete(card, [10, 9]);
      expect(res.rolls[0].error, 'in_camera');
      expect(res.rolls[1].ok, isTrue);
      expect(res.deleted, isTrue);
      expect(File('${root.path}/card/DCIM/100CANON/IMG_1001.CR2').existsSync(), isTrue);
      expect(File('${root.path}/card/DCIM/100CANON/IMG_0901.CR2').existsSync(), isFalse);
      // the prints folder went with its last print and its ROLL009.TXT
      expect(Directory('${root.path}/card/DCIM/DEC1012').existsSync(), isFalse);
      expect(File('${root.path}/card/ML/SETTINGS/FILMOS.CFG').existsSync(), isTrue);
    });

    test('the plan counts what would be lost', () async {
      final p = (await CardOps(library: library).deletePlan(card, [9])).first;
      expect(p.raw, 3);
      expect(p.kept, 1);
      expect(p.undeveloped, 1);
      expect(p.prints, 3);
      expect(p.logNames, ['ROLL_009.TXT']);
      expect(p.printFolders, ['DEC1012', 'Sep0906 Portra400 2']);
    });

    test('the camera\'s day folders of any month, long and short names; look-alikes stay', () async {
      expect(['Dec1205 Portra800', 'Sep0906 Portra400 2', 'SEP0906', 'NOV1105B', 'jan0101'].every(printsDir.hasMatch), isTrue);
      expect(['DECOY', 'EOSMISC', 'NOV11', 'NOV1105BB', '100CANON', 'Nov1105x2'].any(printsDir.hasMatch), isFalse);
      await CardOps(library: library).delete(card, [6, 7, 9]);
      final dcim = Directory('${root.path}/card/DCIM').listSync().map((e) => e.path.split('/').last).toSet();
      expect(dcim.intersection({'Nov1105 Portra400', 'NOV1105B', 'Sep0906 Portra400 2', 'DEC1012'}), isEmpty);
      expect(dcim.containsAll({'DECOY', 'EOSMISC', 'NOV11', 'NOV1105BB'}), isTrue);
      expect(File('${root.path}/card/DCIM/DECOY/IMG_0901.JPG').existsSync(), isTrue);
    });

    test('a case-insensitive card: a RAW+JPEG JPEG is listed once', () async {
      final ci = DirectoryTree('${root.path}/card', caseInsensitive: true);
      final p = (await CardOps(library: library).deletePlan(ci, [12])).first;
      expect(p.files.where((f) => f.toUpperCase().endsWith('100CANON/IMG_1201.JPG')).length, 1);
      expect(p.jpegs, 1);
    });
  });

  group('copying RAWs', () {
    test('keep copies the RAWs and the log, once', () async {
      final ops = CardOps(library: library);
      final progress = <int>[];
      final a = await ops.keep(card, [9], onProgress: (p) => progress.add(p.done));
      expect((a.total, a.copied, a.failed), (3, 2, 0));
      expect(progress, [1, 2, 3]);
      final raw = '${root.path}/lib/009-2026-10-12/RAW';
      expect(File('$raw/IMG_0903.CR2').lengthSync(), 2300);
      expect(File('$raw/ROLL_009.TXT').readAsStringSync(), contains('IMG_0903.CR2'));
      expect(Directory(raw).listSync().where((e) => e.path.endsWith('.part')), isEmpty);
      final b = await ops.keep(card, [9]);
      expect(b.copied, 0);
    });

    test('a roll across two folders keeps a log of each', () async {
      await CardOps(library: library).keep(card, [8]);
      final raw = Directory('${root.path}/lib/008-2026-10-03/RAW');
      expect(raw.listSync().map((e) => e.path.split('/').last).where((n) => n.endsWith('.TXT')).toSet(),
          {'ROLL_008-100CANON.TXT', 'ROLL_008-101CANON.TXT'});
      // and the library now reads it without the card
      final lib = await Scanner(films: films, library: library).scan(library.raws);
      expect(lib.rolls.firstWhere((r) => r.number == 8).frames.length, 4);
    });
  });

  group('develop queue', () {
    late FakeEngine engine;
    DevelopQueue queue() => DevelopQueue(
          engine: engine,
          library: library,
          films: films,
          staging: RawStaging(Directory('${root.path}/cache/raw')),
          workDir: Directory('${root.path}/cache/develop'),
        );
    setUp(() => engine = FakeEngine());

    Future<(List<DevelopEvent>, DevelopFinished)> runJobs(List<DevelopJob> jobs, EnlargerSettings s, {void Function(DevelopRun)? during}) async {
      final run = queue().start(card, jobs, s);
      final events = <DevelopEvent>[];
      run.events.listen(events.add);
      during?.call(run);
      final fin = await run.done;
      await Future<void>.delayed(Duration.zero);
      return (events, fin);
    }

    test('a staged RAW in use is never removed: previews staging meanwhile cannot evict it (tablet bug)', () async {
      // the develop reads its staged copy while previews stage other RAWs into the same small cache
      final staging = RawStaging(Directory('${root.path}/cache/raw'), keep: 2);
      final others = Directory('${root.path}/card').listSync(recursive: true).whereType<File>()
          .where((f) => f.path.toUpperCase().endsWith('.CR2') && !f.path.endsWith('IMG_0903.CR2'))
          .map((f) => f.path.substring('${root.path}/card/'.length))
          .toList();
      expect(others.length, greaterThanOrEqualTo(3));
      final racing = _RacingEngine(() async {
        for (final o in others.take(3)) {
          await staging.stage(card, o, File('${root.path}/card/$o').lengthSync());
        }
      });
      final q = DevelopQueue(
          engine: racing, library: library, films: films, staging: staging, workDir: Directory('${root.path}/cache/develop'));
      final res = await scan();
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      final run = q.start(card, [DevelopJob(roll: r9, only: const {'IMG_0903'})], const EnlargerSettings());
      final events = <DevelopEvent>[];
      run.events.listen(events.add);
      final fin = await run.done;
      final errors = events.whereType<FrameDone>().where((e) => !e.ok).map((e) => e.error).toList();
      expect(errors, isEmpty, reason: 'the staged RAW was removed while developing');
      expect((fin.developed, fin.failed), (1, 0));
      expect(racing.raced, isTrue);
      // once released, it is an ordinary old copy again and goes with the next trim
      final developedFrom = racing.developed.single.$1;
      await staging.stage(card, others[3 % others.length], File('${root.path}/card/${others[3 % others.length]}').lengthSync());
      expect(File(developedFrom).existsSync(), isFalse);
    });

    test('a copy keeps its time when used again; the oldest by use go; none is made only to read ahead', () async {
      final slow = _SlowTree(card);
      final staging = RawStaging(Directory('${root.path}/cache/raw'), keep: 2);
      final raws = Directory('${root.path}/card').listSync(recursive: true).whereType<File>()
          .where((f) => f.path.toUpperCase().endsWith('.CR2'))
          .map((f) => (f.path.substring('${root.path}/card/'.length), f.lengthSync()))
          .take(3)
          .toList();
      expect(raws, hasLength(3));
      final (a, sa) = raws[0];
      final (b, sb) = raws[1];
      final (c3, sc) = raws[2];
      expect(await staging.leaseIfStaged(slow, a, sa), isNull);
      expect(slow.copies, 0, reason: 'nothing copied for a look');
      final pa = await staging.stage(slow, a, sa);
      final made = File(pa).lastModifiedSync();
      await Future<void>.delayed(const Duration(milliseconds: 1100));
      await staging.stage(slow, b, sb);
      final again = await staging.leaseIfStaged(slow, a, sa);
      expect(again?.path, pa);
      again!.release();
      expect((await staging.lease(slow, a, sa)).path, pa);
      expect(File(pa).lastModifiedSync(), made, reason: "the core's preview cache knows the copy by its time");
      expect(slow.copies, 2);
      // a was used after b: b is the oldest by use and goes when a third is made
      await staging.stage(slow, c3, sc);
      expect(File(pa).existsSync(), isTrue);
      expect(Directory('${root.path}/cache/raw').listSync().whereType<File>(), hasLength(2));
      expect(await staging.leaseIfStaged(slow, b, sb), isNull);
    });

    test('two stages of the same RAW at once copy it once and share it', () async {
      final slow = _SlowTree(card);
      final staging = RawStaging(Directory('${root.path}/cache/raw'), keep: 1);
      const path = 'DCIM/100CANON/IMG_0903.CR2';
      final size = File('${root.path}/card/$path').lengthSync();
      final a = staging.lease(slow, path, size);
      final b = staging.lease(slow, path, size);
      final (la, lb) = (await a, await b);
      expect(la.path, lb.path);
      expect(slow.copies, 1);
      expect(File(la.path).lengthSync(), size);
      // held by both: other stages cannot remove it until both let go
      final other = Directory('${root.path}/card').listSync(recursive: true).whereType<File>()
          .firstWhere((f) => f.path.toUpperCase().endsWith('.CR2') && !f.path.endsWith('IMG_0903.CR2'));
      final otherPath = other.path.substring('${root.path}/card/'.length);
      la.release();
      await staging.stage(card, otherPath, other.lengthSync());
      expect(File(la.path).existsSync(), isTrue, reason: 'still held by the second');
      lb.release();
      lb.release();
      await staging.stage(card, otherPath, other.lengthSync());
      await staging.stage(card, path, size); // touches it: now the other is the oldest
      expect(staging.inUse(la.path), isFalse);
    });

    test('skips what is developed, develops from a staged copy without “Keep a copy”', () async {
      final res = await scan();
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      final (events, fin) = await runJobs([DevelopJob(roll: r9, frameEv: const {'IMG_0902': 0.3, 'IMG_0903': -0.3})], const EnlargerSettings(quality: 90));
      expect((fin.total, fin.developed, fin.failed, fin.stopped), (2, 2, 0, false));
      // frame 2 from its copy on the phone, frame 3 staged from the card
      expect(engine.developed[0].$1, '${root.path}/lib/009-2026-10-12/RAW/IMG_0902.CR2');
      expect(engine.developed[1].$1, startsWith('${root.path}/cache/raw/'));
      final o = engine.developed[0].$3;
      expect((o.filmKey, o.ev, o.quality, o.filmNote), ('ektar100', 0.3, 90, 'Enlarger, like KODAK Ektar 100'));
      // the RAW's own names, though frame 3 is read from a hash-named staged copy; no date stamp asked
      expect(engine.developed.map((d) => d.$3.frameName), ['IMG_0902.CR2', 'IMG_0903.CR2']);
      expect(engine.developed.map((d) => d.$3.ev), [0.3, -0.3], reason: 'each frame its own EV');
      expect(engine.developed.map((d) => d.$3.when), [null, null]);
      expect(File('${root.path}/lib/009-2026-10-12/IMG_0903.jpg').readAsStringSync(), contains('ektar100'));
      expect(File('${root.path}/lib/009-2026-10-12/IMG_0901.jpg').lengthSync(), 500, reason: 'not developed again');
      expect(Directory('${root.path}/lib/009-2026-10-12/RAW').listSync().length, 3, reason: 'no new copies');
      expect(events.whereType<FrameDone>().length, 2);
      expect(Directory('${root.path}/cache/develop').listSync(), isEmpty);
    });

    test('with “Keep a copy” the RAW and the log are copied first and developed from the copy', () async {
      final res = await scan();
      final r12 = res.rolls.firstWhere((r) => r.number == 12);
      final (_, fin) = await runJobs([DevelopJob(roll: r12, mode: PrintMode.newVersion, film: 'portra160')], const EnlargerSettings(keepRaw: true, half: true, date: true));
      expect(fin.developed, 2);
      final raw = '${root.path}/lib/012-2026-11-01/RAW';
      expect(engine.developed.map((d) => d.$1), ['$raw/IMG_1201.CR2', '$raw/IMG_0001.CR2']);
      expect(File('$raw/ROLL_012.TXT').existsSync(), isTrue);
      expect(engine.developed.first.$3.filmKey, 'portra160');
      expect(engine.developed.first.$3.half, isTrue);
      expect(engine.developed.first.$3.frameName, 'IMG_1201.CR2');
      expect(engine.developed.first.$3.when, '2026-11-01 10:01:00', reason: 'the log\'s time, as develop.py --date');
      expect(engine.developed.first.$3.date, isTrue);
      expect(File('${root.path}/lib/012-2026-11-01/012-2026-11-01-portra160/IMG_1201.jpg').readAsStringSync(), contains('portra160'));
    });

    test('only the chosen frames; frames without RAW are told; a failure is counted', () async {
      final res = await scan();
      final r8 = res.rolls.firstWhere((r) => r.number == 8);
      final r6 = res.rolls.firstWhere((r) => r.number == 6);
      engine.failing.add('IMG_0001');
      final (events, fin) = await runJobs([
        DevelopJob(roll: r8, only: {'IMG_9999', 'IMG_0001'}),
        DevelopJob(roll: r6),
      ], const EnlargerSettings());
      expect((fin.total, fin.developed, fin.failed), (2, 1, 1));
      expect(events.whereType<DevelopInfo>().map((e) => e.kind), contains(DevelopInfoKind.jpegOnly));
    });

    test('an unknown film is skipped', () async {
      final res = await scan();
      final r7 = res.rolls.firstWhere((r) => r.number == 7);
      final (events, fin) = await runJobs([DevelopJob(roll: r7)], const EnlargerSettings());
      expect(fin.total, 0);
      final info = events.whereType<DevelopInfo>().single;
      expect((info.kind, info.film, info.rollLabel), (DevelopInfoKind.unknownFilm, 'notafilm', '007'));
    });

    test('cancel stops after the frame in the developer, nothing half-made stays', () async {
      final res = await scan();
      final r8 = res.rolls.firstWhere((r) => r.number == 8);
      engine.delay = const Duration(milliseconds: 50);
      late DevelopRun run;
      engine.onDevelop = (raw) {
        if (engine.developed.length == 2) run.cancel();
      };
      final (_, fin) = await runJobs([DevelopJob(roll: r8)], const EnlargerSettings(), during: (r) => run = r);
      expect(fin.stopped, isTrue);
      expect(fin.developed, 1);
      expect(engine.developed.length, 2);
      final prints = Directory('${root.path}/lib/008-2026-10-03/008-2026-10-03-gold200').listSync().map((e) => e.path.split('/').last).toList();
      expect(prints, ['IMG_9998.jpg']);
      expect(Directory('${root.path}/cache/develop').listSync(), isEmpty);
    });
  });

  group('thumbnails', () {
    Uint8List tiff(int jpegOff, int jpegLen, int orient) {
      final b = ByteData(jpegOff + jpegLen);
      b.setUint8(0, 0x49);
      b.setUint8(1, 0x49);
      b.setUint16(2, 42, Endian.little);
      b.setUint32(4, 16, Endian.little);
      b.setUint16(16, 3, Endian.little);
      void entry(int i, int tag, int type, int value) {
        final p = 18 + i * 12;
        b.setUint16(p, tag, Endian.little);
        b.setUint16(p + 2, type, Endian.little);
        b.setUint32(p + 4, 1, Endian.little);
        if (type == 3) {
          b.setUint16(p + 8, value, Endian.little);
        } else {
          b.setUint32(p + 8, value, Endian.little);
        }
      }

      entry(0, 0x0111, 4, jpegOff);
      entry(1, 0x0112, 3, orient);
      entry(2, 0x0117, 4, jpegLen);
      b.setUint8(jpegOff, 0xFF);
      b.setUint8(jpegOff + 1, 0xD8);
      return b.buffer.asUint8List();
    }

    test('the CR2 header gives the embedded JPEG and the orientation', () {
      final h = Cr2Header.parse(tiff(200, 50, 6))!;
      expect((h.jpegOffset, h.jpegLength, h.orientation), (200, 50, 6));
      expect(Cr2Header.parse(Uint8List.fromList(utf8.encode('not a raw at all...'))), isNull);
    });

    test('a card RAW is read in part, a local RAW through the engine; both cached', () async {
      File('${root.path}/card/DCIM/100CANON/IMG_0903.CR2').writeAsBytesSync(tiff(300, 40, 8));
      final engine = FakeEngine();
      int? seenOrient;
      final cache = ThumbnailCache(
        dir: Directory('${root.path}/cache/thumbs'),
        engine: engine,
        encoder: (j, o, s) async {
          seenOrient = o;
          return (j, 'jpg');
        },
      );
      final f = await cache.thumb(const CardFile('DCIM/100CANON/IMG_0903.CR2'), card: card);
      expect(f!.readAsBytesSync().sublist(0, 2), [0xFF, 0xD8]);
      expect(f.lengthSync(), 40);
      expect(seenOrient, 8);
      expect(engine.embedded, isEmpty);
      final again = await cache.thumb(const CardFile('DCIM/100CANON/IMG_0903.CR2'), card: card);
      expect(again!.path, f.path);
      final local = await cache.thumb(LocalFile('${root.path}/lib/009-2026-10-12/RAW/IMG_0902.CR2'));
      expect(local, isNotNull);
      expect(engine.embedded, ['${root.path}/lib/009-2026-10-12/RAW/IMG_0902.CR2']);
    });

    // a real frame (read only): 1/30 s at ISO 800, the EXIF IFD at byte 446, well within the head read.
    // MFDEV_TEST_RAW names it (as in test_native); without it and without the file, the test is skipped.
    final realCr2 = Platform.environment['MFDEV_TEST_RAW'] ??
        '${Platform.environment['HOME']}/Photos/M-Film/001-2026-12-05/RAW/IMG_8893.CR2';
    final haveReal = File(realCr2).existsSync();

    test('a real CR2 header gives the shutter speed and ISO', () async {
      final raf = File(realCr2).openSync();
      final head = raf.readSync(Cr2Header.headBytes);
      raf.closeSync();
      final s = Cr2Header.shot(head)!;
      expect((s.exposure, s.iso, s.shutter, s.isoLabel), ((1, 30), 800, '1/30', 'ISO 800'));
      expect(Cr2Header.parse(head), isNotNull, reason: 'the thumbnail is still found');
      expect(Cr2Header.shot(head.sublist(0, 400)), isNull, reason: 'the EXIF IFD cut off: nothing, no error');
      expect(Cr2Header.shot(tiff(200, 50, 6)), isNull, reason: 'no EXIF IFD');
    }, skip: haveReal ? false : 'no real CR2 here');

    test('shutter speeds as the camera shows them', () {
      String? sh(int n, int d) => ShotInfo(exposure: (n, d)).shutter;
      expect([sh(1, 4000), sh(1, 60), sh(10, 600), sh(1, 4), sh(1, 3), sh(1, 2), sh(13, 10), sh(2, 1), sh(30, 1)],
          ['1/4000', '1/60', '1/60', '1/4', '0.3"', '0.5"', '1.3"', '2"', '30"']);
      expect(const ShotInfo(iso: 400).shutter, isNull);
      expect(ShotInfo.fromJson(const ShotInfo(exposure: (1, 60), iso: 800).toJson())!.shutter, '1/60');
      expect(ShotInfo.fromJson(const {}), isNull);
    });

    test('the shot is learnt with the thumbnail and kept beside it', () async {
      final raf = File(realCr2).openSync();
      final head = raf.readSync(Cr2Header.headBytes);
      raf.closeSync();
      // the real header, cut short: no JPEG to show, but its EXIF is read on the way
      File('${root.path}/card/DCIM/100CANON/IMG_0904.CR2').writeAsBytesSync(head);
      final dir = Directory('${root.path}/cache/thumbs');
      final cache = ThumbnailCache(dir: dir, engine: FakeEngine(), encoder: passthroughEncoder);
      const ref = CardFile('DCIM/100CANON/IMG_0904.CR2');
      final both = await Future.wait([cache.thumb(ref, card: card), cache.shot(ref, card: card)]);
      expect(both[0], isNull);
      expect((both[1] as ShotInfo).shutter, '1/30');
      expect(dir.listSync().where((e) => e.path.endsWith('.shot')).length, 1);
      // a new start: from the file beside the thumbnails, without the card's file
      final cr2 = File('${root.path}/card/DCIM/100CANON/IMG_0904.CR2');
      final mtime = cr2.lastModifiedSync();
      cr2.writeAsBytesSync([...head.sublist(0, 16), ...List.filled(head.length - 16, 0)]);
      cr2.setLastModifiedSync(mtime);
      final again = ThumbnailCache(dir: dir, engine: FakeEngine(), encoder: passthroughEncoder);
      // same size and time as before, so the same entry
      expect((await again.shot(ref, card: card))?.isoLabel, 'ISO 800');
      // a RAW never shown: its header is read for it
      expect((await again.shot(LocalFile(realCr2)))?.shutter, '1/30');
      expect(await again.shot(const CardFile('DCIM/100CANON/NOPE.CR2'), card: card), isNull);
    }, skip: haveReal ? false : 'no real CR2 here');
  });

  group('selection', () {
    test('as the window: undeveloped chosen, redo, EV, jobs', () async {
      final res = await scan();
      final s = Selection()..reset(res.rolls);
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      final r7 = res.rolls.firstWhere((r) => r.number == 7);
      // only the roll on the enlarger is chosen by itself: the newest with something to develop, not roll 9
      final on = Selection.onEnlarger(res.rolls)!;
      expect(on.number, isNot(9));
      expect(s.chosen(res.rolls).rolls.map((r) => r.key), s.canDevelop(on) ? [on.key] : isEmpty);
      expect(s.of(r9), isEmpty, reason: 'not on the enlarger');
      expect(s.of(r7), isEmpty, reason: 'unknown film');
      expect(s.filter, RollFilter.todo);
      s.selectFrames(r9, all: true, onlyNew: true);
      expect(s.of(r9), {'IMG_0902', 'IMG_0903'});
      s.toggleFrame(r9, 'IMG_0901');
      expect(s.redo, {r9.key});
      expect(s.toDevelop(r9).length, 3);
      s.toggleFrame(r9, 'IMG_0901');
      expect(s.redo, isEmpty);
      expect(s.toDevelop(r9).length, 2);
      // the EV is each frame's own, in thirds (and halves) of a stop, and correcting a frame does not choose it
      s.stepEv(r9, 'IMG_0902', 1 / 3);
      s.stepEv(r9, 'IMG_0902', 1 / 3);
      s.stepEv(r9, 'IMG_0901', -1 / 3);
      expect(s.frameEv(r9, 'IMG_0902'), closeTo(2 / 3, 1e-9));
      expect(s.frameEv(r9, 'IMG_0903'), 0);
      expect(s.corrected(r9), 2);
      expect(s.of(r9), {'IMG_0902', 'IMG_0903'}, reason: 'EV does not change what is chosen');
      for (var i = 0; i < 20; i++) {
        s.stepEv(r9, 'IMG_0903', 1 / 3);
      }
      expect(s.frameEv(r9, 'IMG_0903'), 3.0);
      s.stepEv(r9, 'IMG_0901', 1 / 3);
      expect(s.frameEv(r9, 'IMG_0901'), 0);
      // the desktop's 0.3 lands on a third; a half and a third make five sixths
      s.stepEv(r9, 'IMG_0901', 0.3);
      expect(s.frameEv(r9, 'IMG_0901'), closeTo(1 / 3, 1e-9));
      s.stepEv(r9, 'IMG_0901', .5);
      expect(s.frameEv(r9, 'IMG_0901'), closeTo(5 / 6, 1e-9));
      s.stepEv(r9, 'IMG_0901', -5 / 6);
      expect(s.frameEv(r9, 'IMG_0901'), 0);
      // the whole roll's correction is added to each frame's own: roll +1, frame −⅓ develop at +⅔
      s.stepRollEv(r9, 1);
      expect(s.rollEvOf(r9), 1.0);
      s.stepEv(r9, 'IMG_0901', -1 / 3);
      expect(s.totalEv(r9, 'IMG_0901'), closeTo(2 / 3, 1e-9));
      expect(s.of(r9), {'IMG_0902', 'IMG_0903'}, reason: 'the roll\'s EV does not choose either');
      s.developAgain(r9, ['IMG_0901']);
      final jobs = s.takeJobs(res.rolls);
      final j9 = jobs.firstWhere((j) => j.roll.number == 9);
      expect((j9.mode, j9.only.length), (PrintMode.newVersion, 3));
      expect((j9.evOf('IMG_0901'), j9.evOf('IMG_0902'), j9.evOf('IMG_0903')), (0.67, 1.67, 4.0), reason: 'the roll\'s EV and the frame\'s');
      expect(s.rollEvOf(r9), 1.0, reason: 'the roll keeps its correction after a run is started');
      s.clearEv(r9.key, 'IMG_0902');
      expect(s.frameEv(r9, 'IMG_0902'), 0);
      expect(s.of(r9), isEmpty, reason: 'a roll developed again is cleared once started');
      s.place = RollPlace.phone;
      s.filter = RollFilter.all;
      expect(s.shown(res.rolls).map((r) => r.number).toSet(), {9, 5});
    });

    test('the choice follows the roll on the enlarger while one roll or none is chosen', () async {
      final res = await scan();
      final s = Selection()..reset(res.rolls);
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      final dev = res.rolls.where((r) => s.canDevelop(r) && r.undeveloped.isNotEmpty && r.key != r9.key).toList();
      // one roll chosen: another put on the enlarger is chosen in its place, its frames not yet developed
      s.follow(r9);
      expect(s.chosen(res.rolls).rolls.map((r) => r.key), [r9.key]);
      expect(s.of(r9), {'IMG_0902', 'IMG_0903'});
      // none chosen (“Select none”): it follows too
      s.clear();
      s.follow(r9);
      expect(s.of(r9), {'IMG_0902', 'IMG_0903'});
      // two rolls chosen by hand: the choice stays
      if (dev.isNotEmpty) {
        s.toggleRoll(dev.first);
        final before = {for (final e in s.frames.entries) if (e.value.isNotEmpty) e.key: {...e.value}};
        expect(before.length, 2);
        s.follow(dev.length > 1 ? dev[1] : r9);
        expect({for (final e in s.frames.entries) if (e.value.isNotEmpty) e.key: e.value}, before);
      }
    });

    test('after a develop: frames it developed are no longer chosen, so the count never reads 0 of N', () async {
      final res = await scan();
      final s = Selection()..reset(res.rolls);
      final r9 = res.rolls.firstWhere((r) => r.number == 9);
      // IMG_0901 is developed: left chosen by a run (not redone), a rescan drops it
      s.frames[r9.key] = {'IMG_0901', 'IMG_0902'};
      s.keep(res.rolls);
      expect(s.of(r9), {'IMG_0902'});
      expect(s.chosen(res.rolls).todo, s.chosen(res.rolls).photos);
      // picked again by hand it is redone, and a rescan keeps it
      s.toggleFrame(r9, 'IMG_0901');
      s.keep(res.rolls);
      expect(s.of(r9), {'IMG_0901', 'IMG_0902'});
      expect(s.redo, {r9.key});
      expect(s.toDevelop(r9).length, 2);
    });
  });

  group('settings', () {
    test('defaults as the desktop, bad values fall back, saved and loaded', () async {
      const d = EnlargerSettings();
      expect((d.quality, d.half, d.demosaic, d.dust, d.border, d.date, d.keepRaw), (95, false, 'AHD', false, false, false, false));
      final store = SettingsStore(File('${root.path}/settings.json'));
      expect((await store.load()).quality, 95);
      await store.save(d.copyWith(keepRaw: true, quality: 88));
      final l = await store.load();
      expect((l.keepRaw, l.quality), (true, 88));
      expect(EnlargerSettings.fromJson({'quality': 300, 'demosaic': 'XYZ', 'ev': 9}).quality, 100);
      expect(EnlargerSettings.fromJson({'demosaic': 'XYZ'}).demosaic, 'AHD');
      // the old global exposure is no more: a saved one is ignored and dropped from the file
      File('${root.path}/settings.json').writeAsStringSync('{"quality": 90, "ev": 0.7}');
      expect((await store.load()).quality, 90);
      final saved = jsonDecode(File('${root.path}/settings.json').readAsStringSync()) as Map;
      expect((saved.containsKey('ev'), saved['quality']), (false, 90));
      expect(d.toJson().containsKey('ev'), isFalse);
    });

    test('language: system by default, kept through JSON, a file without it or with a bad one is system', () async {
      expect(const EnlargerSettings().language, 'system');
      for (final lang in EnlargerSettings.languages) {
        final s = const EnlargerSettings().copyWith(language: lang, quality: 80);
        final back = EnlargerSettings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
        expect((back.language, back.quality), (lang, 80));
      }
      expect(const EnlargerSettings(language: 'bg').toJson()['language'], 'bg');
      // a file of an older version, without the key
      expect(EnlargerSettings.fromJson({'quality': 90, 'keepRaw': true}).language, 'system');
      expect(EnlargerSettings.fromJson({'language': 'de'}).language, 'system');
      expect(EnlargerSettings.fromJson({'language': 7}).language, 'system');
      final store = SettingsStore(File('${root.path}/settings.json'));
      File('${root.path}/settings.json').writeAsStringSync('{"quality": 90}');
      expect((await store.load()).language, 'system');
      await store.save(const EnlargerSettings(language: 'en'));
      expect((await store.load()).language, 'en');
    });
  });

  group('reading ahead (prefetch)', () {
    Frame fr(int no, {bool local = true, FrameState state = FrameState.ok}) => Frame(
        no: no,
        name: 'IMG_000$no',
        read: local ? LocalFile('/phone/IMG_000$no.CR2') : CardFile('/DCIM/100CANON/IMG_000$no.CR2'),
        source: CardFile('/DCIM/100CANON/IMG_000$no.CR2'),
        when: '',
        fstop: '',
        state: state,
        jpgPath: '/out/IMG_000$no.jpg',
        developed: false,
        kept: local);

    test('the next frame, then the one before, of those that can be previewed', () {
      final fs = [fr(1), fr(2), fr(3), fr(4, local: false), fr(5, state: FrameState.missing), fr(6)];
      List<int> t(int i) => EnlargerController.prefetchTargets(fs, fs[i]).map((f) => f.no).toList();
      expect(t(1), [3, 1]);
      expect(t(0), [2], reason: 'nothing before the first');
      expect(t(5), <int>[], reason: 'the one before is missing; nothing after the last');
      expect(t(2), [4, 2], reason: 'one on the card too (read ahead only from a copy on the phone)');
      expect(EnlargerController.prefetchTargets(fs, fr(9)), isEmpty, reason: 'a frame not on the roll');
    });

    test('controller: reads the neighbours ahead, cancels what the focus left, never during a job', () async {
      final engine = FakeEngine()..delay = const Duration(milliseconds: 30);
      final c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: library,
        films: films,
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      await c.start(lifecycle: false);
      for (var i = 0; i < 50 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      // a roll read from the card: a frame without a copy on the phone is not copied only to be read ahead
      final onCard = c.scan!.rolls.firstWhere((r) => r.frames.where((f) => f.usable).length >= 3 && r.frames.every((f) => f.read is CardFile));
      final copies = Directory('${root.path}/cache/raw');
      int copied() => copies.existsSync() ? copies.listSync().whereType<File>().length : 0;
      Future<void> settle() async {
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
      }

      final cf = onCard.frames;
      c.prefetchAround(onCard, cf[1], film: 'portra400');
      await settle();
      expect(engine.prefetches, isEmpty);
      expect(copied(), 0);
      expect(c.prefetching, isEmpty);
      // its preview made a copy: from then on it is read ahead from that copy, and the preview finds it by the
      // same name, size and time (the core's cache), however often the copy is used
      await c.preview(cf[2], film: 'portra400');
      final staged = File(engine.previews.last.$1);
      final made = staged.lastModifiedSync();
      c.prefetchAround(onCard, cf[1], film: 'portra400');
      await settle();
      expect(engine.prefetches.map((p) => p.raw), [staged.path], reason: 'the next one, from its copy; not the one before');
      expect(engine.prefetches.single.longEdge, 1296);
      expect(copied(), 1, reason: 'nothing copied to read ahead');
      engine.finishPrefetches();
      await settle();
      await c.preview(cf[2], film: 'portra400', ev: 0.5);
      expect(engine.previews.last.$1, staged.path);
      expect(staged.lastModifiedSync(), made, reason: 'the copy keeps its time when used again');
      engine.prefetches.clear();
      // the same frames as if they were on the phone
      Frame local(Frame f) => Frame(no: f.no, name: f.name, read: LocalFile('${root.path}/phone/${f.name}.CR2'), source: f.source,
          when: f.when, fstop: f.fstop, state: f.state, jpgPath: f.jpgPath, developed: f.developed, kept: true);
      final o = onCard;
      final r = Roll(
          number: o.number, film: o.film, known: o.known, exposures: o.exposures, loaded: o.loaded, rewound: o.rewound,
          broken: o.broken, note: o.note, dirName: o.dirName, dirPath: o.dirPath, bytes: o.bytes,
          frames: o.frames.map(local).toList(), onCard: o.onCard, origin: o.origin, keptRoll: o.keptRoll, logs: o.logs);
      final f = r.frames;
      c.prefetchAround(r, f[1], film: 'portra400', longEdge: 1296);
      expect(engine.prefetches.map((p) => p.raw), [f[2].read.path, f[0].read.path], reason: 'next, then the one before');
      expect(engine.prefetches.first.longEdge, 1296, reason: "the preview's own size, so it finds the frame read");
      expect(engine.prefetches.first.film, 'portra400');
      c.prefetchAround(r, f[1], film: 'portra400', longEdge: 1296);
      expect(engine.prefetches, hasLength(2), reason: 'asked again on every build: read once');
      // a step on: the frame left behind is cancelled; the new focus (being read) is kept for its preview
      c.prefetchAround(r, f[2], film: 'portra400', longEdge: 1296);
      expect(engine.prefetches[1].cancelled(), isTrue, reason: f[0].name);
      expect(engine.prefetches[0].cancelled(), isFalse, reason: 'the frame now on the easel');
      expect(c.prefetching, {f[2].read.path, if (f.length > 3) f[3].read.path, f[1].read.path});
      engine.finishPrefetches();
      await Future<void>.delayed(Duration.zero);
      expect(c.prefetching, isEmpty, reason: 'done: no longer held');
      // a develop starts: whatever is read ahead stops, and nothing is read ahead while it runs
      c.prefetchAround(r, f[0], film: 'portra400', longEdge: 1296);
      final before = engine.prefetches.length;
      final reading = engine.prefetches.last;
      final run = c.developChosen()!;
      expect(reading.cancelled(), isTrue);
      c.prefetchAround(r, f[1], film: 'portra400', longEdge: 1296);
      expect(engine.prefetches, hasLength(before));
      await run.done;
      for (var i = 0; i < 50 && c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      c.prefetchAround(r, f[1], film: 'portra400', longEdge: 1296);
      expect(engine.prefetches.length, greaterThan(before), reason: 'after the develop, again');
      c.dispose();
    });
  });

  group("the print's size under the frame", () {
    test('controller: learnt from a RAW on the phone, a card copy and its preview; a print without its RAW, its own', () async {
      final engine = FakeEngine();
      final c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: library,
        films: films,
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      await c.start(lifecycle: false);
      for (var i = 0; i < 50 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      const big = FrameSize(5184, 3456, 70);
      final onCard = c.scan!.rolls.firstWhere((r) => r.frames.where((f) => f.usable).length >= 2 && r.frames.every((f) => f.read is CardFile));
      final cf = onCard.frames.where((f) => f.usable).toList();
      // on the card and not copied: nothing is copied only for its size
      await c.learnPrintSize(cf[0]);
      expect(engine.sizesAsked, isEmpty);
      expect(c.printSizes.sizeOf(cf[0]), isNull);
      // its preview copies it: the size is learnt from the copy, while it is held
      engine.sizeOf = (_) => big;
      await c.preview(cf[0], film: 'portra400');
      expect(engine.sizesAsked, [engine.previews.last.$1]);
      expect(c.printSizes.sizeOf(cf[0]), (5184, 3456));
      expect(c.printSizes.sizeOf(cf[0], half: true, border: true), (2662, 1798));
      await c.learnPrintSize(cf[0]);
      await c.preview(cf[0], film: 'portra400', ev: 0.5);
      expect(engine.sizesAsked, hasLength(1), reason: 'known: not asked again');
      // a copy made before, whose size the core could not tell then: learnt from the copy without a preview
      engine.sizeOf = (_) => null;
      await c.preview(cf[1], film: 'portra400');
      expect(c.printSizes.sizeOf(cf[1]), isNull);
      engine.sizeOf = (_) => const FrameSize(3456, 5184, 70);
      final previews = engine.previews.length;
      await c.learnPrintSize(cf[1]);
      expect(c.printSizes.sizeOf(cf[1], half: true), (1728, 2592), reason: 'upright');
      expect(engine.previews, hasLength(previews));
      // a RAW on the phone: asked of the core at once
      final local = File('${root.path}/phone/IMG_7001.CR2')..createSync(recursive: true);
      Frame fr({required FileRef read, FrameState state = FrameState.ok, String jpg = '', bool developed = false}) => Frame(
          no: 1, name: 'IMG_7001', read: read, source: read, when: '', fstop: '', state: state, jpgPath: jpg,
          developed: developed, kept: true);
      engine.sizeOf = (p) => p == local.path ? big : null;
      final lf = fr(read: LocalFile(local.path));
      await c.learnPrintSize(lf);
      expect(c.printSizes.sizeOf(lf, half: true), (2592, 1728));
      // a print without its RAW: its JPEG's own size, whatever the paper
      final jpg = File('${root.path}/phone/IMG_7002.jpg')
        ..writeAsBytesSync([
          0xFF, 0xD8, 0xFF, 0xE1, 0x00, 0x08, ...'Exif'.codeUnits, 0, 0, 0xFF, 0xC0, 0x00, 0x11, 8, //
          0x0D, 0x80, 0x14, 0x40, 3, 1, 0x22, 0, 2, 0x11, 1, 3, 0x11, 1, 0xFF, 0xDA, 0x00, 0x08, 0, 0, 0, 0, 0, 0, 0xFF, 0xD9,
        ]);
      final pf = fr(read: CardFile('/DCIM/100CANON/IMG_7002.CR2'), state: FrameState.missing, jpg: jpg.path, developed: true);
      await c.learnPrintSize(pf);
      expect(c.printSizes.sizeOf(pf, half: true, border: true), (5184, 3456));
      c.dispose();
    });
  });

  group('the card comes and goes', () {
    test('monitor: present, absent, present again', () async {
      final access = FolderCardAccess(['${root.path}/card']);
      final m = CardMonitor(access, interval: Duration.zero)..start(lifecycle: false);
      await m.refresh();
      expect(m.status.presence, CardPresence.present);
      await Directory('${root.path}/card').rename('${root.path}/card-out');
      access.poke();
      await m.refresh();
      expect(m.status.presence, CardPresence.absent);
      await Directory('${root.path}/card-out').rename('${root.path}/card');
      await m.refresh();
      expect(m.status.presence, CardPresence.present);
      m.dispose();
    });

    test('controller: opens the single card, one job at a time, delete asks about lost frames', () async {
      final engine = FakeEngine()..delay = const Duration(milliseconds: 30);
      final c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: library,
        films: films,
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      await c.start(lifecycle: false);
      for (var i = 0; i < 50 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.scan, isNotNull);
      expect(c.cardHere, isTrue);
      final r9 = rollNo(c, 9)!;
      final del = await c.deleteFromCard(r9);
      expect(del.error, 'needs_confirm');
      expect(File('${root.path}/card/DCIM/100CANON/IMG_0901.CR2').existsSync(), isTrue);
      // roll 9 was developed before, so its frames left out are chosen by hand
      c.selection.selectFrames(r9, all: true, onlyNew: true);
      final run = c.developChosen()!;
      expect(c.busy, Job.develop);
      expect(() => c.rewind(rollNo(c, 10)!), throwsA(isA<BusyException>()));
      await run.done;
      for (var i = 0; i < 50 && c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(c.busy, isNull);
      expect(rollNo(c, 9)!.undeveloped, isEmpty);
      await c.preview(rollNo(c, 10)!.frames.first, film: 'cinestill800t', ev: 0.3);
      expect(engine.previews.single.$4, 1296, reason: 'gui_api PREVIEW_W');
      expect(engine.previews.single.$1, startsWith('${root.path}/cache/raw/'), reason: 'a card RAW staged first');
      final rw = await c.rewind(rollNo(c, 10)!);
      expect(rw.rewound, isTrue);
      expect(rollNo(c, 10)!.rewound, isTrue, reason: 'read again after rewinding');
      final t = await c.trashFromPhone(rollNo(c, 5)!, rawOnly: true);
      expect(t.rawDeleted, 2);
      expect(rollNo(c, 5), isNull, reason: 'its RAW copies were what listed it');
      c.dispose();
    });
  });
}

/// A develop that, while it reads its RAW, lets [meanwhile] run (previews staging other RAWs), then
/// checks the RAW is still there, as the native core reads it during the whole develop.
class _RacingEngine extends FakeEngine {
  final Future<void> Function() meanwhile;
  bool raced = false;
  _RacingEngine(this.meanwhile);

  @override
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options) async* {
    if (rawPath.contains('/cache/raw/')) {
      await meanwhile();
      raced = true;
      if (!await File(rawPath).exists()) {
        developed.add((rawPath, outPath, options));
        yield DevelopProgress(1, 'raw', error: 'RAW removed while developing: $rawPath');
        return;
      }
    }
    yield* super.develop(rawPath, outPath, options);
  }
}

/// A card whose copies take a while (the USB stick), counting them.
class _SlowTree extends DirectoryTree {
  int copies = 0;
  _SlowTree(DirectoryTree t) : super(t.root.path);

  @override
  Future<void> copyToLocal(String path, String localDest, {void Function(int copied)? onBytes}) async {
    copies++;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await super.copyToLocal(path, localDest, onBytes: onBytes);
  }
}

/// The roll numbered [n] in [c]'s scan (one of that number in these fixtures); null if none.
Roll? rollNo(EnlargerController c, int n) => c.scan?.rolls.where((r) => r.number == n).firstOrNull;

