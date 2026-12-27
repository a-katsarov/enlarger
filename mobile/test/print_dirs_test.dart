// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The folders of a roll's prints (lib/domain/print_dirs.dart): another film, or the same film again, never writes
// over the prints already there. The rules on the desktop's own cases (desktop/tests/print_dirs.json, tested there
// in Python and in the window too), then the scan, the developing, the choice of a film and the deleting.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/card_ops.dart';
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_dirs.dart';
import 'package:mfilm_enlarger/domain/profiles.dart';
import 'package:mfilm_enlarger/domain/scanner.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/domain/thumbnails.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';
import 'package:mfilm_enlarger/storage/directory_tree.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/storage/raw_staging.dart';
import 'package:mfilm_enlarger/storage/storage_tree.dart';

import 'support/fake_engine.dart';
import 'support/prints.dart';

final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
    tablesTxt: File('test/fixtures/TABLES.txt').readAsStringSync(),
    papersJson: File('assets/data/papers.json').readAsStringSync(),
    filtersJson: File('assets/data/filters.json').readAsStringSync());
final cases = jsonDecode(File('../desktop/tests/print_dirs.json').readAsStringSync()) as Map<String, dynamic>;

const roll = '001-2026-12-05';

/// The versions of a case; the later one in it was made later.
List<PrintDir> versionsOf(List<dynamic> versions) => [
      for (final (i, v) in versions.cast<Map<String, dynamic>>().indexed)
        () {
          final dir = v['dir'] as String;
          final p = dir.isEmpty ? (tag: v['tag'] as String, k: 0) : parsePrintDir(roll, dir)!;
          return PrintDir(TreePath.join(roll, dir), p.tag, p.k, {for (final n in v['names'] as List) n as String: DateTime(2026, 12, 5, i)});
        }(),
    ];

void main() {
  group('the rules, on the desktop\'s cases', () {
    for (final c in (cases['tags'] as List).cast<Map<String, dynamic>>()) {
      test('tag ${c['tag']}, ${c['profile']} ${c['filter'] ?? ''}', () {
        expect(printTag(c['film'] as String, c['profile'] as String, c['paper'] as String? ?? '', c['filter'] as String? ?? ''), c['tag']);
      });
    }
    for (final c in (cases['names'] as List).cast<Map<String, dynamic>>()) {
      test('name ${c['name']}', () {
        final got = parsePrintDir(c['roll'] as String, c['name'] as String);
        expect(got, c['tag'] == null ? isNull : (tag: c['tag'], k: c['k']));
        if (got != null) expect(printDirName(c['roll'] as String, got.tag, got.k), c['name']);
      });
    }
    // the catalogue is the core's own: the description is what the core writes
    final core = FilmCatalog.parse(File('assets/data/films.json').readAsStringSync(), papersJson: File('assets/data/papers.json').readAsStringSync());
    for (final c in (cases['titles'] as List).cast<Map<String, dynamic>>()) {
      test('title ${c['desc']}', () => expect(core.byTitle(c['desc'] as String)?.key, c['film']));
    }
    for (final c in (cases['shown'] as List).cast<Map<String, dynamic>>()) {
      test('shown: ${c['about'] ?? c['versions']}', () {
        final dir = framePrint(versionsOf(c['versions'] as List), c['film'] as String, c['frame'] as String, anyFilm: true);
        expect(dir, c['dir'] == null ? isNull : TreePath.join(roll, c['dir'] as String));
      });
    }
    for (final c in (cases['plans'] as List).cast<Map<String, dynamic>>()) {
      for (final (mode, name) in [(PrintMode.skip, 'skip'), (PrintMode.newVersion, 'new'), (PrintMode.replace, 'replace')]) {
        test('$name: ${c['about']}', () {
          final versions = versionsOf(c['versions'] as List);
          expect(
              planPrints(roll, c['tag'] as String, versions, (c['frames'] as List).cast<String>(), mode: mode, anyFilm: c['any_film'] == true),
              {for (final e in (c[name] as Map<String, dynamic>).entries) e.key: TreePath.join(roll, e.value as String)});
        });
      }
    }
  });

  test('“as any film” is not through a filter; another paper is, as it always was', () {
    PrintDir made(String tag, DateTime at) => PrintDir('$roll/$roll-$tag', tag, 1, {'A': at});
    final filtered = [made('hp5__f25', DateTime(2026, 12, 3)), made('hp5__collodion_on_kodak_ektalure', DateTime(2026, 12, 4))];
    final paper = made('hp5_on_kodak_ektalure', DateTime(2026, 12, 2));
    expect(framePrint(filtered, 'portra400', 'A', anyFilm: true), isNull);
    expect(framePrint([...filtered, paper], 'portra400', 'A', anyFilm: true), paper.dir);
    expect(framePrint(filtered, 'hp5__f25', 'A'), filtered.first.dir);
    expect(planPrints(roll, 'hp5', filtered, ['A'], anyFilm: true), {'A': '$roll/$roll-hp5'});
    expect(planPrints(roll, 'hp5', [...filtered, paper], ['A'], anyFilm: true), isEmpty);
  });

  late Directory root;
  late DirectoryLibrary library;
  late FakeEngine engine;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('mfilm-printdirs-');
    library = DirectoryLibrary('${root.path}/lib');
    await Directory('${root.path}/lib').create(recursive: true);
    engine = FakeEngine();
  });
  tearDown(() => root.delete(recursive: true));

  /// A card with roll 001 (portra400), its [n] frames shot on [hour]:01, :02 …
  Future<DirectoryTree> card(int n, {String name = 'card', String hour = '10'}) async {
    final d = Directory('${root.path}/$name/DCIM/100CANON');
    await d.create(recursive: true);
    final log = StringBuffer('roll = 001\nfilm = portra400\nexposures = 36\nloaded = 2026-12-05 $hour:00:00\n\n');
    for (var i = 1; i <= n; i++) {
      await File('${d.path}/IMG_000$i.CR2').writeAsBytes(List.filled(2000, i));
      log.write('$i  IMG_000$i.CR2  2026-12-05 $hour:0$i:00  f/5\n');
    }
    log.write('\n# rewound 2026-12-05 20:00:00 after $n of 36 frames\n');
    await File('${d.path}/ROLL_001.TXT').writeAsString('$log');
    return DirectoryTree('${root.path}/$name');
  }

  Future<File> print(String path, {String desc = '', String when = ''}) async {
    final f = File('${root.path}/lib/$path');
    await f.parent.create(recursive: true);
    return f.writeAsBytes(printJpeg(desc: desc, when: when));
  }

  /// Every print in the library, by its path from there.
  List<String> prints([String dir = '']) => [
        for (final f in Directory('${root.path}/lib/$dir').listSync(recursive: true))
          if (f is File && f.path.endsWith('.jpg')) f.path.substring('${root.path}/lib/'.length),
      ]..sort();

  Future<Roll> scanOne(DirectoryTree t) async => (await Scanner(films: films, library: library).scan(t)).rolls.single;

  Future<DevelopFinished> develop(DirectoryTree t, DevelopJob job, [EnlargerSettings s = const EnlargerSettings()]) {
    engine.developed.clear();
    return DevelopQueue(engine: engine, library: library, films: films,
            staging: RawStaging(Directory('${root.path}/cache/raw')), workDir: Directory('${root.path}/cache/develop'))
        .start(t, [job], s)
        .done;
  }

  group('developing', () {
    test('another film has its own folder; the same film again a new version; in its place only when asked', () async {
      final t = await card(2);
      expect((await develop(t, DevelopJob(roll: await scanOne(t)), const EnlargerSettings(keepRaw: true))).developed, 2);
      expect(prints(), ['$roll/$roll-portra400/IMG_0001.jpg', '$roll/$roll-portra400/IMG_0002.jpg']);
      final first = File('${root.path}/lib/$roll/$roll-portra400/IMG_0002.jpg');
      final was = first.readAsStringSync();

      // another film: nothing asked again, nothing written over
      expect((await develop(t, DevelopJob(roll: await scanOne(t), film: 'hp5'))).developed, 2);
      expect(prints('$roll/$roll-hp5'), hasLength(2));

      // the same film again, one frame darker
      await develop(t, DevelopJob(roll: await scanOne(t), only: {'IMG_0002'}, frameEv: const {'IMG_0002': -1}, mode: PrintMode.newVersion));
      expect(prints('$roll/$roll-portra400-2'), ['$roll/$roll-portra400-2/IMG_0002.jpg']);
      expect(first.readAsStringSync(), was);
      // another correction joins it: one new version, not many
      await develop(t, DevelopJob(roll: await scanOne(t), only: {'IMG_0001'}, mode: PrintMode.newVersion));
      expect(prints('$roll/$roll-portra400-2'), hasLength(2));

      // in place of the newest print of the frame, and no other
      await develop(t, DevelopJob(roll: await scanOne(t), only: {'IMG_0002'}, frameEv: const {'IMG_0002': 2}, mode: PrintMode.replace));
      expect(prints(), hasLength(6));
      expect(first.readAsStringSync(), was);
      expect(File('${root.path}/lib/$roll/$roll-portra400-2/IMG_0002.jpg').readAsStringSync(), contains('ev 2.0'));

      // the RAWs once, beside them all; every version told by the scan, the newest print shown
      expect(Directory('${root.path}/lib/$roll/RAW').listSync(), hasLength(3));
      final r = await scanOne(t);
      expect([for (final v in r.prints) (v.tag, v.k, v.prints.length)], [('hp5', 1, 2), ('portra400', 1, 2), ('portra400', 2, 2)]);
      expect((r.printCount, r.developedCount, r.printsDir), (6, 2, '$roll/$roll-portra400-2'));
      expect(r.frames.first.jpgPath, '${root.path}/lib/$roll/$roll-portra400-2/IMG_0001.jpg');
    });

    test('a roll developed only as another film is developed: nothing more by itself, its own film when chosen', () async {
      final t = await card(2);
      await develop(t, DevelopJob(roll: await scanOne(t), film: 'hp5'));
      final r = await scanOne(t);
      expect((r.undeveloped.length, r.untouched, r.printsDir), (0, false, '$roll/$roll-hp5'));
      expect((await develop(t, DevelopJob(roll: r))).total, 0);
      await develop(t, DevelopJob(roll: r, mode: PrintMode.newVersion));
      expect(prints('$roll/$roll-portra400'), hasLength(2));
    });

    test('prints right in the roll\'s folder stay there: completed and replaced in place, never written over', () async {
      final t = await card(3);
      final old = await print('$roll/IMG_0001.jpg', desc: 'KODAK Portra 400', when: '2026:12:05 10:01:00');
      await print('$roll/IMG_0002.jpg', desc: 'Enlarger, like ILFORD HP5 Plus on a paper like KODAK Ektalure', when: '2026:12:05 10:02:00');
      await print('$roll/$roll-contact.jpg');
      final was = old.readAsBytesSync();
      var r = await scanOne(t);
      expect([for (final v in r.prints) (v.dir, v.tag, v.k, v.prints.keys.join(' '))], [
        (roll, 'hp5', 0, 'IMG_0002'),
        (roll, 'portra400', 0, 'IMG_0001'),
      ]);
      expect([for (final f in r.frames) f.developed], [true, true, false]);
      expect([for (final f in r.shownAs('portra400').frames) f.developed], [true, false, false]);
      // the rest of the roll joins them
      await develop(t, DevelopJob(roll: r));
      expect(prints(), ['$roll/$roll-contact.jpg', for (final i in [1, 2, 3]) '$roll/IMG_000$i.jpg']);
      // again, and as another film: folders of their own
      r = await scanOne(t);
      await develop(t, DevelopJob(roll: r, only: {'IMG_0001'}, mode: PrintMode.newVersion));
      await develop(t, DevelopJob(roll: r, only: {'IMG_0001'}, film: 'gold200'));
      expect(prints('$roll/$roll-portra400') + prints('$roll/$roll-gold200'),
          ['$roll/$roll-portra400/IMG_0001.jpg', '$roll/$roll-gold200/IMG_0001.jpg']);
      expect(old.readAsBytesSync(), was);
      // in place of the old ones, when asked: there too
      await develop(t, DevelopJob(roll: r, only: {'IMG_0003'}, frameEv: const {'IMG_0003': 1}, mode: PrintMode.replace));
      expect(File('${root.path}/lib/$roll/IMG_0003.jpg').readAsStringSync(), contains('ev 1.0'));
    });
  });

  group('reading', () {
    test('a second roll of the number and day is told by the prints in the films\' folders', () async {
      await print('$roll/$roll-hp5/IMG_0001.jpg', when: '2026:12:05 10:01:00');
      expect((await scanOne(await card(1))).dirName, roll);
      final other = await scanOne(await card(1, name: 'other', hour: '15'));
      expect((other.dirName, other.undeveloped.length), ('$roll-2', 1));
      expect(other.frames.single.jpgPath, '${root.path}/lib/$roll-2/$roll-2-portra400/IMG_0001.jpg', reason: 'where it will go');
    });

    test('what deleting from the card would lose: not a frame developed as any film', () async {
      final t = await card(2);
      await print('$roll/$roll-hp5/IMG_0001.jpg', when: '2026:12:05 10:01:00');
      expect((await CardOps(library: library).deletePlan(t, [1])).single.undeveloped, 1);
      // nor one developed only through a filter: the photo is there
      await print('$roll/$roll-hp5__f25/IMG_0002.jpg', when: '2026:12:05 10:02:00');
      expect((await CardOps(library: library).deletePlan(t, [1])).single.undeveloped, 0);
    });

    test('rolls with only their prints: each version a roll of its own', () async {
      await print('002-2026-12-06/IMG_0001.jpg', desc: 'KODAK Portra 800');
      await print('002-2026-12-06/002-2026-12-06-hp5/IMG_0001.jpg', desc: 'ILFORD HP5 Plus');
      await print('002-2026-12-06/002-2026-12-06-hp5/002-2026-12-06-hp5-contact.jpg');
      await print('002-2026-12-06/002-2026-12-06-hp5_soft-2/IMG_0001.jpg', desc: 'Soft');
      await print('003-2026-12-06/003-2026-12-06-hp5/.trashed-1-IMG_0002.jpg');
      await print('003-2026-12-06/003-2026-12-06-hp5/IMG_0002.jpg');
      final rolls = (await Scanner(films: films, library: library).scan(library.raws, printOnly: true)).rolls
        ..sort((a, b) => a.key.compareTo(b.key));
      expect([for (final r in rolls) (r.number, r.film, r.key, r.frames.length, r.beside, r.loaded)], [
        (2, 'portra800', '002-2026-12-06', 1, true, '2026-12-06 00:00:00'),
        (2, 'hp5', '002-2026-12-06/002-2026-12-06-hp5', 1, false, '2026-12-06 00:00:00'),
        (2, 'Soft', '002-2026-12-06/002-2026-12-06-hp5_soft-2', 1, false, '2026-12-06 00:00:00'),
        (3, 'hp5', '003-2026-12-06/003-2026-12-06-hp5', 1, false, '2026-12-06 00:00:00'),
      ]);
      expect((rolls[1].printCount, rolls[1].printsDir, rolls[1].label), (1, '002-2026-12-06/002-2026-12-06-hp5', '002'));
    });
  });

  group('deleting from the phone', () {
    test('the whole roll takes every version; a version, or the prints beside the versions, only itself', () async {
      for (final d in ['$roll/$roll-hp5', '$roll/$roll-hp5-2', roll]) {
        await print('$d/IMG_0001.jpg');
      }
      await File('${root.path}/lib/$roll/RAW/IMG_0001.CR2').create(recursive: true);
      final version = await library.trashRoll('$roll/$roll-hp5', rawOnly: false);
      expect(version.printsDeleted, 1);
      expect(prints(), ['$roll/$roll-hp5-2/IMG_0001.jpg', '$roll/IMG_0001.jpg']);
      expect((await library.trashRoll(roll, rawOnly: false, flatOnly: true)).printsDeleted, 1);
      expect(prints(), ['$roll/$roll-hp5-2/IMG_0001.jpg']);
      await print('$roll/IMG_0001.jpg');
      final all = await library.trashRoll(roll, rawOnly: false);
      expect((all.printsDeleted, all.rawDeleted), (2, 1));
      expect(Directory('${root.path}/lib/$roll').existsSync(), isFalse);
    });
  });

  group('the film chosen', () {
    late EnlargerController c;

    Future<void> open(int n) async {
      await card(n);
      c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: library,
        films: FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync()),
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      await c.start(lifecycle: false);
      for (var i = 0; i < 100 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      addTearDown(c.dispose);
    }

    Roll r() => c.scan!.rolls.single;
    Set<String> chosen() => c.selection.of(r());
    Future<void> run() async {
      final going = c.developChosen()!;
      await going.done;
      for (var i = 0; i < 100 && c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    test('its prints are shown, and with nothing chosen the frames developed before are', () async {
      await print('$roll/$roll-portra400/IMG_0001.jpg', when: '2026:12:05 10:01:00');
      await open(2);
      expect([for (final f in r().frames) f.developed], [true, false]);
      c.selection.clear();
      c.setFilm(r(), 'hp5');
      expect([for (final f in r().frames) f.developed], [false, false]);
      expect(chosen(), {'IMG_0001'}, reason: 'IMG_0002 was left out before');
      expect(c.selection.toDevelopAgain(r()), isEmpty, reason: 'as HP5 it is new');
      // back to its own film: what the change chose is dropped again
      c.setFilm(r(), null);
      expect(chosen(), isEmpty);
      expect(c.selection.redo, isEmpty);
      expect(r().frames.first.developed, isTrue);
    });

    test('a roll never developed: all of it chosen with the film', () async {
      await open(2);
      c.selection.clear();
      c.setFilm(r(), 'hp5');
      expect(chosen(), {'IMG_0001', 'IMG_0002'});
    });

    test('developed again: a new version unless asked otherwise, and that for one run only', () async {
      await print('$roll/$roll-portra400/IMG_0001.jpg', when: '2026:12:05 10:01:00');
      await open(1);
      final s = c.selection;
      s.toggleFrame(r(), 'IMG_0001');
      expect([s.toDevelopAgain(r()).single.name, s.newVersionsOf(r())], ['IMG_0001', {'$roll-portra400-2'}]);
      s.again = PrintMode.replace;
      await run();
      expect(prints(), ['$roll/$roll-portra400/IMG_0001.jpg']);
      expect(s.again, PrintMode.newVersion);
      s.toggleFrame(r(), 'IMG_0001');
      await run();
      expect(prints(), hasLength(2));
      expect(r().printsDir, '$roll/$roll-portra400-2');
      // one that did not come out is asked for again as it was
      s.retry(r(), 'IMG_0001', PrintMode.replace);
      expect((s.again, s.takeJobs(c.scan!.rolls).single.mode), (PrintMode.replace, PrintMode.replace));
    });

    test('an own profile has its folder, by its name and its base; renamed, its prints are another\'s', () async {
      await open(1);
      const p = FilmProfile(id: 'a1', name: 'Топъл портрет', base: 'portra400');
      await c.saveProfile(p);
      c.setFilm(r(), p.key);
      await run();
      expect(prints(), ['$roll/$roll-portra400_топъл_портрет/IMG_0001.jpg']);
      expect(r().frames.single.developed, isTrue);
      await c.saveProfile(p.copyWith(name: 'Студен'));
      expect(r().frames.single.developed, isFalse);
      await c.deleteProfile(p);
      expect((r().frames.single.developed, r().shownTag), (true, null));
    });
  });
}
