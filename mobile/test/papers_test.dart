// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The photographic papers (lib/domain/papers.dart) on the core's own data/papers.json: which films have which, the
// choice of one for a roll, and that it reaches the core, the prints' folders and what counts as developed.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/papers.dart';
import 'package:mfilm_enlarger/domain/profiles.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/domain/thumbnails.dart';
import 'package:mfilm_enlarger/storage/card_access.dart';
import 'package:mfilm_enlarger/storage/library.dart';
import 'package:mfilm_enlarger/ui/l10n.dart';
import 'package:mfilm_enlarger/ui/widgets/paper_box.dart';

import 'support/fake_engine.dart';
import 'support/prints.dart';

final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
    papersJson: File('assets/data/papers.json').readAsStringSync());

const roll = '001-2026-12-05';
const ektalure = 'kodak-ektalure', premier = 'kodak-endura-premier';

void main() {
  group('the papers', () {
    final papers = films.papers;

    test('papers.json: one reference of each kind, first of its kind; every one with a box and words', () {
      expect(papers.papers, isNotEmpty);
      for (final film in ['hp5', 'portra400']) {
        final list = papers.forFilm(films[film]);
        expect(list.length, greaterThan(1));
        expect([for (final p in list) p.reference], [true, for (var i = 1; i < list.length; i++) false], reason: film);
        expect({for (final p in list) p.kind}, hasLength(1));
      }
      for (final p in papers.papers) {
        expect([p.box.line1, p.box.line2], everyElement(isNotEmpty), reason: p.key);
        expect(p.box.mark, p.kind == PaperKind.colour ? 'RA-4' : anyOf('RC', 'FB'), reason: p.key);
        expect(p.box.ground, isNot(p.box.ink), reason: p.key);
        expect(p.box.band, isNot(p.box.bandInk), reason: p.key);
        for (final lang in ['en', 'bg']) {
          final l = lookupAppLocalizations(Locale(lang));
          expect(paperSays(l, p), isNotEmpty, reason: '$lang ${p.key}');
          if (p.surface.isNotEmpty) expect(paperSurface(l, p), isNotEmpty, reason: '$lang ${p.key}');
          if (p.kind == PaperKind.mono) expect([paperToneWord(l, p), paperWhiteWord(l, p)], everyElement(isNotEmpty), reason: '$lang ${p.key}');
        }
      }
      expect(papers[ektalure]!.displayTitle, 'Kodak Ektalure');
      expect(papers[ektalure]!.box.ink, 0xFF2B1A0E);
      expect(PaperBoxLook.fromJson({'ink': '#1a2'}).ink, 0xFF11AA22, reason: 'three digits');
      // a paper without a box, or with a part of one: the plain package
      final plain = Paper.fromJson({'key': 'x', 'kind': 'bw', 'brand': 'X', 'name': 'Y'})!.box;
      expect((plain.line2, plain.mark, plain.ground, plain.band), ('', '', 0xFFE9E2D6, 0xFF1A1614));
      expect(PaperBoxLook.fromJson({'band': 'red'}).band, 0xFF1A1614);
    });

    test('black-and-white films, C-41 ones too, have theirs, negatives theirs, slides none', () {
      PaperKind? kind(String film) => papers.of(films[film])?.kind;
      expect([kind('hp5'), kind('xp2'), kind('bw400cn')], everyElement(PaperKind.mono));
      expect([kind('portra400'), kind('cinestill800t')], everyElement(PaperKind.colour));
      expect([kind('velvia50'), kind('kodachrome64'), kind('superia200xpro')], everyElement(isNull));
      expect(papers.forFilm(null), isEmpty);
    });

    test('a choice counts only when it is of the film\'s kind and not the reference', () {
      expect(papers.other(films['hp5'], ektalure)?.key, ektalure);
      expect(papers.other(films['hp5'], premier), isNull);
      expect(papers.other(films['hp5'], 'ilford-multigrade-iv-rc'), isNull);
      expect(papers.other(films['velvia50'], premier), isNull);
      expect(papers.other(films['hp5'], 'no-such-paper'), isNull);
      expect(papers.of(films['hp5'], premier)?.key, 'ilford-multigrade-iv-rc');
      expect(PaperCatalog.empty.of(films['hp5'], ektalure), isNull);
      // without its reference a kind has no papers to offer
      expect(PaperCatalog([papers[ektalure]!]).forFilm(films['hp5']), isEmpty);
    });

    test('a print\'s EXIF names the paper too: the film is found all the same', () {
      expect(films.byTitle('Enlarger, like ILFORD HP5 Plus on a paper like KODAK Ektalure')?.key, 'hp5');
      expect(films.byTitle('Enlarger, like KODAK Portra 400 on a paper like KODAK Endura Premier')?.key, 'portra400');
      expect(films.byTitle('Enlarger, like KODAK Portra 400')?.key, 'portra400');
      for (final f in films.films) {
        expect(films.byTitle(f.exifTitle)?.key, f.key, reason: f.exifTitle);
        // as prints made before 0.4.0 say it
        expect(films.byTitle('${f.brand} ${f.name}')?.key, f.key, reason: f.title);
      }
      expect(films.byTitle('ILFORD HP5 Plus on KODAK Ektalure')?.key, 'hp5');
      expect(films.byTitle('KODAK Portra 400 on KODAK Endura Premier')?.key, 'portra400');
      expect(films.byTitle('Enlarger, like nothing'), isNull);
      expect(films.byTitle('Portrait on a rock'), isNull);
    });

    test('the tones put a finished print on another paper; what is not three rows of 256 is refused', () {
      final t = PaperTones.fromJson([
        [for (var i = 0; i < 256; i++) i / 2],
        [for (var i = 0; i < 256; i++) i + .4],
        [for (var i = 0; i < 256; i++) 300 - i],
      ])!;
      expect(t.apply(Uint8List.fromList([100, 100, 100, 255, 255, 0, 10, 7])), [50, 100, 200, 255, 128, 0, 255, 7]);
      expect(t.colour(0x646464), 0xFF3264C8);
      expect(PaperTones.fromJson([<num>[], <num>[], <num>[]]), isNull);
      expect(PaperTones.fromJson(null), isNull);
    });
  });

  group('the paper chosen for a roll', () {
    late Directory root;
    late FakeEngine engine;
    late EnlargerController c;

    setUp(() async {
      root = await Directory.systemTemp.createTemp('mfilm-papers-');
      engine = FakeEngine();
      final d = Directory('${root.path}/card/DCIM/100CANON');
      await d.create(recursive: true);
      final log = StringBuffer('roll = 001\nfilm = portra400\nexposures = 36\nloaded = 2026-12-05 10:00:00\n\n');
      for (var i = 1; i <= 2; i++) {
        await File('${d.path}/IMG_000$i.CR2').writeAsBytes(List.filled(2000, i));
        log.write('$i  IMG_000$i.CR2  2026-12-05 10:0$i:00  f/5\n');
      }
      log.write('\n# rewound 2026-12-05 20:00:00 after 2 of 36 frames\n');
      await File('${d.path}/ROLL_001.TXT').writeAsString('$log');
      c = EnlargerController(
        engine: engine,
        access: FolderCardAccess(['${root.path}/card']),
        library: DirectoryLibrary('${root.path}/lib'),
        films: FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync(),
            papersJson: File('assets/data/papers.json').readAsStringSync()),
        settingsStore: SettingsStore(File('${root.path}/settings.json')),
        cacheDir: Directory('${root.path}/cache'),
        encoder: passthroughEncoder,
        pollInterval: Duration.zero,
      );
      // developed before, on the usual paper
      final f = File('${root.path}/lib/$roll/$roll-portra400/IMG_0001.jpg');
      await f.parent.create(recursive: true);
      await f.writeAsBytes(printJpeg(when: '2026:12:05 10:01:00'));
      await c.start(lifecycle: false);
      for (var i = 0; i < 100 && c.scan == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    tearDown(() async {
      c.dispose();
      await root.delete(recursive: true);
    });

    Roll r() => c.scan!.rolls.single;
    Set<String> chosen() => c.selection.of(r());
    List<String> prints() => [
          for (final f in Directory('${root.path}/lib').listSync(recursive: true))
            if (f is File && f.path.endsWith('.jpg')) f.path.substring('${root.path}/lib/$roll/'.length),
        ]..sort();
    Future<DevelopFinished> run() async {
      engine.developed.clear();
      final done = await c.developChosen()!.done;
      for (var i = 0; i < 100 && c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return done;
    }

    test('none chosen: the usual one, and the core is asked for nothing new', () async {
      expect((c.paperOf(r())?.key, c.otherPaperOf(r())), ('kodak-portra-endura', null));
      expect(c.papersOf(r()).map((p) => p.kind).toSet(), {PaperKind.colour});
      await run();
      expect(engine.developed.single.$3.extra, isEmpty);
      expect(prints(), ['$roll-portra400/IMG_0001.jpg', '$roll-portra400/IMG_0002.jpg']);
      await c.preview(r().frames.first, film: 'portra400');
      expect(engine.previewOptions.last, isEmpty);
    });

    test('another one: its prints are its own, developed with its key into a folder of its own', () async {
      c.selection.clear();
      c.setPaper(r(), premier);
      expect((c.paperOf(r())?.key, r().shownTag), (premier, 'portra400_on_kodak_endura_premier'));
      expect([for (final f in r().frames) f.developed], [false, false], reason: 'on this paper it is new');
      expect(chosen(), {'IMG_0001'}, reason: 'as with another film: what was developed before');
      expect(c.selection.toDevelopAgain(r()), isEmpty);
      expect((await run()).developed, 1);
      expect(engine.developed.single.$3.filmKey, 'portra400');
      expect(engine.developed.single.$3.extra, {'paper': premier});
      expect(prints(), ['$roll-portra400/IMG_0001.jpg', '$roll-portra400_on_kodak_endura_premier/IMG_0001.jpg']);
      expect(r().frames.first.jpgPath, contains('_on_kodak_endura_premier/'));
      await c.preview(r().frames.first, film: 'portra400', paper: c.otherPaperOf(r())?.key);
      expect(engine.previewOptions.last, {'paper': premier});
      // the usual one again: its own prints again
      c.setPaper(r(), 'kodak-portra-endura');
      expect(c.selection.paper, isEmpty);
      expect((r().shownTag, r().frames.first.developed), (null, true));
    });

    test('kept while the film changes within its kind, gone with a film of the other kind or a slide', () {
      c.setPaper(r(), premier);
      c.setFilm(r(), 'ektar100');
      expect((c.otherPaperOf(r())?.key, r().shownTag), (premier, 'ektar100_on_kodak_endura_premier'));
      c.setFilm(r(), 'hp5');
      expect((c.paperOf(r())?.key, r().shownTag), ('ilford-multigrade-iv-rc', 'hp5'));
      c.setPaper(r(), ektalure);
      expect(r().shownTag, 'hp5_on_kodak_ektalure');
      c.setPaper(r(), premier);
      expect(c.otherPaperOf(r()), isNull, reason: 'not for black and white');
      c.setPaper(r(), ektalure);
      c.setFilm(r(), 'velvia50');
      expect(c.papersOf(r()), isEmpty);
      expect((c.paperOf(r()), r().shownTag), (null, 'velvia50'));
      c.setPaper(r(), premier);
      expect(c.selection.paper, isEmpty);
      c.setFilm(r(), null);
      expect((c.paperOf(r())?.key, r().shownTag), ('kodak-portra-endura', null), reason: 'the earlier choice does not come back');
    });

    test('an own profile has the papers of its base; its tones are asked with its LUT; taken away, its paper too', () async {
      const p = FilmProfile(id: 'a1', name: 'Мек', base: 'hp5', lut: '/x/a.cube', lutInput: 'srgb', grainSize: 1.5);
      await c.saveProfile(p);
      c.setFilm(r(), p.key);
      expect(c.paperOf(r())?.key, 'ilford-multigrade-iv-rc');
      c.setPaper(r(), ektalure);
      expect(r().shownTag, 'hp5_мек_on_kodak_ektalure');
      await c.paperTones(p.key);
      expect(engine.tonesAsked.single.$1, 'hp5');
      expect(engine.tonesAsked.single.$2, containsPair('lut', '/x/a.cube'));
      c.selection.selectFrames(r(), all: true);
      await run();
      expect(engine.developed.first.$3.filmKey, 'hp5');
      expect(engine.developed.first.$3.extra, allOf(containsPair('paper', ektalure), containsPair('grain_size', 1.5)));
      // its base changed to a colour film: the paper chosen is not of its kind now
      await c.saveProfile(p.copyWith(base: 'portra400'));
      expect(c.otherPaperOf(r()), isNull);
      c.setPaper(r(), premier);
      await c.deleteProfile(p);
      expect(c.selection.film, isEmpty);
      expect(c.otherPaperOf(r())?.key, premier, reason: 'the roll\'s own film is a negative too');
    });

    test('a new source starts without a choice, as with the film; reading the same one again keeps it', () async {
      c.setPaper(r(), premier);
      await c.rescan();
      expect(r().shownTag, 'portra400_on_kodak_endura_premier');
      c.selection.reset(c.scan!.rolls);
      expect(c.otherPaperOf(r()), isNull);
    });
  });
}
