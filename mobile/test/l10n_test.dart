// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app's two languages: which one shows, that both ARB files say the same things, and the Bulgarian
// wording (as the app had it before it learned English), plurals and dates included.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/domain/develop_queue.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/films.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/ui/format.dart';
import 'package:mfilm_enlarger/ui/l10n.dart';

Map<String, dynamic> _arb(String lang) =>
    jsonDecode(File('lib/l10n/app_$lang.arb').readAsStringSync()) as Map<String, dynamic>;

/// The placeholders a message uses ({count}, {count, plural, …}), not the plural cases' text.
Set<String> _uses(String message) => {for (final m in RegExp(r'\{(\w+)[,}]').allMatches(message)) m.group(1)!};

void main() {
  group('which language', () {
    test('the phone in Bulgarian: Bulgarian; in anything else: English', () {
      expect(resolveLocale(const [Locale('bg')]), const Locale('bg'));
      expect(resolveLocale(const [Locale('bg', 'BG')]), const Locale('bg'));
      expect(resolveLocale(const [Locale('en', 'US')]), const Locale('en'));
      expect(resolveLocale(const [Locale('de', 'DE')]), const Locale('en'));
      expect(resolveLocale(const [Locale('ru')]), const Locale('en'));
      // the phone's first language counts
      expect(resolveLocale(const [Locale('de'), Locale('bg')]), const Locale('en'));
      expect(resolveLocale(const [Locale('bg'), Locale('en')]), const Locale('bg'));
      expect(resolveLocale(const []), const Locale('en'));
      expect(resolveLocale(null), const Locale('en'));
    });

    test('the settings: system leaves it to the phone, en and bg choose', () {
      expect(localeOfSetting('system'), isNull);
      expect(localeOfSetting('en'), const Locale('en'));
      expect(localeOfSetting('bg'), const Locale('bg'));
      expect(localeOfSetting('xx'), isNull);
      // a choice reaches the resolution as the only locale, whatever the phone says
      expect(resolveLocale([localeOfSetting('en')!]), const Locale('en'));
      expect(resolveLocale([localeOfSetting('bg')!]), const Locale('bg'));
    });

    test('English first, then Bulgarian; both generated', () {
      expect(supportedLocales, const [Locale('en'), Locale('bg')]);
      expect(AppLocalizations.supportedLocales.toSet(), supportedLocales.toSet());
      expect(lookupAppLocalizations(const Locale('en')).localeName, 'en');
      expect(lookupAppLocalizations(const Locale('bg')).localeName, 'bg');
    });
  });

  group('the ARB files', () {
    test('app_en.arb and app_bg.arb have the same keys', () {
      final en = _arb('en'), bg = _arb('bg');
      Set<String> keys(Map<String, dynamic> m) => m.keys.where((k) => !k.startsWith('@')).toSet();
      expect(keys(bg).difference(keys(en)), isEmpty, reason: 'only in app_bg.arb');
      expect(keys(en).difference(keys(bg)), isEmpty, reason: 'missing in app_bg.arb');
      expect(en['@@locale'], 'en');
      expect(bg['@@locale'], 'bg');
    });

    test('every placeholder is declared in the template and used in both languages', () {
      final en = _arb('en'), bg = _arb('bg');
      for (final k in en.keys.where((k) => !k.startsWith('@'))) {
        final declared = ((en['@$k'] as Map<String, dynamic>?)?['placeholders'] as Map<String, dynamic>?)?.keys.toSet() ?? {};
        expect(_uses(en[k] as String), declared, reason: 'en $k');
        expect(_uses(bg[k] as String), declared, reason: 'bg $k');
      }
    });

    test('twelve months in each language', () {
      for (final lang in ['en', 'bg']) {
        expect(lookupAppLocalizations(Locale(lang)).monthsShort.split(' '), hasLength(12), reason: lang);
      }
    });
  });

  group('Bulgarian, as it was', () {
    final l = lookupAppLocalizations(const Locale('bg'));

    test('counts: 1 лента, 2 ленти, 0 ленти', () {
      expect([l.rollCount(0), l.rollCount(1), l.rollCount(2), l.rollCount(21)], ['0 ленти', '1 лента', '2 ленти', '21 ленти']);
      expect([l.photoCount(1), l.photoCount(14)], ['1 снимка', '14 снимки']);
      expect([l.rawFileCount(1), l.rawFileCount(3)], ['1 RAW файл', '3 RAW файла']);
      expect([l.failedFrames(1), l.failedFrames(2)], ['НЕУСПЕШЕН КАДЪР', 'НЕУСПЕШНИ КАДРИ']);
      expect(l.unshotLost(1), 'Остава 1 незаснет кадър: ще се загуби, както при истинска лента.');
      expect(l.unshotLost(34), 'Остават 34 незаснети кадъра: ще се загубят, както при истинска лента.');
      expect(l.deleteTotal(1, '5 KB'), 'Общо 1 файл, 5 KB. Изтриването не може да се отмени.');
      expect(l.deleteTotal(7, '2 MB'), 'Общо 7 файла, 2 MB. Изтриването не може да се отмени.');
      expect(l.partlyDeleted('009', 2), 'Лента 009 е изтрита само отчасти: 2 файла останаха на картата.');
      expect(l.keepSomeFailed('009', 1), 'Лента 009: 1 RAW файла не се копираха.');
      expect(l.photosInTime(3, '0:42'), '3 снимки за 0:42');
    });

    test('days', () {
      expect(day(l, '2026-12-05 18:16:26'), '5 ДЕК 2026');
      expect(day(l, '2026-01-31'), '31 ЯНУ 2026');
      expect(day(lookupAppLocalizations(const Locale('en')), '2026-12-05 18:16:26'), '5 DEC 2026');
      expect(day(l, '2026-13-01'), '');
      expect(day(l, ''), '');
    });

    test('what the domain reports, in words', () {
      const tag = PlaceTag(PlaceKind.developed, 1, 3);
      expect([placeLabel(l, const PlaceTag(PlaceKind.card, 0, 0)), placeLabel(l, tag), placeLabel(l, const PlaceTag(PlaceKind.rawCopy, 2, 2))],
          ['Карта', 'Проявена 1/3', 'RAW копие']);
      Film film({bool mono = false, bool slide = false, String process = ''}) =>
          Film(index: 0, key: 'k', brand: 'B', name: 'N', mono: mono, slide: slide, process: process);
      expect([filmKind(l, film(mono: true)), filmKind(l, film(slide: true, process: 'X-PRO')), filmKind(l, film(slide: true)), filmKind(l, film())],
          ['Ч/Б', 'крос', 'слайд', 'негатив']);
      expect(sourceErrorText(l, SourceError.noDcim), 'Тук няма DCIM: не е карта от камерата.');
      expect(sourceErrorText(l, SourceError.unreadableAgain), 'Картата не се прочете отново.');
      expect(developInfoText(l, const DevelopInfo(DevelopInfoKind.jpegOnly, frameNo: 3, name: 'IMG_0003.JPG')),
          'Кадър 3: заснет като JPEG, няма RAW (IMG_0003.JPG).');
      expect(developInfoText(l, const DevelopInfo(DevelopInfoKind.unknownFilm, rollLabel: '007', film: 'notafilm')),
          'Лента 007: филмът notafilm не е познат на тази версия, лентата е пропусната.');
      expect(developInfoText(l, const DevelopInfo(DevelopInfoKind.frameFailed, frameNo: 2, detail: 'boom')), 'Грешка: кадър 2: boom');
      expect(thumbSizeLabel(l, 'm'), 'Средни');
      expect(cardName(l, ''), 'Карта');
      expect(cardName(l, 'EOS_DIGITAL'), 'EOS_DIGITAL');
    });

    test('every source error and develop note has words in both languages', () {
      for (final lang in ['en', 'bg']) {
        final x = lookupAppLocalizations(Locale(lang));
        for (final e in SourceError.values) {
          expect(sourceErrorText(x, e), isNotEmpty);
        }
        for (final k in DevelopInfoKind.values) {
          expect(developInfoText(x, DevelopInfo(k, rollLabel: '001', frameNo: 1)), isNotEmpty);
        }
      }
    });
  });
}
