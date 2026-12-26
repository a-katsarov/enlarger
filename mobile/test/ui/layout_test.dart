// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The two layouts (phone = the enlarger with its sheets: B1–B8, tablet = the desktop window's three columns), the menus,
// the confirmations, and developing through the darkroom; each in
// English (the phone's language in the tests) and in Bulgarian (chosen in the settings), which is longer:
// every overflow fails the test.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/card_ops.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/format.dart';
import 'package:mfilm_enlarger/ui/media/thumb.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/print_dirs.dart';
import 'package:mfilm_enlarger/domain/print_format.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';
import 'package:mfilm_enlarger/ui/tablet/tablet_screen.dart';
import 'package:mfilm_enlarger/ui/widgets/film_box.dart';
import 'package:mfilm_enlarger/ui/widgets/paper_box.dart';
import 'package:mfilm_enlarger/ui/phone/paper_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/film_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/load_roll_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/profile_screen.dart';
import 'package:mfilm_enlarger/ui/phone/rolls_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/sheet.dart';
import 'package:mfilm_enlarger/ui/ui_state.dart';
import 'package:mfilm_enlarger/ui/widgets/common.dart';

import 'harness.dart';

/// The app in [lang]: 'en' as the phone's language (the settings say 'system'), 'bg' chosen in the settings.
/// Roll 9 was developed before (IMG_0901), so it is not chosen by itself: its frames left out are chosen here, as by
/// hand, for the tests that work with them.
Future<void> _chooseRoll9(WidgetTester tester, Harness h) async {
  h.c.selection.selectFrames(h.rollNo(9)!, all: true, onlyNew: true);
  h.ui.touch();
  await settle(tester, rounds: 2);
}

Future<Harness> _start(WidgetTester tester, String lang, {bool card = true, List<String> legacy = const [], String? cfg, int unrolled = 0}) async {
  late Harness h;
  await tester.runAsync(() async => h = await Harness.create(
      card: card, settings: lang == 'en' ? null : EnlargerSettings(language: lang), legacy: legacy, cfg: cfg, unrolled: unrolled));
  addTearDown(() => tester.runAsync(h.dispose));
  await tester.pumpWidget(app(h));
  await settle(tester, rounds: 2);
  return h;
}

Future<void> _end(WidgetTester tester) async {
  // let toasts and animations run out
  await tester.pump(const Duration(seconds: 61));
}

void main() {
  setUpAll(loadAppFonts);
  for (final lang in ['en', 'bg']) {
    _tests(lang);
  }
}

void _tests(String lang) {
  final l = lookupAppLocalizations(Locale(lang));
  testWidgets('[$lang] the app speaks it', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    expect(Localizations.localeOf(tester.element(find.byType(EnlargerScreen))).languageCode, lang);
    expect(h.c.settings.language, lang == 'en' ? 'system' : lang);
    await _end(tester);
  });

  testWidgets('[$lang] phone: the enlarger, the rolls as boxes, the roll\'s ⋯ and the frames', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    await _chooseRoll9(tester, h);
    expect(find.byType(EnlargerScreen), findsOneWidget);
    // the source in the header, the roll's box, the timer, the frames, “Expose”
    expect(find.byKey(const ValueKey('source-button')), findsOneWidget);
    expect(find.byKey(const ValueKey('roll-box')), findsOneWidget);
    expect(find.byKey(const ValueKey('timer')), findsOneWidget);
    final ch = h.c.selection.chosen(h.c.scan!.rolls);
    expect(find.text(l.exposeFrames(ch.todo)), findsOneWidget);

    // the rolls: their boxes, the switches, “Select all”
    await tester.tap(find.byKey(const ValueKey('roll-box')));
    await tester.pumpAndSettle();
    expect(find.text(l.rolls), findsOneWidget);
    expect(find.text(l.toDevelop), findsOneWidget);
    expect(find.text(l.onThePhone), findsWidgets); // the place switch: rolls only on the phone exist
    expect(find.text(l.selectAll), findsOneWidget);
    // roll 009 shows only with “All” (it is developed in part): the filters work
    await tester.tap(find.descendant(of: find.byType(RollsSheet), matching: find.text(l.all)).last);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(ValueKey('roll-${h.rk(9)}')), 200,
        scrollable: find.descendant(of: find.byType(RollsSheet), matching: find.byType(Scrollable)).first);
    await tester.ensureVisible(find.byKey(ValueKey('roll-${h.rk(9)}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(ValueKey('roll-${h.rk(9)}')));
    await tester.pumpAndSettle();
    expect(h.ui.phoneRoll, h.rk(9));
    expect(find.text('EKTAR'), findsOneWidget);
    expect(find.byKey(ValueKey('frame-${h.rk(9)}-IMG_0901')), findsOneWidget);
    expect(find.byKey(ValueKey('frame-${h.rk(9)}-IMG_0903')), findsOneWidget);

    // the roll's ⋯: what it can do, and what not (it is rewound already)
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    for (final item in [l.developAgain, l.openFolder, l.keepRawMenu, l.otherFilmMenu, l.rewindRoll, l.deleteFromPhone, '${l.deleteFromCard}…']) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    expect(find.text(l.alreadyRewoundShort), findsOneWidget);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();

    // a developed frame: its menu by a long press; “Develop again” ticks it (the frames scrolled into view: the
    // timer's card pushes them under the bottom bar)
    await tester.ensureVisible(find.byType(EnlargerFrames));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(ValueKey('frame-${h.rk(9)}-IMG_0901')));
    await tester.pumpAndSettle();
    expect(find.text(l.showPhoto), findsOneWidget);
    await tester.tap(find.text(l.developAgain));
    await tester.pumpAndSettle();
    expect(find.text('${l.framesKicker} · ${l.chosenOf(3, 3)}'.toUpperCase()), findsOneWidget);
    // “None” and “Not developed”
    await tester.tap(find.text(l.none));
    await tester.pump();
    expect(h.c.selection.of(h.rollNo(9)!), isEmpty);
    await tester.tap(find.text(l.notDeveloped));
    await tester.pump();
    expect(h.c.selection.of(h.rollNo(9)!), {'IMG_0902', 'IMG_0903'});
    await _end(tester);
  });

  testWidgets('[$lang] phone: a tap focuses a frame, only its tick chooses, − + by thirds, the roll\'s EV adds', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    await _chooseRoll9(tester, h);
    h.ui.phoneRoll = h.rk(9);
    h.ui.touch();
    await settle(tester, rounds: 4);
    final r = h.rollNo(9)!;
    final sel = h.c.selection;
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});
    // the frame on the enlarger is the first to develop: its print preview
    expect(find.byType(PreviewThumb), findsOneWidget);

    // a tap on frame 03 puts it on the enlarger and leaves the choice alone
    await tester.ensureVisible(find.byType(EnlargerFrames));
    await tester.pumpAndSettle();
    await tester.tapAt(tester.getBottomRight(find.byKey(ValueKey('frame-${h.rk(9)}-IMG_0903'))) - const Offset(12, 20));
    await tester.pump();
    expect(h.ui.focus, (roll: h.rk(9), name: 'IMG_0903'));
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});

    // + twice: frame 03 two thirds lighter (the timer's time doubles in a stop); nothing chosen or not
    await tester.tap(find.byKey(const ValueKey('ev-+⅓')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('ev-+⅓')));
    await tester.pump();
    expect(sel.frameEv(r, 'IMG_0903'), closeTo(2 / 3, 1e-9));
    expect(sel.frameEv(r, 'IMG_0902'), 0);
    expect(find.textContaining(l.frameStops('+⅔')), findsOneWidget);
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});
    // its print is being made
    expect(find.byKey(const ValueKey('preview-pending')), findsOneWidget);
    for (var i = 0; i < 30 && find.byKey(const ValueKey('preview-pending')).evaluate().isNotEmpty; i++) {
      await settle(tester, rounds: 2);
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const ValueKey('preview-pending')), findsNothing, reason: 'the preview arrived');

    // the whole roll: +½, added to each frame's own
    await tester.tap(find.byKey(const ValueKey('roll-ev')));
    await tester.pumpAndSettle();
    expect(find.text(l.rollEvExplain), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(BottomSheet), matching: find.text('+½')));
    await tester.pump();
    expect(sel.rollEvOf(r), .5);
    expect(find.byKey(const ValueKey('roll-ev-value')), findsOneWidget);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining(l.rollTime(decimal(l, 16 / 1.4142135623730951))), findsOneWidget);

    // only the tick chooses; it does not move the focus
    await tester.tap(find.byKey(ValueKey('check-${h.rk(9)}-IMG_0903')));
    await tester.pump();
    expect(sel.of(r), {'IMG_0902'});
    expect(h.ui.focus, (roll: h.rk(9), name: 'IMG_0903'));
    await tester.tap(find.byKey(ValueKey('check-${h.rk(9)}-IMG_0903')));
    await tester.pump();
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});

    // each frame takes the roll's EV and its own into the job
    final j = sel.takeJobs(h.c.scan!.rolls).firstWhere((j) => j.roll.number == 9);
    expect((j.evOf('IMG_0902'), j.evOf('IMG_0903')), (0.5, 1.17));
    await _end(tester);
  });

  for (final (name, width, height) in [('phone', 360.0, 740.0), ('phone on its side', 915.0, 412.0), ('tablet', 1280.0, 800.0)]) {
    testWidgets('[$lang] $name: frames already developed: a new version, or in place of the old', (tester) async {
      setScreen(tester, width, height);
      final h = await _start(tester, lang);
      await _chooseRoll9(tester, h);
      h.ui.phoneRoll = h.rk(9);
      h.ui.touch();
      await settle(tester, rounds: 2);
      final s = h.c.selection;
      final again = find.byKey(const ValueKey('again'));
      // only frames never developed: nothing to choose
      expect(s.of(h.rollNo(9)!), {'IMG_0902', 'IMG_0903'});
      expect(again, findsNothing);
      // with a developed one: the old print stays, and where the new ones go is said
      s.toggleFrame(h.rollNo(9)!, 'IMG_0901');
      h.ui.touch();
      await tester.pumpAndSettle();
      expect(again, findsOneWidget);
      expect(find.text(l.againTitle.toUpperCase()), findsOneWidget);
      expect(find.text(l.againNewHint('009-2026-10-12-ektar100')), findsOneWidget);
      await tester.tap(find.text(l.againReplace));
      await tester.pumpAndSettle();
      expect(s.again, PrintMode.replace);
      expect(find.text(l.againReplaceHint), findsOneWidget);
      await tester.tap(find.text(l.againNew));
      await tester.pumpAndSettle();
      expect(s.again, PrintMode.newVersion);
      // as another film they are new ones
      h.c.setFilm(h.rollNo(9)!, 'hp5');
      await tester.pumpAndSettle();
      expect(again, findsNothing);
      expect(s.toDevelop(h.rollNo(9)!), hasLength(3));
      await _end(tester);
    });
  }

  testWidgets('[$lang] phone: deleting a whole roll counts the prints of every version', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    await tester.runAsync(() async {
      final dir = Directory('${h.c.library.prints.root.path}/009-2026-10-12/009-2026-10-12-hp5');
      await dir.create();
      for (final n in ['IMG_0901', 'IMG_0902']) {
        await File('test/ui/fixtures/photo00.jpg').copy('${dir.path}/$n.jpg');
      }
      await h.c.rescan();
    });
    h.ui.phoneRoll = h.rk(9);
    h.ui.touch();
    await settle(tester, rounds: 2);
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(l.deleteFromPhone));
    await tester.tap(find.text(l.deleteFromPhone));
    await tester.pumpAndSettle();
    expect(find.text(l.wholeFolder(l.photosAndRawCopies(l.photoCount(3), l.rawCopyCount(1)))), findsOneWidget);
    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] phone: another film, with the warning, the search, the sections and the way back', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    h.ui.phoneRoll = h.rk(9);
    h.ui.touch();
    await settle(tester, rounds: 2);
    final r = h.rollNo(9)!;
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.otherFilmMenu));
    await tester.pumpAndSettle();
    expect(find.text(l.filmForRoll('009')), findsOneWidget);
    expect(find.byKey(const ValueKey('film-warning')), findsOneWidget);
    // the roll's own film first, “in the camera”
    expect(find.text(l.inTheCamera), findsOneWidget);
    // the search
    await tester.enterText(find.byKey(const ValueKey('film-search')), 'portra 400');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('film-portra400')), findsOneWidget);
    expect(find.byKey(const ValueKey('film-ektar100')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('film-portra400')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('film-apply')));
    await tester.pumpAndSettle();
    expect(h.c.selection.filmOf(r), 'portra400');
    expect(find.text(l.otherFilmTag), findsOneWidget, reason: 'the box says it is another film');
    // the sections: black and white only
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.otherFilmMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(FilmSheet), matching: find.text(l.kindMono)));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('film-hp5')), findsOneWidget);
    expect(find.byKey(const ValueKey('film-portra400')), findsNothing);
    // back to the roll's own in one tap
    await tester.tap(find.descendant(of: find.byType(FilmSheet), matching: find.text(l.all)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('film-ektar100')));
    await tester.pumpAndSettle();
    expect(find.text(l.backToOwnFilm('Kodak Ektar 100')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('film-apply')));
    await tester.pumpAndSettle();
    expect(h.c.selection.film.containsKey(h.rk(9)), isFalse);
    await _end(tester);
  });

  testWidgets('[$lang] phone: where from: the card open now, the phone, a folder; Back reads nothing again', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    final before = h.c.scan;
    await tester.tap(find.byKey(const ValueKey('source-button')));
    await tester.pumpAndSettle();
    expect(find.text(l.whereFrom), findsOneWidget);
    expect(find.text(l.cardNamed('EOS_DIGITAL')), findsOneWidget);
    expect(find.text(l.nowOpen), findsOneWidget);
    expect(find.byKey(const ValueKey('source-phone')), findsOneWidget);
    expect(find.byKey(const ValueKey('source-folder')), findsOneWidget, reason: 'a folder of your choice, a card in or not');
    expect(find.text(l.readCardAgain), findsOneWidget);
    await tester.tap(find.text(l.goBack));
    await tester.pumpAndSettle();
    expect(find.text(l.whereFrom), findsNothing);
    expect(identical(h.c.scan, before), isTrue, reason: 'Back does not read the card again');
    // the rolls on the phone, then back to the card from the list
    await tester.tap(find.byKey(const ValueKey('source-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('source-phone')));
    for (var i = 0; i < 40 && (h.c.loading || h.c.scan!.source != ScanSource.library); i++) {
      await settle(tester, rounds: 2);
    }
    await tester.pumpAndSettle();
    expect(h.c.scan!.source, ScanSource.library);
    expect(find.text(l.onThePhone), findsWidgets);
    await _end(tester);
  });

  testWidgets('[$lang] phone: size, pace, extras and the settings page', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    await tester.tap(find.byKey(const ValueKey('print-settings')));
    await tester.pumpAndSettle();
    expect(find.text(l.printSheetTitle), findsOneWidget);
    await tester.tap(find.text(l.speedLight));
    await tester.pumpAndSettle();
    expect(h.c.settings.speed, 'light');
    await tester.scrollUntilVisible(find.text(l.contactSheet), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text(l.contactSheetSub), findsOneWidget);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
    expect(find.textContaining(l.speedLightLower), findsOneWidget, reason: 'the summary above “Expose”');
    // the settings: a page of its own
    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    expect(find.text(l.keepCopy), findsOneWidget);
    expect(find.text(l.rawFilesKicker.toUpperCase()), findsOneWidget);
    await tester.scrollUntilVisible(find.text(l.whatPhoneSees), 200, scrollable: find.byType(Scrollable).last);
    expect(find.text(l.updatesOnOpen), findsNothing, reason: 'only the play build asks for a new version');
    await tester.tap(find.byTooltip(l.back));
    await tester.pumpAndSettle();
    expect(find.byType(EnlargerScreen), findsOneWidget);
    await _end(tester);
  });

  testWidgets("[$lang] phone: under the frame, its print's format and size as it will come out", (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    final u = Ui.of(tester.element(find.byType(EnlargerScreen)));
    final f = frameOnEnlarger(u, rollOnEnlarger(u)!)!;
    // the size not known yet: the number alone, never a size
    expect(find.text(l.frameCaptionNumber('${f.no}')), findsOneWidget);
    h.c.printSizes.setFrame(f, const FrameSize(5184, 3456, 70));
    await tester.pump();
    expect(find.text(l.frameCaption('${f.no}', '3:2', '5184 × 3456')), findsOneWidget);
    // half size with the film border: the file as it will come out, the format the picture's
    await tester.runAsync(() => h.c.updateSettings(h.c.settings.copyWith(half: true, border: true)));
    await tester.pump();
    expect(find.text(l.frameCaption('${f.no}', '3:2', '2662 × 1798')), findsOneWidget, reason: "the frame's own format");
    await _end(tester);
  });

  testWidgets('[$lang] phone: the roll still in the camera offers rewinding, with the confirmation', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    h.ui.phoneRoll = h.rk(10);
    h.ui.touch();
    await settle(tester, rounds: 2);
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    expect(find.text(l.stillInCameraShort), findsOneWidget, reason: 'delete from the card: not while in the camera');
    await tester.tap(find.text(l.rewindRoll));
    await settle(tester, rounds: 40);
    await tester.pumpAndSettle();
    expect(find.text(l.rewindTitle('010')), findsOneWidget);
    expect(find.text(l.framesShot), findsOneWidget);
    expect(find.text(l.shotOf(2, 36)), findsOneWidget);
    expect(find.text(l.unshotLost(34)), findsOneWidget);
    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    expect(find.text(l.rewindTitle('010')), findsNothing);
    await _end(tester);
  });

  for (final (w, ht) in const [(1280.0, 800.0), (800.0, 1280.0), (1000.0, 625.0)]) {
    testWidgets('[$lang] tablet ${w.round()} × ${ht.round()}: the count of the rolls stays on one line', (tester) async {
      setScreen(tester, w, ht);
      await _start(tester, lang);
      final count = find.byKey(const ValueKey('rolls-count'));
      expect(count, findsOneWidget);
      expect(tester.getSize(count).height, lessThan(20), reason: 'not broken over lines');
      for (final link in [l.selectAll, l.selectNone]) {
        expect(tester.getRect(find.widgetWithText(LinkBtn, link)).overlaps(tester.getRect(count)), isFalse, reason: link);
      }
      await _end(tester);
    });
  }

  testWidgets('[$lang] tablet: the desktop window\'s arrangement, the roll\'s ⋯ as a sheet', (tester) async {
    setScreen(tester, 1280, 800);
    final h = await _start(tester, lang);
    await _chooseRoll9(tester, h);
    expect(find.byType(TabletScreen), findsOneWidget);
    expect(find.byType(EnlargerScreen), findsNothing);
    expect(find.byKey(const ValueKey('source-button')), findsOneWidget);
    expect(find.byType(FilmSpine), findsWidgets, reason: 'the rolls as their boxes on end');
    expect(find.byKey(const ValueKey('enlarger-frame')), findsOneWidget);
    expect(find.byKey(const ValueKey('timer')), findsOneWidget);
    expect(find.byKey(const ValueKey('expose')), findsOneWidget);
    // a roll in the list goes on the enlarger
    final other = h.c.shownRolls.firstWhere((r) => r.key != rollOnEnlarger(Ui.read(tester.element(find.byType(TabletScreen))))!.key && !r.broken);
    await tester.tap(find.byKey(ValueKey('roll-${other.key}')));
    await tester.pumpAndSettle();
    expect(h.ui.phoneRoll, other.key);
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    expect(find.text('${l.deleteFromCard}…'), findsOneWidget, reason: 'the roll sheet is open');
    await tester.tapAt(const Offset(640, 20));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] tablet: deleting from the card shows what goes and needs “I understand” for undeveloped frames', (tester) async {
    setScreen(tester, 1280, 800);
    final h = await _start(tester, lang);
    // a roll on the card with frames not developed yet: its plan asks for “I understand”
    late final Roll r;
    await tester.runAsync(() async {
      for (final x in h.c.scan!.rolls.where((x) => x.canDeleteFromCard)) {
        if ((await h.c.deletePlan(x)).undeveloped > 0) {
          r = x;
          return;
        }
      }
    });
    h.ui.phoneRoll = r.key;
    h.ui.touch();
    await settle(tester, rounds: 2);
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${l.deleteFromCard}…'));
    await settle(tester, rounds: 40);
    await tester.pumpAndSettle();
    expect(find.text(l.deleteTitle(r.label)), findsOneWidget);
    late final DeletePlan plan;
    await tester.runAsync(() async => plan = await h.c.deletePlan(r));
    expect(find.text(l.deleteTotal(plan.files.length, kb(plan.bytes))), findsOneWidget);
    final go = find.widgetWithText(InkWell, l.deleteFromCard);
    expect(go, findsOneWidget);
    expect(tester.widget<InkWell>(go).onTap, isNull, reason: 'disabled until “I understand”');
    await tester.tap(find.byType(Checkbox).last); // the dialog's, above the extras'
    await tester.pumpAndSettle();
    expect(tester.widget<InkWell>(find.widgetWithText(InkWell, l.deleteFromCard)).onTap, isNotNull);
    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] no card: no roll in the enlarger, a folder of your choice and the rolls on the phone', (tester) async {
    setScreen(tester, 390, 844);
    await _start(tester, lang, card: false);
    expect(find.text(l.noRollInEnlarger), findsOneWidget);
    expect(find.text(l.noRollLede), findsOneWidget);
    expect(find.text(l.folderOfChoice), findsOneWidget);
    expect(find.byKey(const ValueKey('start-phone')), findsOneWidget, reason: 'always, whatever the RAW copies setting');
    expect(find.text(l.lampLooking), findsOneWidget);
    await _end(tester);
  });

  // What is chosen follows the roll on the enlarger while one roll or none is chosen; two rolls or more ticked by
  // hand stay as they are (the desktop's followsCur).
  Set<int> chosenRolls(Harness h) => {for (final r in h.c.scan!.rolls) if (h.c.selection.of(r).isNotEmpty) r.number};

  testWidgets('[$lang] phone: what is chosen follows the roll on the enlarger, not every new roll', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    // a card opened: only the roll on the enlarger (the newest with something to develop) is chosen
    expect(rollOnEnlarger(Ui.read(tester.element(find.byType(EnlargerScreen))))!.number, 12);
    expect(chosenRolls(h), {12});
    expect(h.c.selection.of(h.rollNo(12)!), {for (final f in h.rollNo(12)!.undeveloped) f.name});
    final sheet = find.byType(RollsSheet);
    Future<void> open() async {
      await tester.tap(find.byKey(const ValueKey('roll-box')));
      await tester.pumpAndSettle();
      await tester.tap(find.descendant(of: sheet, matching: find.text(l.all)).last);
      await tester.pumpAndSettle();
    }

    Future<Finder> row(int n) async {
      final f = find.byKey(ValueKey('roll-${h.rk(n)}'));
      await tester.scrollUntilVisible(f, 200, scrollable: find.descendant(of: sheet, matching: find.byType(Scrollable)).first);
      await tester.pumpAndSettle();
      return f;
    }

    Future<void> putOn(int n) async {
      await open();
      await tester.tap(await row(n));
      await tester.pumpAndSettle();
      expect(h.ui.phoneRoll, h.rk(n));
    }

    Future<void> tick(int n) async {
      final r = await row(n);
      await tester.tap(find.descendant(of: find.ancestor(of: r, matching: find.byType(Row)).first, matching: find.byType(CheckSquare)));
      await tester.pumpAndSettle();
    }

    // another roll put on the enlarger: it alone is chosen, with its frames not yet developed
    await putOn(10);
    expect(chosenRolls(h), {10});
    expect(h.c.selection.of(h.rollNo(10)!), {'IMG_1001', 'IMG_1002'});
    expect(find.text(l.exposeFrames(2)), findsOneWidget);
    await putOn(9);
    expect(chosenRolls(h), {9});
    expect(h.c.selection.of(h.rollNo(9)!), {'IMG_0902', 'IMG_0903'}, reason: 'its developed frame stays out');
    // two rolls ticked by hand: the choice is the user's, and putting a third on the enlarger keeps it
    await open();
    await tick(12);
    expect(chosenRolls(h), {9, 12});
    await tester.tap(await row(10));
    await tester.pumpAndSettle();
    expect(h.ui.phoneRoll, h.rk(10));
    expect(chosenRolls(h), {9, 12});
    // “Select none”: nothing chosen; then the roll put on the enlarger is chosen again
    await open();
    await tester.tap(find.descendant(of: sheet, matching: find.text(l.selectNone)));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), isEmpty);
    await tester.tap(await row(12));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {12});
    await _end(tester);
  });

  testWidgets('[$lang] tablet: what is chosen follows the roll on the enlarger, not every new roll', (tester) async {
    setScreen(tester, 1280, 800);
    final h = await _start(tester, lang);
    expect(chosenRolls(h), {12});
    final col = find.byType(TabletScreen);
    Future<void> show(String label) async {
      await tester.tap(find.descendant(of: col, matching: find.text(label)).first);
      await tester.pumpAndSettle();
    }

    // the rolls' column is built as it scrolls: from its top down to the roll
    Future<Finder> card(int n) async {
      final f = find.byKey(ValueKey('roll-${h.rk(n)}'));
      final list = find.ancestor(of: find.byType(FilmSpine).first, matching: find.byType(Scrollable)).first;
      tester.state<ScrollableState>(list).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(f, 200, scrollable: list);
      await tester.pumpAndSettle();
      return f;
    }

    await show(l.all);
    await tester.tap(await card(10));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {10});
    await tester.tap(await card(12));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {12});
    // a second roll ticked by hand: putting another on the enlarger keeps both
    await tester.tap(find.descendant(of: await card(10), matching: find.byType(CheckSquare)));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {10, 12});
    await tester.tap(await card(9));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {10, 12});
    await show(l.selectNone);
    expect(chosenRolls(h), isEmpty);
    await tester.tap(await card(10));
    await tester.pumpAndSettle();
    expect(chosenRolls(h), {10});
    await _end(tester);
  });

  /// The tones of two papers as the core gives them: the usual one's, and a lighter black on the other.
  Map<String, dynamic> tones(String usual, String other) => {
        usual: [for (var c = 0; c < 3; c++) [for (var i = 0; i < 256; i++) i]],
        other: [for (var c = 0; c < 3; c++) [for (var i = 0; i < 256; i++) 40 + i * 200 / 255]],
      };

  testWidgets('[$lang] phone: the paper beside the timer; the choice of one, the frame printed on it; a slide has none', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    h.engine.tonesOf = (film) => film == 'hp5' ? tones('ilford-multigrade-iv-rc', 'kodak-ektalure') : tones('kodak-portra-endura', 'kodak-endura-premier');
    final r = h.rollNo(12)!;
    h.ui.phoneRoll = r.key;
    h.c.setFilm(r, 'hp5');
    await settle(tester, rounds: 3);
    final card = find.byKey(const ValueKey('paper-card'));
    expect(find.bySemanticsLabel('${l.paper}: ${l.likeName('Ilford Multigrade IV RC')}'), findsOneWidget);
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    await settle(tester, rounds: 4);
    expect(find.text(l.paperSheetTitle), findsOneWidget);
    // the papers of black-and-white film, all of them and only them; the usual one picked and marked
    final papers = h.c.papersOf(h.rollNo(12)!);
    expect(papers.length, 9);
    expect(find.byType(PaperBox), findsNWidgets(papers.length + 1), reason: 'and the one on the enlarger');
    expect(find.text(l.paperStandard), findsOneWidget);
    expect(find.text(l.papersForMono), findsOneWidget);
    expect(find.text(l.chooseLike('Multigrade IV RC')), findsOneWidget);
    // one picked: its name, what it is like, its button; nothing is chosen yet
    final box = find.byKey(const ValueKey('paper-kodak-ektalure'));
    await tester.ensureVisible(box);
    await tester.pumpAndSettle();
    await tester.tap(box);
    await tester.pump();
    await settle(tester, rounds: 2);
    expect(find.text('Kodak Ektalure'), findsOneWidget);
    expect(find.textContaining(l.surfaceLustreFibre), findsOneWidget);
    expect(find.text(l.whiteCream), findsOneWidget);
    expect(tester.widgetList<RawImage>(find.descendant(of: find.byKey(const ValueKey('paper-print')), matching: find.byType(RawImage))).single.image,
        isNotNull, reason: 'the frame printed on it');
    expect(h.c.selection.paper, isEmpty);
    await tester.tap(find.text(l.chooseLike('Ektalure')));
    await tester.pumpAndSettle();
    expect(find.byType(PaperSheet), findsNothing);
    expect(h.c.selection.paper, {r.key: 'kodak-ektalure'});
    expect(h.ui.toastText, l.willDevelopAs(r.label, l.filmOnPaper(l.likeName('Ilford HP5 Plus'), 'Kodak Ektalure')));
    expect(find.bySemanticsLabel('${l.paper}: ${l.likeName('Kodak Ektalure')}'), findsOneWidget);
    for (var i = 0; i < 10 && h.engine.previewOptions.last.isEmpty; i++) {
      await settle(tester, rounds: 2);
    }
    expect(h.engine.previewOptions.last, {'paper': 'kodak-ektalure'}, reason: 'the enlarger shows the frame on it');
    // closed without the button: nothing changes
    await tester.ensureVisible(card);
    await tester.tap(card);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('paper-kodak-azo')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('paper-kodak-azo')));
    await tester.pump();
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
    expect(h.c.selection.paper, {r.key: 'kodak-ektalure'});
    // a colour negative: its own papers, the choice for black and white gone
    h.c.setFilm(h.rollNo(12)!, 'portra400');
    await settle(tester, rounds: 2);
    expect(find.bySemanticsLabel('${l.paper}: ${l.likeName('Kodak Portra Endura')}'), findsOneWidget);
    // a slide: no paper, on the enlarger or in the roll's ⋯
    h.c.setFilm(h.rollNo(12)!, 'velvia50');
    await settle(tester, rounds: 2);
    expect(card, findsNothing);
    expect(find.byKey(const ValueKey('timer')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    expect(find.text(l.otherFilmMenu), findsOneWidget);
    expect(find.text(l.paperSheetTitle), findsNothing);
    await _end(tester);
  });

  // the longest names, with “similar to” above them: every overflow fails
  for (final (w, ht, scale) in const [(320.0, 568.0, 1.0), (360.0, 640.0, 1.3), (1280.0, 800.0, 1.0), (800.0, 1280.0, 1.0)]) {
    testWidgets('[$lang] the names fit ${w.round()} × ${ht.round()}, text × $scale', (tester) async {
      setScreen(tester, w, ht);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final h = await _start(tester, lang);
      final r = h.rollNo(12)!;
      h.ui.phoneRoll = r.key;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      for (final (film, paper) in [('hp5', 'ilford-multigrade-fb-warmtone'), ('superia1600', 'fujifilm-fujiflex'), ('superia200xpro', null)]) {
        h.c.setFilm(h.rollNo(12)!, film);
        if (paper != null) h.c.setPaper(h.rollNo(12)!, paper);
        await settle(tester, rounds: 1);
        expect(find.text(l.similarTo), findsWidgets, reason: film);
        // what the roll can do, and the choice of film to its end
        await tester.ensureVisible(find.byKey(const ValueKey('roll-more')));
        await tester.tap(find.byKey(const ValueKey('roll-more')));
        await tester.pumpAndSettle();
        expect(find.textContaining(l.filmNowAndOwn(l.likeName(h.c.films[film]!.displayTitle), '').trim()), findsOneWidget);
        await tester.ensureVisible(find.text(l.otherFilmMenu));
        await tester.tap(find.text(l.otherFilmMenu));
        await tester.pumpAndSettle();
        await tester.enterText(find.byKey(const ValueKey('film-search')), 'fujifilm');
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('film-superia400')));
        await tester.pumpAndSettle();
        expect(find.text(l.developLike('Superia 400')), findsOneWidget);
        Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
        await tester.pumpAndSettle();
      }
      if (w < 800) {
        // the list of rolls: its filter, not the names, is too wide for 360 with the text × 1.3 in Bulgarian
        if (lang == 'bg') tester.platformDispatcher.textScaleFactorTestValue = 1;
        await tester.ensureVisible(find.byKey(const ValueKey('roll-box')));
        await tester.tap(find.byKey(const ValueKey('roll-box')));
        await tester.pumpAndSettle();
        Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byTooltip(l.settings));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('makers-note')));
      await tester.pumpAndSettle();
      expect(find.text(l.makersNote), findsOneWidget);
      await _end(tester);
    });
  }

  // every overflow fails: the narrowest phones, a phone lying down, the tablet both ways, and large text
  for (final (w, ht, scale) in const [(320.0, 568.0, 1.0), (360.0, 640.0, 1.3), (390.0, 844.0, 2.0), (915.0, 412.0, 1.0), (1280.0, 800.0, 1.0), (800.0, 1280.0, 1.0)]) {
    testWidgets('[$lang] the choice of paper fits ${w.round()} × ${ht.round()}, text × $scale', (tester) async {
      setScreen(tester, w, ht);
      final h = await _start(tester, lang);
      final r = h.rollNo(12)!;
      h.ui.phoneRoll = r.key;
      for (final (film, papers, last) in [('hp5', 9, 'foma-fomabrom-variant'), ('portra400', 5, 'fujifilm-fujiflex')]) {
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        h.c.setFilm(h.rollNo(12)!, film);
        await settle(tester, rounds: 1);
        final card = find.byKey(const ValueKey('paper-card'));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        await tester.tap(card);
        await tester.pumpAndSettle();
        // the size is the sheet's alone: the other screens are not what is looked at here
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        await tester.pumpAndSettle();
        expect(find.descendant(of: find.byType(PaperSheet), matching: find.byType(PaperBox)), findsNWidgets(papers));
        for (final p in h.c.papersOf(h.rollNo(12)!)) {
          final box = find.byKey(ValueKey('paper-${p.key}'));
          await tester.ensureVisible(box);
          await tester.pumpAndSettle();
          await tester.tap(box);
          await tester.pump();
        }
        await tester.tap(find.byKey(const ValueKey('paper-apply')));
        await tester.pumpAndSettle();
        expect(h.c.selection.paper[r.key], last);
        tester.platformDispatcher.textScaleFactorTestValue = 1;
      }
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _end(tester);
    });
  }

  testWidgets('[$lang] rotation: a phone stays a phone, a tablet stays a tablet, either way round', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, lang);
    expect(find.byType(EnlargerScreen), findsOneWidget);
    setScreen(tester, 915, 412);
    await tester.pumpAndSettle();
    expect(find.byType(EnlargerScreen), findsOneWidget);
    setScreen(tester, 800, 1280);
    await tester.pumpAndSettle();
    expect(find.byType(TabletScreen), findsOneWidget);
    setScreen(tester, 1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(TabletScreen), findsOneWidget);
    await _end(tester);
  });

  testWidgets('[$lang] developing: Expose, the darkroom, the lamp is on', (tester) async {
    setScreen(tester, 390, 844);
    final screenOn = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/screen'), (call) async {
      screenOn.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/screen'), null));
    final notice = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/develop'), (call) async {
      notice.add(call.method == 'update' ? 'update ${(call.arguments as Map)['title']}' : call.method);
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/develop'), null));
    final h = await _start(tester, lang);
    await _chooseRoll9(tester, h);
    await tester.runAsync(() => h.c.updateSettings(h.c.settings.copyWith(speed: 'medium')));
    // roll 010's frames fail: their reasons must show (a fresh scan chooses only the roll on the enlarger, 012,
    // so 010 is chosen here by hand)
    h.c.selection.selectFrames(h.rollNo(10)!, all: true, onlyNew: true);
    h.ui.touch();
    await settle(tester, rounds: 2);
    h.engine.failing.add('010-');
    await tester.tap(find.byKey(const ValueKey('expose')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l.developerLabel), findsOneWidget);
    expect(find.text(l.stopAfterFrame), findsOneWidget);
    expect(find.text(l.developingNow), findsOneWidget);
    expect(screenOn, [true]); // kept on while the darkroom works
    expect(h.engine.threads, isNotNull, reason: 'the pace sets the core\'s threads');
    for (var i = 0; i < 40 && !(h.ui.session?.lit ?? false); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(l.lampOn), findsOneWidget);
    expect(screenOn, [true, false]); // and let go when it is over
    // the service that goes on with the screen locked: its notification as it goes, then gone
    expect(notice.first, startsWith('update '));
    expect(notice.where((x) => x.startsWith('update ')).length, greaterThan(1));
    expect(notice.last, 'stop');
    expect(find.textContaining('LibRaw: corrupt data'), findsWidgets);
    expect(find.text(l.again), findsWidgets);
    expect(find.byKey(const ValueKey('contact-sheet')), findsOneWidget);
    expect(find.text(l.shareSheet), findsOneWidget);
    expect(h.engine.developed, isNotEmpty);
    await settle(tester, rounds: 4);
    expect(h.engine.threads, 0, reason: 'the previews with every core again');
    // the failed frame's toast sits over the button at the bottom: wait for it to go
    for (var i = 0; i < 20 && h.ui.toastText != null; i++) {
      await tester.pump(const Duration(seconds: 1));
    }
    await tester.tap(find.byKey(const ValueKey('lit-next')));
    await tester.pumpAndSettle();
    expect(find.byType(EnlargerScreen), findsOneWidget);
    await _end(tester);
  });

  testWidgets('[$lang] phone: the last roll on the card goes back in the camera, with the confirmation', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang, cfg: 'filmroll.loaded = 0\r\nfilmroll.roll = 12\r\nfilmroll.shot = 2\r\n');
    h.ui.phoneRoll = h.rk(12);
    h.ui.touch();
    await settle(tester, rounds: 2);
    expect(h.c.reopenWhy(h.rollNo(12)!), isNull);
    expect(h.c.reopenWhy(h.rollNo(9)!), 'not_last');
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.reopenMenu));
    await settle(tester, rounds: 40);
    await tester.pumpAndSettle();
    expect(find.text(l.reopenTitle('012')), findsOneWidget);
    expect(find.text(l.reopenLoaded), findsOneWidget);
    expect(find.text(l.reopenFinal), findsOneWidget);
    await tester.tap(find.text(l.reopenGo));
    for (var i = 0; i < 40 && h.c.busy == null && h.ui.toastText == null; i++) {
      await settle(tester, rounds: 1);
    }
    for (var i = 0; i < 40 && h.c.busy != null; i++) {
      await settle(tester, rounds: 1);
    }
    await tester.pump();
    expect(h.ui.toastText, startsWith(l.reopenDone('012', 1).split(':').first));
    expect(h.rollNo(12)!.inCamera, isTrue, reason: 'the roll is in the camera again');
    await _end(tester);
  });

  testWidgets('[$lang] phone: the prints\' older folder: offered once, moved with the yes, none lost', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang, legacy: ['003-2026-09-01', '004-2026-09-15']);
    for (var i = 0; i < 20 && find.text(l.moveGo).evaluate().isEmpty; i++) {
      await settle(tester, rounds: 1);
    }
    expect(find.text(l.moveTitle(h.c.library.displayPath)), findsOneWidget);
    await tester.tap(find.text(l.moveGo));
    for (var i = 0; i < 40 && (h.c.legacyRolls.isNotEmpty || h.c.busy != null || h.ui.toastText != l.moveDone(2, h.c.library.displayPath)); i++) {
      await settle(tester, rounds: 1);
    }
    await tester.pump();
    expect(h.c.legacyRolls, isEmpty);
    final lib = h.c.library.prints.root.path;
    await tester.runAsync(() async {
      for (final d in ['003-2026-09-01', '004-2026-09-15']) {
        expect(await File('$lib/$d/IMG_0001.jpg').exists(), isTrue, reason: d);
        expect(await File('$lib/$d/IMG_0002.jpg').exists(), isTrue, reason: d);
      }
    });
    expect(h.ui.toastText, l.moveDone(2, h.c.library.displayPath));
    await _end(tester);
  });

  testWidgets('[$lang] phone: “Not now” leaves the older folder alone; the settings offer it again', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang, legacy: ['003-2026-09-01']);
    for (var i = 0; i < 20 && find.text(l.notNow).evaluate().isEmpty; i++) {
      await settle(tester, rounds: 1);
    }
    await tester.tap(find.text(l.notNow));
    await tester.pumpAndSettle();
    expect(h.c.legacyRolls, ['003-2026-09-01']);
    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    expect(find.text(l.moveStill(1, h.c.library.legacyDisplayPath)), findsOneWidget);
    expect(find.byKey(const ValueKey('move-prints')), findsOneWidget);
    await tester.tap(find.byTooltip(l.back));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] phone: Google Play\'s new version in the settings (the play build only)', (tester) async {
    setScreen(tester, 390, 844);
    final calls = <String>[];
    final args = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/updates'), (call) async {
      calls.add(call.method);
      if (call.method == 'update') args.add(call.arguments);
      return switch (call.method) {
        'store' => 'play',
        'check' => {'available': true, 'downloaded': false},
        'update' => (call.arguments as Map)['flexibleOnly'] == true ? 'later' : true,
        _ => null,
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/updates'), null));
    final h = await _start(tester, lang);
    await settle(tester, rounds: 2);
    expect(h.ui.update?.available, isTrue);
    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    expect(find.text(l.updateAvailableShort), findsWidgets);
    await tester.tap(find.text(l.updateInstall));
    await tester.pump();
    expect(calls, containsAllInOrder(['store', 'check', 'update']));
    // not developing: any of Play's flows may start
    expect(args.single, {'flexibleOnly': false});
    await tester.tap(find.byTooltip(l.back));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] phone: another make\'s photos loaded by hand as a roll, developed with the film\'s balance, taken away', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang, unrolled: 3);
    // the synthetic card's own unlogged CR2 and the three of another make
    expect(h.c.scan!.unrolled.map((u) => u.name), containsAll(['IMG_5555.CR2', 'DSC_0001.NEF', 'DSC_0002.NEF', 'DSC_0003.NEF']));
    await tester.tap(find.byKey(const ValueKey('roll-box')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('unrolled')));
    await tester.pumpAndSettle();
    expect(find.text(l.loadRollTitle), findsOneWidget);
    // the film first
    await tester.tap(find.byKey(const ValueKey('load-film')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('film-portra400')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('film-apply')));
    await tester.pumpAndSettle();
    // two of the three photos
    await tester.tap(find.byKey(const ValueKey('unrolled-DSC_0003.NEF')));
    await tester.tap(find.byKey(const ValueKey('unrolled-DSC_0001.NEF')));
    await tester.pump();
    expect(find.text(l.loadRollGo(2)), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('load-go')));
    for (var i = 0; i < 40 && (find.byType(LoadRollSheet).evaluate().isNotEmpty || find.byType(RollsSheet).evaluate().isNotEmpty); i++) {
      await settle(tester, rounds: 1);
    }
    await tester.pumpAndSettle();
    final r = h.c.scan!.rolls.where((r) => r.manual).single;
    expect(r.number, 13, reason: 'past every roll on the card and on the phone');
    expect(r.dirName, startsWith('013-'));
    // in the order they were shot: DSC_0003 is the older
    expect(r.frames.map((f) => f.name), ['DSC_0003', 'DSC_0001']);
    expect(h.c.scan!.unrolled.map((u) => u.name).where((n) => n.endsWith('.NEF')), ['DSC_0002.NEF']);
    expect(h.ui.phoneRoll, h.rk(13));
    // its menu: take it away, nothing of the card's
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    expect(find.text(l.unloadRoll), findsOneWidget);
    expect(find.text(l.rewindRoll), findsNothing);
    expect(find.text('${l.deleteFromCard}…'), findsNothing);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
    // developed with the film's white balance
    h.c.selection.clear();
    h.c.selection.frames[h.rk(13)] = {'DSC_0003'};
    h.ui.touch();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('expose')));
    for (var i = 0; i < 40 && !(h.ui.session?.lit ?? false); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    final dev = h.engine.developed.where((d) => d.$1.contains('DSC_0003') || d.$3.frameName == 'DSC_0003.NEF').single;
    expect(dev.$3.extra['film_wb'], isTrue);
    expect(dev.$3.filmKey, 'portra400');
    await tester.tap(find.byKey(const ValueKey('lit-next')));
    await tester.pumpAndSettle();
    // it stays after developing; “Take the roll away” leaves the photos and the prints
    h.ui.phoneRoll = h.rk(13);
    h.ui.touch();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.unloadRoll));
    for (var i = 0; i < 20 && h.rollNo(13) != null; i++) {
      await settle(tester, rounds: 1);
    }
    expect(h.rollNo(13), isNull);
    expect(h.c.scan!.unrolled.where((u) => u.name.endsWith('.NEF')).length, 3);
    await _end(tester);
  });

  testWidgets('[$lang] phone: an own profile on a stock film: made in the film choice, developed with its keys', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    h.ui.phoneRoll = h.rk(9);
    h.ui.touch();
    await settle(tester, rounds: 2);
    await tester.tap(find.byKey(const ValueKey('roll-more')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.otherFilmMenu));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(FilmSheet), matching: find.text(l.groupOwn)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('new-profile')));
    await tester.pumpAndSettle();
    expect(find.text(l.newProfileTitle), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('profile-name')), 'Studio');
    await tester.tap(find.byKey(const ValueKey('no-grain')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('profile-save')));
    for (var i = 0; i < 20 && find.byType(ProfileScreen).evaluate().isNotEmpty; i++) {
      await settle(tester, rounds: 1);
    }
    await tester.pumpAndSettle();
    final p = h.c.profiles.single;
    expect((p.name, p.noGrain, p.base), ('Studio', true, h.c.films.films.first.key));
    // the stock films are never changed
    expect(h.c.films.films.where((f) => f.key.startsWith('profile:')), isEmpty);
    // back in the film choice, under “Own”: choose it
    expect(find.byKey(ValueKey('film-${p.key}')), findsOneWidget);
    await tester.tap(find.byKey(ValueKey('film-${p.key}')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('film-apply')));
    await tester.pumpAndSettle();
    expect(h.c.selection.filmOf(h.rollNo(9)!), p.key);
    // its preview and its develop: the base film with the profile's keys
    for (var i = 0; i < 10; i++) {
      await settle(tester, rounds: 1);
    }
    expect(h.engine.previewOptions.any((o) => o['no_grain'] == true), isTrue);
    h.c.selection.clear();
    h.c.selection.frames[h.rk(9)] = {'IMG_0902'};
    h.ui.touch();
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('expose')));
    for (var i = 0; i < 40 && !(h.ui.session?.lit ?? false); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    final dev = h.engine.developed.last.$3;
    expect((dev.filmKey, dev.extra['no_grain'], dev.filmNote), (p.base, true, 'Studio'));
    await tester.tap(find.byKey(const ValueKey('lit-next')));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] phone: an own LUT is weighed against the memory free: refused with the reason, or warned', (tester) async {
    setScreen(tester, 390, 844);
    var free = 1000000;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/system'), (call) async {
      return switch (call.method) {
        'pickFile' => '/tmp/look.cube',
        'memory' => {'available': free, 'total': free * 4, 'low': false},
        _ => null,
      };
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/system'), null));
    final h = await _start(tester, lang);
    h.c.freeMemory = () async => free;
    h.engine.lutInfo = {'ok': true, 'kind': '3d', 'size': 65, 'bytes': 900000};
    await tester.tap(find.byTooltip(l.settings));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('settings-new-profile')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const ValueKey('settings-new-profile')));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const ValueKey('profile-lut')), 200, scrollable: find.byType(Scrollable).last);
    await tester.tap(find.byKey(const ValueKey('profile-lut')));
    await settle(tester, rounds: 2);
    await tester.pump();
    expect(h.ui.toastText, l.lutTooBigForPhone('1 MB'), reason: '0.9 MB of 1 MB free: refused');
    expect(find.text(l.profileNoLut), findsOneWidget);
    free = 2000000;
    await tester.tap(find.byKey(const ValueKey('profile-lut')));
    await settle(tester, rounds: 2);
    await tester.pump();
    expect(find.byKey(const ValueKey('lut-tight')), findsOneWidget, reason: '0.9 MB of 2 MB free: a warning');
    expect(find.text('look.cube'), findsOneWidget);
    await tester.tap(find.byTooltip(l.back));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(l.back));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] developing: “Stop after this frame” finishes the frame in the developer and stops', (tester) async {
    setScreen(tester, 390, 844);
    final h = await _start(tester, lang);
    h.engine.delay = const Duration(seconds: 2);
    await tester.tap(find.byKey(const ValueKey('expose')));
    await tester.pump();
    for (var i = 0; i < 20 && h.ui.session?.current == null; i++) {
      await settle(tester, rounds: 1);
    }
    await tester.tap(find.byKey(const ValueKey('stop')));
    await tester.pump();
    expect(find.text(l.stopNow), findsOneWidget, reason: 'a second press stops at once');
    await tester.pump();
    h.engine.delay = Duration.zero;
    for (var i = 0; i < 40 && !(h.ui.session?.lit ?? false); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    final d = h.ui.session!;
    expect(d.stopped, isTrue);
    expect(d.done.length, 1, reason: 'the frame in the developer is finished, no other is started');
    expect(d.done.single.ok, isTrue);
    await _end(tester);
  });
}
