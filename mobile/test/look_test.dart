// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The colour filters (lib/domain/filters.dart) and the choice of filter and paper, for a whole roll or frame by frame
// (lib/domain/look.dart): which films have filters, what a frame of its own keeps, and that the choice reaches the core,
// the prints' folders, what counts as developed, and the next start of the app.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show ByteData, CachingAssetBundle;
import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/app/bootstrap.dart' show loadFilms;
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/filters.dart';
import 'package:mfilm_enlarger/domain/look.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_dirs.dart';
import 'package:mfilm_enlarger/domain/print_exif.dart';
import 'package:mfilm_enlarger/domain/profiles.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/domain/thumbnails.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/ui/l10n.dart';
import 'package:mfilm_enlarger/ui/widgets/filter_box.dart';

import 'support/fake_engine.dart';
import 'support/prints.dart';

FilmCatalog catalog() => FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
    papersJson: File('assets/data/papers.json').readAsStringSync(), filtersJson: File('assets/data/filters.json').readAsStringSync());

const roll = '001-2026-12-05';
const ektalure = 'kodak-ektalure', premier = 'kodak-endura-premier';

/// The app's assets from the folder, with another filters.json (null: none).
class _Assets extends CachingAssetBundle {
  _Assets(this.filters);
  final String? filters;

  @override
  Future<ByteData> load(String key) async {
    if (!key.endsWith('filters.json')) return ByteData.sublistView(File(key).readAsBytesSync());
    return ByteData.sublistView(utf8.encode(filters ?? (throw StateError('no $key'))));
  }
}

void main() {
  group('the filters', () {
    final films = catalog();
    final filters = films.filters;

    test('filters.json: the ones of the app, in its order, each with a colour and words of its own', () {
      expect([for (final f in filters.filters) f.key], ['8', '15', '21', '25', '11', '58', '47', 'collodion']);
      expect([for (final f in filters.filters) f.number], ['8', '15', '21', '25', '11', '58', '47', '']);
      expect({for (final f in filters.filters) f.key: f.factor}, containsPair('25', 8));
      expect(filters.filters.last.factor, 1);
      expect({for (final f in [null, ...filters.filters]) filterColour(f)}, hasLength(9));
      for (final lang in ['en', 'bg']) {
        final l = lookupAppLocalizations(Locale(lang));
        final names = {for (final f in [null, ...filters.filters]) filterColourName(l, f)};
        expect(names, hasLength(9), reason: lang);
        for (final f in [null, ...filters.filters]) {
          expect([filterColourName(l, f), filterSays(l, f)], everyElement(isNotEmpty), reason: '$lang ${f?.key}');
        }
      }
      final en = lookupAppLocalizations(const Locale('en')), bg = lookupAppLocalizations(const Locale('bg'));
      expect((filterTitle(bg, filters.filters[3]), filterWords(bg, filters.filters[3])), ('червен 25', 'червен филтър'));
      expect((filterTitle(en, null), filterWords(en, filters.filters.last)), ('no filter', 'like wet collodion'));
      // one a later core may bring
      const other = ColourFilter(key: '29', name: 'deep red');
      expect((filterTitle(en, other), filterSays(en, other)), ('deep red 29', ''));
    });

    test('for a black-and-white film the file is worked out for, and its own profiles; never for colour or a slide', () {
      expect(filters.forFilm(films['hp5']), hasLength(8));
      expect([for (final f in films.films) if (!f.mono && filters.forFilm(f).isNotEmpty) f.key], isEmpty);
      expect(filters.forFilm(null), isEmpty);
      const own = FilmProfile(id: 'a1', name: 'Мек', base: 'hp5');
      expect(filters.forFilm(own.asFilm(films['hp5']!)), hasLength(8));
      expect(filters.of(films['hp5'], '25')?.name, 'red');
      expect([filters.of(films['hp5'], Look.noFilter), filters.of(films['hp5'], '29'), filters.of(films['portra400'], '25')], everyElement(isNull));
      expect(FilterCatalog.empty.forFilm(films['hp5']), isEmpty);
      final json = '{"groups": ["a"], "films": {"hp5": "gone"}, "filters": [{"key": "25"}, {"name": "x"}, 3]}';
      final broken = FilterCatalog.parse(json);
      expect(broken.filters.single.factor, 1);
      expect(broken.forFilm(films['hp5']), isEmpty, reason: 'its table is not there');
    });

    test('a filters.json that is not there or cannot be read: no filters, and every film as before', () async {
      final whole = File('assets/data/filters.json').readAsStringSync();
      expect((await loadFilms(bundle: _Assets(whole))).filters.filters, hasLength(8));
      for (final bad in [null, '', whole.substring(0, whole.length ~/ 2), '[]', '{"filters": 3}', '{"films": [1]}']) {
        final films = await loadFilms(bundle: _Assets(bad));
        expect(films['hp5']?.title, 'ILFORD HP5 Plus', reason: '$bad');
        expect(films.papers.forFilm(films['hp5']), hasLength(9));
        expect(films.filters.forFilm(films['hp5']), isEmpty);
      }
    });

    test('the film of a print through a filter: its part of the description', () {
      expect(filmPartOf('Enlarger, like ILFORD HP5 Plus through an orange filter on a paper like KODAK Ektalure'), 'Enlarger, like ILFORD HP5 Plus');
      expect(filmPartOf('Мек through a yellow-green filter'), 'Мек');
      expect(filmPartOf('Мек like wet collodion on a paper like KODAK Azo'), 'Мек');
      expect(filmPartOf('Walking through a forest'), 'Walking through a forest');
    });
  });

  group('the choice', () {
    test('frame by frame a frame keeps only what differs from the roll, which the rest follow', () {
      final look = RollLook()..set(LookPart.filter, '25', const []);
      expect((look.roll, look.plain), (const Look(filter: '25'), false));
      look.mode = LookMode.frame;
      look.set(LookPart.filter, '8', ['A', 'B']);
      look.set(LookPart.paper, ektalure, ['B']);
      expect([look.ownOf('A', LookPart.filter), look.ownOf('A', LookPart.paper), look.ownOf('C', LookPart.filter)], ['8', null, null]);
      expect(look.frames, ['A', 'B']);
      // the roll's own again: not kept
      look.set(LookPart.filter, '25', ['A', 'B']);
      look.set(LookPart.paper, Look.usualPaper, ['A']);
      expect(look.frames, ['B']);
      look.set(LookPart.paper, Look.usualPaper, ['B']);
      expect([look.frames, look.roll.filter], [isEmpty, '25']);
    });

    test('one choice for the roll again: the frames\' are kept, not used, and come back', () {
      final look = RollLook()
        ..mode = LookMode.frame
        ..set(LookPart.filter, '58', ['A', 'B'])
        ..mode = LookMode.roll;
      expect((look.kept, look.ownOf('A', LookPart.filter)), (2, null));
      look.set(LookPart.filter, '15', ['A']);
      expect(look.roll.filter, '15');
      look.mode = LookMode.frame;
      expect((look.kept, look.ownOf('A', LookPart.filter), look.roll.filter), (0, '58', '15'));
    });

    test('a frame\'s choice for the whole roll, and back until something else is chosen', () {
      RollLook made() => RollLook()
        ..set(LookPart.paper, ektalure, const [])
        ..mode = LookMode.frame
        ..set(LookPart.filter, '25', ['A'])
        ..set(LookPart.filter, '8', ['B']);
      final look = made()..applyToRoll('A');
      expect([look.roll, look.frames, look.canUndo], [const Look(filter: '25', paper: ektalure), isEmpty, true]);
      look.undo();
      expect([look.roll, look.frames, look.canUndo], [const Look(paper: ektalure), ['A', 'B'], false]);
      for (final change in <void Function(RollLook)>[(k) => k.set(LookPart.filter, '8', ['C']), (k) => k.mode = LookMode.roll]) {
        final other = made()..applyToRoll('B');
        change(other);
        expect(other.canUndo, isFalse);
        other.undo();
        expect(other.roll.filter, '8');
      }
    });

    test('kept as text and read again; what cannot be read is as if never chosen', () async {
      final look = RollLook()
        ..set(LookPart.paper, ektalure, const [])
        ..mode = LookMode.frame
        ..set(LookPart.filter, 'collodion', ['A'])
        ..set(LookPart.paper, Look.usualPaper, ['A']);
      final again = RollLook.fromJson(look.toJson());
      expect((again.mode, again.roll, again.ownOf('A', LookPart.filter), again.ownOf('A', LookPart.paper)),
          (LookMode.frame, const Look(paper: ektalure), 'collodion', ''));
      expect(RollLook.fromJson('x').plain, isTrue);
      expect(RollLook.fromJson({'mode': 3, 'roll': {'filter': 25}, 'own': {'A': 'x', 'B': {'filter': null}}}).plain, isTrue);

      final dir = await Directory.systemTemp.createTemp('mfilm-looks-');
      addTearDown(() => dir.delete(recursive: true));
      final store = LookStore(File('${dir.path}/looks.json'));
      expect(await store.load(), isEmpty);
      // many changes at once: the last one is what stays
      for (final f in ['8', '15', '25']) {
        store.save({'1': RollLook()..set(LookPart.filter, f, const []), '2': RollLook()}).ignore();
      }
      await store.save({for (var i = 0; i < LookStore.most + 5; i++) '$i': RollLook()..set(LookPart.filter, '47', const []), 'x': RollLook()});
      final kept = await store.load();
      expect((kept.length, kept.keys.first, kept['204']!.roll.filter), (LookStore.most, '5', '47'));
      await store.file.writeAsString('[');
      expect(await store.load(), isEmpty);
    });
  });

  group('the choice for a roll', () {
    late Directory root;
    late FakeEngine engine;
    late EnlargerController c;

    Future<EnlargerController> open() async {
      final c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: DirectoryLibrary('${root.path}/lib'),
        films: catalog(),
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      await c.start(lifecycle: false);
      for (var i = 0; i < 100 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return c;
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('mfilm-look-');
      engine = FakeEngine();
      final d = Directory('${root.path}/card/DCIM/100CANON');
      await d.create(recursive: true);
      final log = StringBuffer('roll = 001\nfilm = hp5\nexposures = 36\nloaded = 2026-12-05 10:00:00\n\n');
      for (var i = 1; i <= 4; i++) {
        await File('${d.path}/IMG_000$i.CR2').writeAsBytes(List.filled(2000, i));
        log.write('$i  IMG_000$i.CR2  2026-12-05 10:0$i:00  f/5\n');
      }
      log.write('\n# rewound 2026-12-05 20:00:00 after 4 of 36 frames\n');
      await File('${d.path}/ROLL_001.TXT').writeAsString('$log');
      c = await open();
    });
    tearDown(() async {
      await c.lookStore.save(c.selection.looks); // what is being written, first
      c.dispose();
      await root.delete(recursive: true);
    });

    Roll r() => c.scan!.rolls.single;
    String name(int i) => 'IMG_000$i';
    Set<String> chosen() => c.selection.of(r());
    List<bool> developed() => [for (final f in r().frames) f.developed];
    List<String> prints() => [
          for (final f in Directory('${root.path}/lib').listSync(recursive: true))
            if (f is File && f.path.endsWith('.jpg')) f.path.substring('${root.path}/lib/$roll/$roll-'.length),
        ]..sort();
    Future<DevelopFinished> run() async {
      engine.developed.clear();
      final done = await c.developChosen()!.done;
      for (var i = 0; i < 100 && c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return done;
    }

    Map<String, Object?> sent() => {
          for (final (_, out, o) in engine.developed) out.split('-').last.split('.').first: o.extra,
        };

    test('none: as before, and the core is asked for nothing new', () async {
      expect((c.lookOf(r()).filter, c.filtersOf(r()).length), (null, 8));
      c.setFilter(r(), Look.noFilter);
      await c.preview(r().frames.first, film: 'hp5');
      expect(engine.previewOptions.last, isEmpty);
      await run();
      expect([for (final d in engine.developed) d.$3.extra], everyElement(isEmpty));
      expect(prints(), [for (var i = 1; i <= 4; i++) 'hp5/${name(i)}.jpg']);
    });

    test('a filter for the roll: before the film, its prints in a folder of their own; without it, developed as before', () async {
      await run();
      expect(chosen(), isEmpty);
      c.setFilter(r(), '25');
      expect([r().shownTag, developed(), chosen().length], ['hp5__f25', [false, false, false, false], 4]);
      expect(c.selection.toDevelopAgain(r()), isEmpty, reason: 'through it they are new');
      c.setPaper(r(), ektalure);
      expect((r().shownTag, chosen().length), ('hp5__f25_on_kodak_ektalure', 4));
      expect((await run()).developed, 4);
      expect(sent()[name(1)], {'filter': '25', 'paper': ektalure});
      expect(engine.developed.first.$3.filmNote, 'Enlarger, like ILFORD HP5 Plus', reason: 'the core says the rest');
      expect(prints(), [for (final d in ['hp5', 'hp5__f25_on_kodak_ektalure']) for (var i = 1; i <= 4; i++) '$d/${name(i)}.jpg']);
      await c.preview(r().frames.first, film: 'hp5', filter: '25', paper: ektalure);
      expect(engine.previewOptions.last, {'filter': '25', 'paper': ektalure});
      // a colour film: the filter is not used, but kept; a slide too
      c.setFilm(r(), 'portra400');
      expect([c.filtersOf(r()), c.lookOf(r()).filter, r().shownTag], [isEmpty, null, 'portra400']);
      c.setFilter(r(), '8');
      c.setFilm(r(), 'velvia50');
      expect(r().shownTag, 'velvia50');
      c.setFilm(r(), null);
      expect([c.lookOf(r()).filter?.key, developed()], ['25', [true, true, true, true]]);
      // a filter there is not changes nothing
      c.setFilter(r(), '29');
      expect(c.lookOf(r()).filter?.key, '25');
    });

    test('three looks on one roll go to three folders; a second run makes nothing; one frame changed is one developed', () async {
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '25', frame: name(2));
      c.setFilter(r(), 'collodion', frame: name(3));
      c.setPaper(r(), ektalure, frame: name(3));
      expect([for (var i = 1; i <= 4; i++) r().tagOf(name(i))], ['hp5', 'hp5__f25', 'hp5__collodion_on_kodak_ektalure', 'hp5']);
      expect((r().shownTag, chosen().length), (null, 4));
      expect((await run()).developed, 4);
      expect(sent(), {
        name(1): <String, Object?>{},
        name(2): {'filter': '25'},
        name(3): {'filter': 'collodion', 'paper': ektalure},
        name(4): <String, Object?>{},
      });
      expect(prints(), ['hp5/${name(1)}.jpg', 'hp5/${name(4)}.jpg', 'hp5__collodion_on_kodak_ektalure/${name(3)}.jpg', 'hp5__f25/${name(2)}.jpg']);
      expect([developed(), chosen(), c.developChosen()], [[true, true, true, true], isEmpty, null]);
      expect(r().printsDir, roll, reason: 'in more than one folder');

      // another filter for one frame: it alone is chosen; taken back, it is not
      c.setFilter(r(), '8', frame: name(4));
      expect([chosen(), developed()], [{name(4)}, [true, true, true, false]]);
      c.setFilter(r(), null, frame: name(4));
      expect(chosen(), isEmpty);
      c.setFilter(r(), '8', frame: name(4));
      expect((await run()).developed, 1);
      expect(prints(), contains('hp5__f8/${name(4)}.jpg'));
      expect(prints(), contains('hp5/${name(4)}.jpg'), reason: 'the old print stays');
    });

    test('developed again: a new version of each look on its own', () async {
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '25', frame: name(2));
      await run();
      c.selection.selectFrames(r(), all: true);
      expect(c.selection.newVersionsOf(r()), {'$roll-hp5-2', '$roll-hp5__f25-2'});
      await run();
      expect(prints().where((p) => p.contains('-2/')), ['hp5-2/${name(1)}.jpg', 'hp5-2/${name(3)}.jpg', 'hp5-2/${name(4)}.jpg', 'hp5__f25-2/${name(2)}.jpg']);
      c.selection.selectFrames(r(), all: true);
      c.selection.again = PrintMode.replace;
      await run();
      expect(prints(), hasLength(8));
    });

    test('developed only through a filter, a frame is not developed without one, nor the other way round', () async {
      c.setFilter(r(), '25');
      await run();
      c.setFilter(r(), Look.noFilter);
      expect([r().shownTag, developed(), chosen().length], [null, [false, false, false, false], 4]);
      expect(r().frames.first.jpgPath, endsWith('$roll-hp5/${name(1)}.jpg'), reason: 'where it will go');
      c.selection.selectFrames(r(), all: false);
      c.selection.toggleFrame(r(), name(1));
      expect((await run()).developed, 1);
      expect(prints(), ['hp5/${name(1)}.jpg', for (var i = 1; i <= 4; i++) 'hp5__f25/${name(i)}.jpg']);
      expect(developed(), [true, false, false, false]);
      // opened anew with the choice forgotten: the same
      c.selection.looks.clear();
      await c.rescan();
      expect(developed(), [true, false, false, false]);
    });

    test('a ticked frame that has a print as it is chosen now is done with, unless the roll is developed again', () async {
      c.setFilter(r(), '25');
      await run();
      c.setFilter(r(), null);
      // opened again: all four are to be developed without the filter, and ticked
      c.selection.reset(c.scan!.rolls);
      expect([chosen().length, c.selection.redo], [4, isEmpty]);
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '25', frame: name(1));
      expect([chosen(), c.selection.redo], [{name(2), name(3), name(4)}, isEmpty]);
      c.setFilter(r(), '8', frame: name(2));
      expect(chosen(), {name(2), name(3), name(4)});
      // the same for the whole roll
      c.setLookMode(r(), LookMode.roll);
      expect(chosen(), hasLength(4));
      c.setFilter(r(), '25');
      expect([chosen(), c.selection.redo, c.developChosen()], [isEmpty, isEmpty, null]);
      // “Develop again” is another matter: what is ticked stays
      c.selection.selectFrames(r(), all: true);
      expect(c.selection.redo, isNotEmpty);
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '8', frame: name(2));
      c.setFilter(r(), '25', frame: name(2));
      expect([chosen().length, c.selection.toDevelopAgain(r()).length], [4, 4]);
    });

    test('taken back, the choice of one frame for all gives back the ticks too', () async {
      await run();
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '25', frame: name(1));
      c.setFilter(r(), '25', frame: name(2));
      c.selection.toggleFrame(r(), name(2));
      expect(chosen(), {name(1)});
      c.applyLook(r(), name(1));
      expect(chosen(), hasLength(3), reason: 'the second was left out by hand, and its filter is the same');
      c.undoLook(r());
      expect(chosen(), {name(1)});
    });

    test('one choice for the roll and back, a frame\'s for all and back: what is shown and chosen goes with it', () async {
      await run();
      c.setLookMode(r(), LookMode.frame);
      expect([chosen(), developed()], [isEmpty, [true, true, true, true]]);
      c.setFilter(r(), '25', frame: name(1));
      c.setFilter(r(), '25', frame: name(2));
      expect(chosen(), {name(1), name(2)});
      c.setLookMode(r(), LookMode.roll);
      expect([chosen(), developed(), c.selection.look(r()).kept], [isEmpty, [true, true, true, true], 2]);
      c.setLookMode(r(), LookMode.frame);
      expect(chosen(), {name(1), name(2)});
      c.applyLook(r(), name(1));
      expect([r().shownTag, r().frameTags, chosen().length], ['hp5__f25', isEmpty, 4]);
      c.undoLook(r());
      expect([r().shownTag, chosen()], [null, {name(1), name(2)}]);
    });

    test('a paper of its own of the other kind of film: the usual one, as in the desktop window', () {
      c.setLookMode(r(), LookMode.frame);
      c.setPaper(r(), ektalure, frame: name(1));
      c.setLookMode(r(), LookMode.roll);
      c.setFilm(r(), 'portra400');
      c.setPaper(r(), premier);
      c.setLookMode(r(), LookMode.frame);
      expect([c.lookOf(r(), name(1)).paper?.key, c.lookOf(r(), name(2)).paper?.key], [null, premier]);
      c.setFilm(r(), null);
      expect(c.lookOf(r(), name(1)).paper?.key, ektalure);
    });

    test('the choices outlive the app; the film chosen for the roll does not', () async {
      await run();
      c.setFilm(r(), 'hp5');
      c.setLookMode(r(), LookMode.frame);
      c.setFilter(r(), '47', frame: name(3));
      c.setPaper(r(), ektalure, frame: name(1));
      await c.lookStore.save(c.selection.looks);
      c.dispose();
      c = await open();
      expect([c.selection.film, c.selection.look(r()).mode], [isEmpty, LookMode.frame]);
      expect((c.lookOf(r(), name(3)).filter?.key, c.lookOf(r(), name(1)).paper?.key), ('47', ektalure));
      expect(developed(), [false, true, false, true], reason: 'what is chosen and not developed so is told at once');
    });

    test('a roll with only prints made through a filter keeps its film', () async {
      final f = File('${root.path}/lib/002-2026-12-06/002-2026-12-06-hp5__f25/IMG_0001.jpg');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(printJpeg(desc: 'Enlarger, like ILFORD HP5 Plus through a red filter'));
      final own = File('${root.path}/lib/003-2026-12-06/003-2026-12-06-hp5_мек__f25/IMG_0001.jpg');
      await own.parent.create(recursive: true);
      await own.writeAsBytes(printJpeg(desc: 'Мек through a red filter on a paper like KODAK Ektalure'));
      await c.openLibrary();
      expect({for (final x in c.scan!.rolls) if (x.rawless) x.film}, {'hp5', 'Мек'});
    });
  });
}
