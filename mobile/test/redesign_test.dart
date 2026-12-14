// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// What the redesign added below the screens: the new settings (pace, contact sheet, new version), the
// pace as the core's threads, a new version read from a release, stops and seconds as the enlarger's
// timer says them, and the film boxes' words.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/manual_rolls.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/selection.dart';
import 'package:mfilm_enlarger/domain/profiles.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/ui/format.dart';
import 'package:mfilm_enlarger/ui/l10n.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart' show rollEvOn;
import 'package:mfilm_enlarger/ui/widgets/film_box.dart';

void main() {
  group('settings', () {
    test('pace, contact sheet and new version are kept, and bad values fall back', () async {
      const s = EnlargerSettings(speed: 'light', contactSheet: true, updates: false);
      final back = EnlargerSettings.fromJson(jsonDecode(jsonEncode(s.toJson())) as Map<String, dynamic>);
      expect((back.speed, back.contactSheet, back.updates), ('light', true, false));
      final d = EnlargerSettings.fromJson({'speed': 'warp', 'contactSheet': 'yes'});
      expect((d.speed, d.contactSheet, d.updates), ('medium', false, true), reason: 'moderate unless chosen');
    });

    test('the pace is the core\'s threads: a quarter, a half, or the core\'s own choice', () {
      expect(EnlargerSettings.threadsFor('light', 8), 2);
      expect(EnlargerSettings.threadsFor('medium', 8), 4);
      expect(EnlargerSettings.threadsFor('fast', 8), 0);
      expect(EnlargerSettings.threadsFor('light', 2), 1);
      expect(EnlargerSettings.threadsFor('medium', 12), 4, reason: 'the core uses 8 at most');
      expect(EnlargerSettings.threadsFor('light', 0), 1);
    });
  });

  group('own profiles', () {
    test('kept as JSON, out-of-range values brought back in', () {
      const p = FilmProfile(id: 'a1', name: 'Мой Portra', base: 'portra400', grainSize: 1.5, kelvin: 4300, noGrain: true);
      final back = FilmProfile.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>)!;
      expect((back.key, back.name, back.base, back.grainSize, back.kelvin, back.noGrain), ('profile:a1', 'Мой Portra', 'portra400', 1.5, 4300, true));
      final odd = FilmProfile.fromJson({'id': 'b', 'name': 'x', 'base': 'hp5', 'grainSize': 9, 'halation': -1, 'kelvin': 99999})!;
      expect((odd.grainSize, odd.halation, odd.kelvin), (4.0, 0.0, 12000));
      expect(FilmProfile.fromJson({'name': 'no id', 'base': 'hp5'}), isNull);
    });

    test('the core gets only what differs from the base, and the LUT with its limit', () {
      expect(const FilmProfile(id: 'a', name: 'n', base: 'portra400').coreOptions(), isEmpty);
      final p = const FilmProfile(id: 'a', name: 'n', base: 'portra400', lut: '/x/a.cube', lutInput: 'slog3sg3', halation: 2, noGrain: true);
      expect(p.coreOptions(lutMaxSize: 65), {'halation': 2.0, 'no_grain': true, 'lut': '/x/a.cube', 'lut_input': 'slog3sg3', 'lut_max_size': 65});
    });

    test('a profile looks like its base on the screens, under its own name', () {
      final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync());
      final f = const FilmProfile(id: 'a', name: 'Мой', base: 'hp5').asFilm(films['hp5']!);
      expect((f.key, f.displayTitle, f.exifTitle, f.iso, f.kind), ('profile:a', 'Мой', 'Мой', 400, FilmKind.mono));
    });

    test('a LUT against the memory free: fits, tight, too big; the biggest size the memory takes', () {
      expect(lutFit(100, null), LutFit.fits);
      expect(lutFit(100, 1000), LutFit.fits);
      expect(lutFit(500, 1000), LutFit.tight);
      expect(lutFit(800, 1000), LutFit.tooBig);
      // 33 points took 12 * 33³ bytes: a 256-point one needs 201 MB
      final b33 = 12 * 33 * 33 * 33;
      expect(lutMaxSize(33, b33, null), 256);
      expect(lutMaxSize(33, b33, 1 << 34), 256);
      expect(lutMaxSize(33, b33, 100000000), lessThan(256));
      expect(lutMaxSize(33, b33, 100000000), greaterThan(33));
    });
  });

  group('other makes', () {
    test('their RAW files by the name\'s ending', () {
      for (final n in ['DSC_0001.NEF', 'a.arw', 'P1.RW2', 'x.dng', 'IMG_1.CR3', 'y.ORF', 'z.raf']) {
        expect(isRawName(n), isTrue, reason: n);
      }
      for (final n in ['a.jpg', 'ROLL_001.TXT', 'CR2', '.nef']) {
        expect(isRawName(n), isFalse, reason: n);
      }
    });

    test('a roll loaded by hand: its folder NNN-YYYY-MM-DD, kept as JSON', () async {
      final r = ManualRoll(number: 13, film: 'portra400', loaded: '2026-12-12 10:00:00', frames: const [ManualFrame('DCIM/100NIKON/DSC_0001.NEF', '2026-12-01 10:00:00')]);
      expect(r.dirName, '013-2026-12-12');
      final dir = await Directory.systemTemp.createTemp('mfilm-manual-');
      try {
        final st = ManualRollStore(File('${dir.path}/m.json'));
        await st.save({'card-a': [r]});
        final back = await st.load();
        expect(back['card-a']!.single.frames.single.path, 'DCIM/100NIKON/DSC_0001.NEF');
      } finally {
        await dir.delete(recursive: true);
      }
    });
  });

  group('the timer\'s words', () {
    test('stops in thirds and halves', () {
      expect([0.0, 1 / 3, -.5, 2 / 3, 1.0, 4 / 3, -5 / 6, 3.0].map(stops), ['±0', '+⅓', '−½', '+⅔', '+1', '+1⅓', '−⅚', '+3']);
      expect(stops(0.25), '+0.3', reason: 'anything else with one decimal');
    });

    test('the enlarger\'s seconds: 16 at ±0, a lighter print a shorter exposure', () {
      expect(exposureSeconds(0), 16);
      expect(exposureSeconds(.5), closeTo(11.31, .01));
      expect(exposureSeconds(-.5), closeTo(22.63, .01));
      expect(exposureSeconds(-1), 32);
      expect((exposureSeconds(2), exposureSeconds(3)), (4, 2));
    });

    test('seconds and durations in both languages', () {
      final en = lookupAppLocalizations(const Locale('en')), bg = lookupAppLocalizations(const Locale('bg'));
      expect((decimal(en, 8.5), decimal(bg, 8.5)), ('8.5', '8,5'));
      expect((duration(bg, 42), duration(bg, 72), duration(bg, 180)), ('42 с', '1 мин 12 с', '3 мин'));
      expect(duration(en, 72), '1 min 12 s');
      expect(bg.printsInTime(3, duration(bg, 72)), '3 отпечатъка за 1 мин 12 с');
      expect(bg.exposeFrames(4), 'Експонирай 4 кадъра');
      expect(bg.exposeFrames(1), 'Експонирай 1 кадър');
    });

    test('a roll with only its prints on the phone: its correction cannot be set (nothing to develop)', () {
      Roll roll(FrameState state, {bool rawless = false}) => Roll(
          number: 7, film: 'hp5', known: true, exposures: 2, loaded: '2026-12-01 00:00:00', rewound: true, broken: false,
          note: '', dirName: '007-2026-12-01', dirPath: '/p/007-2026-12-01', bytes: 0, onCard: false,
          origin: RollOrigin.library, keptRoll: false, rawless: rawless,
          frames: [
            for (var i = 1; i <= 2; i++)
              Frame(no: i, name: 'IMG_000$i', read: LocalFile('/p/$i.jpg'), source: LocalFile('/p/$i.jpg'), when: '', fstop: '',
                  state: state, jpgPath: '/p/$i.jpg', developed: true, kept: false),
          ]);
      final s = Selection();
      expect(rollEvOn(s, roll(FrameState.missing, rawless: true)), isFalse);
      expect(rollEvOn(s, roll(FrameState.ok)), isTrue);
    });
  });

  group('the film boxes', () {
    final films = FilmCatalog.parse(File('test/fixtures/films.json').readAsStringSync());
    final bg = lookupAppLocalizations(const Locale('bg'));

    test('the name without its speed, the speed in DIN, the band', () {
      final p = films['portra400']!;
      expect(boxName(p), 'PORTRA');
      expect(din(400), 27);
      expect((din(100), din(3200), din(50), din(125)), (21, 36, 18, 22));
      expect(bandText(bg, p, exposures: 36), 'Цветен негатив · 135-36 · ISO 400/27°');
      expect(bandText(bg, p), 'Цветен негатив · ISO 400/27°', reason: 'no 135-N in the choice of film');
    });

    test('the sections: colour, slide (cross too), black and white, cinema', () {
      Film? f(String k) => films[k];
      if (f('cinestill800t') != null) {
        expect(inGroup(f('cinestill800t')!, FilmGroup.cinema), isTrue);
        expect(boxKind(bg, f('cinestill800t')!), 'Кино');
      }
      if (f('velvia50') != null) expect(inGroup(f('velvia50')!, FilmGroup.slide), isTrue);
      if (f('hp5') != null) expect(inGroup(f('hp5')!, FilmGroup.mono), isTrue);
      expect(inGroup(f('portra400')!, FilmGroup.colour), isTrue);
      expect(inGroup(f('portra400')!, FilmGroup.slide), isFalse);
    });
  });
}
