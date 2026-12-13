// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The Dart port against the desktop's Python (gui_api.py scan / delete / rewind) on the same card and
// library: the real card's layout (test/fixtures/real_card.json: names, sizes and logs read from the
// camera's card) and a synthetic card with the problem cases. The Python's answers are kept as goldens
// (test/fixtures/golden/); when the desktop project's Python is there, it is also run live on a copy in a
// temp folder (set TMPDIR to keep it elsewhere). UPDATE_GOLDENS=1 writes the goldens from it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/card_ops.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/scanner.dart';
import 'package:mfilm_enlarger/storage/directory_tree.dart';
import 'package:mfilm_enlarger/storage/library.dart';

import 'support/fixtures.dart';

const darkroom = '../desktop';
final python = '$darkroom/.venv/bin/python';
final havePython = File(python).existsSync() && File('$darkroom/gui_api.py').existsSync();
final update = Platform.environment['UPDATE_GOLDENS'] == '1';

Future<dynamic> runPy(List<String> args) async {
  final r = await Process.run(python, ['$darkroom/gui_api.py', ...args]);
  if (r.exitCode != 0) throw Exception('gui_api ${args.first}: ${r.stderr}');
  final lines = const LineSplitter().convert(r.stdout as String).where((l) => l.trim().isNotEmpty).toList();
  return jsonDecode(lines.last);
}

/// Absolute paths under [root] as `<root>/…`, recursively.
dynamic norm(dynamic v, String root) {
  if (v is String) return v.startsWith(root) ? '<root>${v.substring(root.length)}' : v;
  if (v is List) return [for (final x in v) norm(x, root)];
  if (v is Map) return <String, dynamic>{for (final e in v.entries) '${e.key}': norm(e.value, root)};
  return v;
}

String refPath(FileRef f, String card) => switch (f) { CardFile(:final path) => '$card/$path', LocalFile(:final path) => path };

/// The Dart scan in gui_api.scan's shape (the fields both have).
List<Map<String, dynamic>> scanShape(ScanResult res, String card, String lib) => [
      for (final r in res.rolls)
        {
          'number': r.number,
          'film': r.film,
          'known': r.known,
          'exposures': r.exposures,
          'loaded': r.loaded,
          'rewound': r.rewound,
          'broken': r.broken,
          'note': r.note,
          'dir': r.dirPath,
          'bytes': r.bytes,
          'on_card': r.onCard,
          'src': r.origin == RollOrigin.card && res.source == ScanSource.card ? card : lib,
          'kept_roll': r.keptRoll,
          'frames': [
            for (final f in r.frames)
              {
                'no': f.no,
                'name': f.name,
                'cr2': refPath(f.read, card),
                'card': refPath(f.source, card),
                'when': f.when,
                'fstop': f.fstop,
                'state': f.state.name,
                'jpg': f.jpgPath,
                'developed': f.developed,
                'kept': f.kept,
              },
          ],
        },
    ];

List<Map<String, dynamic>> pyScanShape(Map<String, dynamic> res) => [
      for (final r in (res['rolls'] as List).cast<Map<String, dynamic>>())
        {
          for (final k in const ['number', 'film', 'known', 'exposures', 'loaded', 'rewound', 'broken', 'note', 'dir', 'bytes', 'on_card', 'src', 'kept_roll'])
            k: r[k],
          'frames': [
            for (final f in (r['frames'] as List).cast<Map<String, dynamic>>())
              {for (final k in const ['no', 'name', 'cr2', 'card', 'when', 'fstop', 'state', 'jpg', 'developed', 'kept']) k: f[k]},
          ],
        },
    ];

Map<String, dynamic> planShape(DeletePlan p, String card) => {
      'number': p.number,
      'files': [for (final f in p.files) '$card/$f'],
      'bytes': p.bytes,
      'raw': p.raw,
      'raw_bytes': p.rawBytes,
      'jpegs': p.jpegs,
      'prints': p.prints,
      'logs': p.logs,
      'undeveloped': p.undeveloped,
      'kept': p.kept,
      if (p.error != null) 'error': p.error,
    };

Map<String, dynamic> rewindShape(RewindResult r, String card) => r.error != null && r.log == null
    ? {'error': r.error}
    : {
        'roll': r.roll,
        'shot': r.shot,
        'exposures': r.exposures,
        'log': '$card/${r.log}',
        'cfg': r.cfg == null ? null : '$card/${r.cfg}',
        'rewound': r.rewound,
      };

Future<List<String>> tree(Directory d) async {
  final out = <String>[];
  await for (final e in d.list(recursive: true)) {
    final rel = e.path.substring(d.path.length + 1);
    out.add(e is Directory ? '$rel/' : rel);
  }
  return out..sort();
}

String stampless(String s) => s.replaceAllMapped(
    RegExp(r'# (rewound|reopened) \d{4}-\d\d-\d\d \d\d:\d\d:\d\d'), (m) => '# ${m.group(1)} WHEN');

void main() {
  final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
      tablesTxt: File('test/fixtures/TABLES.txt').readAsStringSync());
  final scenarios = <String, Manifest Function()>{'real': loadRealManifest, 'synthetic': syntheticManifest};

  for (final s in scenarios.entries) {
    group('parity ${s.key}', () {
      late Directory root;
      late String card, lib;
      late DirectoryLibrary library;
      late List<int> numbers;
      final golden = File('test/fixtures/golden/${s.key}.json');
      Map<String, dynamic> expected = {};

      setUpAll(() async {
        root = await Directory.systemTemp.createTemp('mfilm-parity-');
        await buildManifest(s.value(), root);
        card = '${root.path}/card';
        lib = '${root.path}/lib';
        library = DirectoryLibrary(lib);
        final rolls = await Scanner(films: films, library: library).scan(DirectoryTree(card));
        numbers = [for (final r in rolls.rolls) if (r.onCard) r.number];
        if (havePython) {
          // the Python's answers, live, on this copy
          final py = <String, dynamic>{
            'scan': pyScanShape(await runPy(['scan', '--card', card, '--out', lib]) as Map<String, dynamic>),
            'scan_library': pyScanShape(await runPy(['scan', '--card', lib, '--out', lib]) as Map<String, dynamic>),
            'delete_plan': ((await runPy(['delete', '--card', card, '--out', lib, '--dry-run', for (final n in numbers) ...['--roll', '$n']]))
                as Map)['rolls'],
            'rewind_plan': {for (final n in numbers) '$n': await runPy(['rewind', '--card', card, '--roll', '$n', '--dry-run'])},
          };
          expected = norm(py, root.path) as Map<String, dynamic>;
          if (update) {
            await golden.writeAsString(const JsonEncoder.withIndent(' ').convert(expected));
          }
        }
        if (expected.isEmpty) {
          expect(golden.existsSync(), isTrue, reason: 'no Python and no golden for ${s.key}');
          expected = jsonDecode(golden.readAsStringSync()) as Map<String, dynamic>;
        }
      });

      tearDownAll(() async {
        await root.delete(recursive: true);
      });

      test('scan of the card', () async {
        final res = await Scanner(films: films, library: library).scan(DirectoryTree(card));
        expect(norm(scanShape(res, card, lib), root.path), expected['scan']);
      });

      test('scan of the library (the rolls kept on the phone)', () async {
        final res = await Scanner(films: films, library: library).scan(library.raws);
        expect(res.source, ScanSource.library);
        expect(norm(scanShape(res, card, lib), root.path), expected['scan_library']);
      });

      test('delete plan', () async {
        final plan = await CardOps(library: library).deletePlan(DirectoryTree(card), numbers);
        expect(norm([for (final p in plan) planShape(p, card)], root.path), expected['delete_plan']);
      });

      test('rewind plan', () async {
        final ops = CardOps(library: library);
        final got = {for (final n in numbers) '$n': rewindShape(await ops.rewind(DirectoryTree(card), n, dry: true), card)};
        expect(norm(got, root.path), expected['rewind_plan']);
      });

      test('rewinding and deleting write the same as the Python', () async {
        if (!havePython) {
          markTestSkipped('the desktop project\'s Python is not here');
          return;
        }
        // two fresh copies: one for the Python, one for Dart
        final a = await Directory.systemTemp.createTemp('mfilm-py-');
        final b = await Directory.systemTemp.createTemp('mfilm-dart-');
        try {
          await buildManifest(s.value(), a);
          await buildManifest(s.value(), b);
          final ops = CardOps(library: DirectoryLibrary('${b.path}/lib'));
          final bCard = DirectoryTree('${b.path}/card');
          for (final n in numbers) {
            final py = await runPy(['rewind', '--card', '${a.path}/card', '--roll', '$n']) as Map;
            final dart = await ops.rewind(bCard, n);
            expect(dart.rewound, py['rewound'] == true, reason: 'rewind $n');
            expect(dart.error, py['error'], reason: 'rewind $n');
          }
          final del = await runPy(['delete', '--card', '${a.path}/card', '--out', '${a.path}/lib', for (final n in numbers) ...['--roll', '$n']]) as Map;
          final dres = await ops.delete(bCard, numbers);
          expect(dres.deleted, del['deleted']);
          expect([for (final p in dres.rolls) p.error], [for (final p in (del['rolls'] as List).cast<Map>()) p['error']]);
          expect(await tree(Directory('${b.path}/card')), await tree(Directory('${a.path}/card')));
          // the text files left on the card: the same, but for the rewind's time
          for (final f in await tree(Directory('${a.path}/card'))) {
            if (!RegExp(r'\.(TXT|CFG)$', caseSensitive: false).hasMatch(f)) continue;
            expect(stampless(File('${b.path}/card/$f').readAsStringSync()), stampless(File('${a.path}/card/$f').readAsStringSync()),
                reason: f);
          }
        } finally {
          await a.delete(recursive: true);
          await b.delete(recursive: true);
        }
      });

      test('putting the last roll back in the camera writes the same as the Python', () async {
        if (!havePython) {
          markTestSkipped('the desktop project\'s Python is not here');
          return;
        }
        final last = numbers.reduce((x, y) => x > y ? x : y);
        var putBack = 0;
        for (final cfgText in [
          // the camera's settings with the last roll rewound, and with it loaded and counted further than its frames
          'filmroll.loaded = 0\r\nfilmroll.roll = $last\r\nfilmroll.shot = 2\r\n',
          'filmroll.loaded = 1\nfilmroll.roll = $last\nfilmroll.shot = 30\nfilmroll.lastfile = 9001\n',
          null,
        ]) {
          final a = await Directory.systemTemp.createTemp('mfilm-py-');
          final b = await Directory.systemTemp.createTemp('mfilm-dart-');
          try {
            for (final d in [a, b]) {
              await buildManifest(s.value(), d);
              if (cfgText != null) {
                await Directory('${d.path}/card/ML/SETTINGS').create(recursive: true);
                await File('${d.path}/card/ML/SETTINGS/FILMOS.CFG').writeAsString(cfgText);
              }
            }
            final ops = CardOps(library: DirectoryLibrary('${b.path}/lib'));
            final bCard = DirectoryTree('${b.path}/card');
            for (final n in numbers) {
              final dry = await runPy(['reopen', '--card', '${a.path}/card', '--roll', '$n', '--out', '${a.path}/lib', '--dry-run']) as Map;
              final ddry = await ops.reopen(bCard, n, dry: true);
              expect(ddry.error, dry['error'], reason: 'reopen plan $n');
              if (dry['error'] == null) {
                expect((ddry.shot, ddry.shotNow, ddry.wasRewound), (dry['shot'], dry['shot_now'], dry['was_rewound']), reason: 'reopen plan $n');
                expect(ddry.removed, dry['removed'], reason: 'reopen plan $n');
              }
              final py = await runPy(['reopen', '--card', '${a.path}/card', '--roll', '$n', '--out', '${a.path}/lib']) as Map;
              final dart = await ops.reopen(bCard, n);
              expect((dart.reopened, dart.error), (py['reopened'] == true, py['error']), reason: 'reopen $n');
              if (dart.reopened) putBack++;
            }
            expect(await tree(Directory('${b.path}/card')), await tree(Directory('${a.path}/card')));
            for (final f in await tree(Directory('${a.path}/card'))) {
              if (!RegExp(r'\.(TXT|CFG)$', caseSensitive: false).hasMatch(f)) continue;
              expect(stampless(File('${b.path}/card/$f').readAsStringSync()), stampless(File('${a.path}/card/$f').readAsStringSync()),
                  reason: f);
            }
          } finally {
            await a.delete(recursive: true);
            await b.delete(recursive: true);
          }
        }
        if (s.key == 'synthetic') expect(putBack, greaterThan(0), reason: 'a roll went back in the camera at least once');
      }, timeout: const Timeout(Duration(minutes: 4)));
    });
  }
}
