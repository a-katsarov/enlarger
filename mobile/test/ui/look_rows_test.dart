// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The three rows under the frame on the enlarger (lib/ui/phone/look_rows.dart), on the phone and on the tablet both ways
// round, in both languages: the filter, the film and the paper in the order of the darkroom; the switch; the lists under
// their rows, which leave the frame in sight; what a tap chooses and for whom; and that no filter is anywhere else.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/look.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/media/thumb.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';
import 'package:mfilm_enlarger/ui/phone/film_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/look_rows.dart';
import 'package:mfilm_enlarger/ui/phone/rolls_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/sheet.dart';
import 'package:mfilm_enlarger/ui/widgets/filter_box.dart';
import 'package:mfilm_enlarger/ui/widgets/paper_box.dart';

import 'harness.dart';

final _list = find.byKey(const ValueKey('look-list'));
Finder _row(String part) => find.byKey(ValueKey('look-$part'));
Finder _filter(String key) => find.byKey(ValueKey('filter-$key'));
Finder _paper(String key) => find.byKey(ValueKey('paper-$key'));

void main() {
  setUpAll(loadAppFonts);
  // low phones: with a list down the frame is still seen
  for (final (w, ht) in const [(320.0, 568.0), (360.0, 640.0), (915.0, 412.0)]) {
    testWidgets('a phone of ${w.round()} × ${ht.round()}: most of the frame in sight above either list', (tester) async {
      late Harness h;
      setScreen(tester, w, ht);
      await tester.runAsync(() async => h = await Harness.create(settings: const EnlargerSettings(language: 'bg'), unrolled: 8));
      addTearDown(() => tester.runAsync(h.dispose));
      await tester.pumpWidget(app(h));
      await settle(tester, rounds: 2);
      await loadedRoll(tester, h);
      for (final part in ['filter', 'paper']) {
        await tester.ensureVisible(_row(part));
        await tester.pumpAndSettle();
        await tester.tap(_row(part));
        await tester.pumpAndSettle();
        final page = tester.getRect(find.byWidgetPredicate((w) => w.key == const PageStorageKey('enlarger')));
        final seen = tester.getRect(find.byKey(const ValueKey('enlarger-frame'))).intersect(page), list = tester.getRect(_list);
        expect(seen.height, greaterThan(100), reason: part);
        expect(list.bottom, lessThanOrEqualTo(page.bottom));
        expect(list.height, greaterThanOrEqualTo(120));
        await tester.tap(_row(part));
        await tester.pumpAndSettle();
        expect(_row('film'), findsOneWidget);
      }
      await tester.pump(const Duration(seconds: 61));
    });
  }
  for (final (what, w, h) in const [('phone', 390.0, 844.0), ('tablet', 1280.0, 800.0), ('tablet upright', 800.0, 1280.0)]) {
    for (final lang in ['en', 'bg']) {
      _tests('[$lang, $what]', lang, w, h);
    }
  }
}

void _tests(String at, String lang, double width, double height) {
  final l = lookupAppLocalizations(Locale(lang));
  final phone = width < 600;

  Future<(Harness, Roll)> start(WidgetTester tester, {String film = 'hp5'}) async {
    late Harness h;
    setScreen(tester, width, height);
    await tester.runAsync(() async => h = await Harness.create(settings: EnlargerSettings(language: lang), unrolled: 8));
    addTearDown(() => tester.runAsync(h.dispose));
    await tester.pumpWidget(app(h));
    await settle(tester, rounds: 2);
    return (h, await loadedRoll(tester, h, film: film));
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.ensureVisible(f);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(f);
    // the list is laid out, given its room, and the page goes to it
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  /// A tap where [f] is now: nothing is scrolled to it first.
  Future<void> tapHere(WidgetTester tester, Finder f) async {
    await tester.tap(f);
    // the list is laid out, given its room, and the page goes to it
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
  }

  Future<void> end(WidgetTester tester) async => tester.pump(const Duration(seconds: 61));

  Rect photo(WidgetTester tester) => tester.getRect(find.byKey(const ValueKey('enlarger-frame')));
  String? shown(WidgetTester tester) =>
      tester.widget<PreviewThumb>(find.descendant(of: find.byType(EnlargerFrame), matching: find.byType(PreviewThumb))).filter;

  testWidgets('$at the filter, the film, the paper; the list under its row with the frame in sight; a tap chooses for the whole roll', (tester) async {
    final (h, r) = await start(tester);
    final tops = [for (final k in ['mode-roll', 'scope', 'filter', 'film', 'paper']) tester.getTopLeft(_row(k)).dy];
    expect(tops, [...tops]..sort());
    expect(find.text(l.lookAll(8)), findsOneWidget);
    expect(find.text(l.filterNone), findsOneWidget);
    expect(find.text('Multigrade IV RC'), findsOneWidget);
    expect(find.bySemanticsLabel('${l.loadRollFilm}: ${l.likeName('Ilford HP5 Plus')}'), findsOneWidget);
    expect(find.bySemanticsLabel('${l.paper}: ${l.likeName('Ilford Multigrade IV RC')}'), findsOneWidget);

    await tap(tester, _row('filter'));
    await settle(tester, rounds: 8);
    expect(find.descendant(of: _list, matching: find.byType(FilterBox)), findsNWidgets(9));
    expect(find.byType(SheetHandle), findsNothing, reason: 'no window opens');
    // the frame in sight, the list beside it or under it, and down to the edge of what scrolls
    final list = tester.getRect(_list), pic = photo(tester);
    expect(list.top >= pic.bottom || list.left >= pic.right, isTrue);
    expect(tester.getRect(find.byKey(const ValueKey('expose'))).top, greaterThan(list.bottom));
    expect(pic.top, greaterThanOrEqualTo(0));
    expect(find.byKey(const ValueKey('enlarger-frame')).hitTestable(), findsOneWidget);
    // everything a finger is for is wide enough for one
    for (final f in [_row('mode-roll'), _row('mode-frame'), _row('filter'), _row('film'), _row('paper'), _filter('none'), _filter('8'), _filter('collodion')]) {
      expect(tester.getSize(f).height, greaterThanOrEqualTo(44), reason: '$f');
    }
    // each window shows the frame through its own filter
    for (var i = 0; i < 20 && {for (final o in h.engine.previewOptions) o['filter']}.length < 9; i++) {
      await settle(tester, rounds: 1);
    }
    expect({for (final o in h.engine.previewOptions) o['filter']}, {null, '8', '15', '21', '25', '11', '58', '47', 'collodion'});

    await tap(tester, _filter('25'));
    expect(_list, findsNothing, reason: 'chosen for all, and the list goes');
    expect((h.c.selection.look(r).roll.filter, shown(tester)), ('25', '25'));
    expect(find.text(filterTitle(l, h.c.lookOf(r).filter)), findsOneWidget);
    expect(find.bySemanticsLabel('${l.lookAll(8)}: ${l.filterNamed(l.filterRed)}, ${l.likeName('Ilford Multigrade IV RC')}'), findsOneWidget);
    expect(find.text(l.exposeFrames(h.c.selection.chosen(h.c.scan!.rolls).todo)), findsOneWidget);

    // the paper: the same list; on one column, a few words on the one in use
    await tap(tester, _row('paper'));
    await settle(tester, rounds: 4);
    expect(find.descendant(of: _list, matching: find.byType(PaperBox)), findsNWidgets(9));
    expect(find.text(l.saysMultigradeIvRc), width > 1000 ? findsOneWidget : findsNothing);
    await tap(tester, _paper('kodak-ektalure'));
    expect((h.c.lookOf(r).paper?.key, _list.evaluate().length), ('kodak-ektalure', 0));
    await end(tester);
  });

  testWidgets('$at frame by frame the list stays: five frames in ten taps; back to the whole roll nothing is lost; for all, and undone', (tester) async {
    final (h, r) = await start(tester);
    String? filter(int i) => h.c.lookOf(r, r.frames[i - 1].name).filter?.key;
    String? paper(int i) => h.c.lookOf(r, r.frames[i - 1].name).paper?.key;
    Finder frame(int i) => find.byKey(ValueKey('frame-${r.key}-${r.frames[i - 1].name}'));
    h.c.setFilter(r, '25');
    await tap(tester, _row('mode-frame'));
    expect(find.text(l.lookOnlyFrame('1')), findsOneWidget);
    expect(find.text(l.lookFilmForRoll), findsOneWidget, reason: 'the film is the whole roll\'s');
    expect(find.text(l.lookApply), findsOneWidget);

    await tap(tester, _row('filter'));
    await tapHere(tester, _filter('15'));
    expect((filter(1), filter(2), _list.evaluate().length), ('15', '25', 1));
    var taps = 2;
    for (var i = 2; i <= 5; i++) {
      // the next frame, by a swipe or in the strip
      if (phone) {
        await tester.fling(find.byKey(const ValueKey('enlarger-frame')), const Offset(-200, 0), 900);
        await tester.pump(const Duration(milliseconds: 300));
      } else {
        await tapHere(tester, frame(i));
      }
      expect(_list, findsOneWidget, reason: 'the list follows the frames');
      expect(find.text(l.lookOnlyFrame('$i')), findsOneWidget);
      await tapHere(tester, _filter('15'));
      taps += 2;
    }
    expect((taps, [for (var i = 1; i <= 6; i++) filter(i)].join(' ')), (10, '15 15 15 15 15 25'));
    // the frame read aloud says its own; the picture on the enlarger is through it
    expect(shown(tester), '15');
    expect(tester.getSemantics(frame(5)).label, contains(l.filterNamed(l.filterDeepYellow)));

    // the paper of one frame, from the list beside it
    await tap(tester, _row('paper'));
    expect(find.descendant(of: _list, matching: find.byType(PaperBox)), findsNWidgets(9));
    await tap(tester, _paper('kodak-azo'));
    await tap(tester, _row('paper'));
    expect((paper(5), paper(4), _list.evaluate().length), ('kodak-azo', null, 0));

    await tap(tester, _row('mode-roll'));
    expect([filter(1), filter(5), paper(5)], ['25', '25', null]);
    expect(find.text(l.lookKept(5)), findsOneWidget);
    await tap(tester, _row('mode-frame'));
    expect([filter(1), filter(6), paper(5)], ['15', '25', 'kodak-azo']);
    expect(find.byKey(const ValueKey('look-kept')), findsNothing);

    // the frame on the enlarger (the fifth) for all of them, and back
    expect(tester.getSize(find.descendant(of: _row('apply'), matching: find.byType(InkWell))).height, greaterThanOrEqualTo(44));
    await tap(tester, find.text(l.lookApply));
    expect([filter(8), paper(1), h.c.manualRoll(r.number)!.frameTags], ['15', 'kodak-azo', isEmpty]);
    expect(find.text(l.lookApplied(8)), findsOneWidget);
    await tap(tester, find.text(l.undo));
    expect([filter(8), filter(1), paper(1), paper(5)], ['25', '15', null, 'kodak-azo']);
    await end(tester);
  });

  testWidgets('$at a tap elsewhere or “back” puts the list away, a finger that scrolls does not', (tester) async {
    final (h, _) = await start(tester);
    await tap(tester, _row('filter'));
    // a finger down there that moves on
    final g = await tester.startGesture(tester.getCenter(find.byKey(const ValueKey('expose'))));
    await g.moveBy(const Offset(0, -40));
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(_list, findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect((_list.evaluate().length, h.c.scan == null), (0, false));
    await tap(tester, _row('filter'));
    expect(_list, findsOneWidget);
    await tapHere(tester, find.byKey(const ValueKey('source-button')));
    await tester.pumpAndSettle();
    expect(_list, findsNothing);
    Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
    await tester.pumpAndSettle();
    // the film opens the choice of film
    await tap(tester, _row('film'));
    await tester.pumpAndSettle();
    expect(find.byType(FilmSheet), findsOneWidget);
    await end(tester);
  });

  testWidgets('$at a colour film has no filter, a slide only its film; what was chosen waits for black and white', (tester) async {
    final (h, r) = await start(tester);
    h.c.setLookMode(r, LookMode.frame);
    h.c.setFilter(r, '58', frame: r.frames.first.name);
    h.c.setFilm(r, 'portra400');
    await settle(tester, rounds: 2);
    expect([for (final k in ['mode-roll', 'filter', 'film', 'paper']) _row(k).evaluate().length], [1, 0, 1, 1]);
    expect(find.text(l.lookOnlyFramePaper('1')), findsOneWidget);
    expect(find.bySemanticsLabel('${l.paper}: ${l.likeName('Kodak Portra Endura')}'), findsOneWidget);
    await tap(tester, _row('paper'));
    expect(find.descendant(of: _list, matching: find.byType(PaperBox)), findsNWidgets(h.c.papersOf(r).length));
    // the filter of the first frame is no difference between them now
    final apply = tester.widget<InkWell>(find.descendant(of: _row('apply'), matching: find.byType(InkWell)));
    expect(apply.onTap, isNull);
    expect(find.textContaining(l.lookByFrameShort), findsNothing);
    h.c.setFilm(r, 'velvia50');
    await settle(tester, rounds: 2);
    expect([for (final k in ['mode-roll', 'scope', 'filter', 'film', 'paper']) _row(k).evaluate().length], [0, 0, 0, 1, 0]);
    expect(find.byKey(const ValueKey('timer')), findsOneWidget);
    h.c.setFilm(r, null);
    await settle(tester, rounds: 2);
    expect(find.text(filterTitle(l, h.c.lookOf(r, r.frames.first.name).filter)), findsOneWidget);
    expect(h.c.lookOf(r, r.frames.first.name).filter?.key, '58');
    await end(tester);
  });

  testWidgets('$at the frame stays on the enlarger when it has a print as it is chosen now', (tester) async {
    final (h, r) = await start(tester);
    final third = r.frames[2];
    h.c.setLookMode(r, LookMode.frame);
    h.c.setFilter(r, '25', frame: third.name);
    h.c.selection.selectFrames(r, all: true);
    await tester.runAsync(() async {
      await h.c.developChosen()!.done;
      for (var i = 0; i < 100 && h.c.busy != null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    expect(h.c.manualRoll(r.number)!.developedCount, 8);
    // it alone is to be developed now, and no frame was tapped: it is on the enlarger by itself
    h.c.setFilter(r, '8', frame: third.name);
    await settle(tester, rounds: 2);
    expect((h.ui.focus, find.text(l.lookOnlyFrame('3')).evaluate().length), (null, 1));
    await tap(tester, _row('filter'));
    await tapHere(tester, _filter('25'));
    expect(h.c.manualRoll(r.number)!.frames[2].developed, isTrue);
    expect(find.text(l.lookOnlyFrame('3')), findsOneWidget);
    expect(shown(tester), '25');
    await end(tester);
  });

  testWidgets('$at filters are nowhere else: the list of rolls says one word, the frames carry no sign', (tester) async {
    final (h, r) = await start(tester);
    final names = [for (final f in h.c.filtersOf(r)) ...[filterTitle(l, f), filterWords(l, f)]];
    h.c.setFilter(r, '25');
    h.c.setLookMode(r, LookMode.frame);
    h.c.setFilter(r, '8', frame: r.frames[1].name);
    await settle(tester, rounds: 2);
    if (phone) await tap(tester, find.byKey(const ValueKey('roll-box')));
    await tester.pumpAndSettle();
    expect(find.textContaining(l.lookByFrameShort), findsOneWidget);
    if (phone) {
      expect(find.descendant(of: find.byType(RollsSheet), matching: find.byWidgetPredicate((w) => w is Text && names.contains(w.data))), findsNothing);
      Navigator.of(tester.element(find.byType(SheetHandle).last)).pop();
      await tester.pumpAndSettle();
    }
    for (final part in [EnlargerFrames, EnlargerFrame]) {
      expect(find.descendant(of: find.byType(part), matching: find.byWidgetPredicate((w) => w is Text && names.contains(w.data))), findsNothing);
    }
    expect(find.byWidgetPredicate((w) => w is Text && names.contains(w.data)), findsOneWidget, reason: 'the row of the filter alone');
    expect(find.byType(LookRows), findsOneWidget);
    await end(tester);
  });
}
