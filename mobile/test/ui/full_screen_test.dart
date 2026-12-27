// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The frame on the enlarger, tapped, opens full screen on whichever paper (and as whichever film) it is shown: its
// print when there is one as it is shown, else the preview the enlarger shows.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/ui/media/thumb.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';
import 'package:mfilm_enlarger/ui/viewer/print_viewer.dart';

import 'harness.dart';

const name = 'IMG_1201';

void main() {
  setUpAll(loadAppFonts);

  late Harness h;
  Roll roll() => h.rollNo(12)!;
  Frame frame() => roll().frames.firstWhere((f) => f.name == name);

  /// A print of the frame in the folder of [tag], as developing it leaves one.
  Future<void> addPrint(WidgetTester tester, String tag) async {
    await tester.runAsync(() async {
      final f = File('${roll().dirPath}/${roll().dirName}-$tag/$name.jpg');
      await f.parent.create(recursive: true);
      await File('test/ui/fixtures/photo01.jpg').copy(f.path);
      await h.c.rescan();
    });
    await settle(tester, rounds: 3);
  }

  /// The app with [name] of roll 12 on the enlarger, as [film], printed before on that film's usual paper.
  Future<void> start(WidgetTester tester, String film) async {
    await tester.runAsync(() async => h = await Harness.create());
    addTearDown(() => tester.runAsync(h.dispose));
    await tester.pumpWidget(app(h));
    h.ui.phoneRoll = roll().key;
    h.ui.setFocus(roll().key, name);
    if (film != roll().film) h.c.setFilm(roll(), film);
    await addPrint(tester, film);
  }

  final viewer = find.byType(PrintViewer);
  Finder inViewer(Finder f) => find.descendant(of: viewer, matching: f);

  Future<void> tapFrame(WidgetTester tester) async {
    final f = find.byKey(const ValueKey('enlarger-frame'));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await settle(tester, rounds: 2);
  }

  /// The preview full screen is made (until then the frame's thumbnail stands there under a spinner).
  Future<void> previewMade(WidgetTester tester) async {
    // its picture is decoded a moment after the spinner goes
    bool ready() =>
        inViewer(find.byType(CircularProgressIndicator)).evaluate().isEmpty &&
        tester.widgetList<RawImage>(inViewer(find.byType(RawImage))).any((x) => x.image != null);
    for (var i = 0; i < 40 && !ready(); i++) {
      await settle(tester, rounds: 1);
    }
    expect(inViewer(find.byType(CircularProgressIndicator)), findsNothing);
    expect(tester.widget<RawImage>(inViewer(find.byType(RawImage))).image, isNotNull);
  }

  Future<void> close(WidgetTester tester) async {
    Navigator.of(tester.element(viewer)).pop();
    await tester.pumpAndSettle();
    expect(viewer, findsNothing);
  }

  /// The tap opens the print in the folder of [tag].
  Future<void> opensPrint(WidgetTester tester, String tag) async {
    await tapFrame(tester);
    expect(viewer, findsOneWidget, reason: tag);
    expect(tester.widget<PrintViewer>(viewer).files, ['${roll().dirPath}/${roll().dirName}-$tag/$name.jpg']);
    expect(inViewer(find.byType(PreviewThumb)), findsNothing);
    await close(tester);
  }

  for (final (film, usual) in [('hp5', 'ilford-multigrade-iv-rc'), ('portra400', 'kodak-portra-endura')]) {
    testWidgets('$film: a tap on the frame opens it full screen on every paper, and on the usual one again', (tester) async {
      setScreen(tester, 390, 844);
      await start(tester, film);
      expect(h.c.paperOf(roll())!.key, usual);
      await opensPrint(tester, film);

      final others = [for (final p in h.c.papersOf(roll())) if (!p.reference) p];
      expect(others.length, greaterThan(3));
      for (final p in others) {
        h.c.setPaper(roll(), p.key);
        await settle(tester, rounds: 2);
        expect(frame().developed, isFalse, reason: 'no print on ${p.key} yet');
        await tapFrame(tester);
        expect(viewer, findsOneWidget, reason: p.key);
        // the frame on this paper, not its print on the usual one
        final shown = tester.widget<PreviewThumb>(inViewer(find.byType(PreviewThumb)));
        expect((shown.frame.name, shown.film, shown.paper), (name, film, p.key));
        await previewMade(tester);
        expect(h.engine.previewOptions.last, {'paper': p.key});
        expect(inViewer(find.text('$name.jpg')), findsOneWidget);
        await close(tester);
      }

      // developed on that paper: its print there
      final tag = '${film}_on_${others.last.key.replaceAll('-', '_')}';
      await addPrint(tester, tag);
      await opensPrint(tester, tag);

      h.c.setPaper(roll(), null);
      await settle(tester, rounds: 2);
      await opensPrint(tester, film);
      await tester.pump(const Duration(seconds: 61));
    });
  }

  testWidgets('as another film too, and from the menu of a long press', (tester) async {
    setScreen(tester, 390, 844);
    await start(tester, 'portra400');
    h.c.setFilm(roll(), 'hp5');
    h.c.setPaper(roll(), 'kodak-ektalure');
    await settle(tester, rounds: 2);
    await tester.ensureVisible(find.byType(EnlargerFrame));
    await tester.longPress(find.byKey(const ValueKey('enlarger-frame')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show the photo'));
    await settle(tester, rounds: 6);
    await previewMade(tester);
    expect(tester.widget<PreviewThumb>(inViewer(find.byType(PreviewThumb))).paper, 'kodak-ektalure');
    await close(tester);
    h.c.setPaper(roll(), null);
    await settle(tester, rounds: 2);
    await tapFrame(tester);
    expect(tester.widget<PreviewThumb>(inViewer(find.byType(PreviewThumb))).film, 'hp5');
    await previewMade(tester);
    await close(tester);
    await tester.pump(const Duration(seconds: 61));
  });

  /// The tap opens the very preview the enlarger shows, and “Show the photo” in the menu the print in [tag]'s folder.
  Future<void> opensPreviewAndMenuPrint(WidgetTester tester, String tag) async {
    PreviewThumb shown(Finder at) => tester.widget<PreviewThumb>(find.descendant(of: at, matching: find.byType(PreviewThumb)));
    final easel = shown(find.byType(EnlargerFrame));
    expect(frame().developed, isTrue);
    await tapFrame(tester);
    expect(inViewer(find.byType(PreviewThumb)), findsOneWidget, reason: 'the preview, not the print');
    final large = shown(viewer);
    expect((large.frame.name, large.film, large.paper, large.ev), (name, easel.film, easel.paper, easel.ev));
    await previewMade(tester);
    await close(tester);
    await tester.longPress(find.byKey(const ValueKey('enlarger-frame')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Show the photo'));
    await settle(tester, rounds: 3);
    expect(tester.widget<PrintViewer>(viewer).files, ['${roll().dirPath}/${roll().dirName}-$tag/$name.jpg']);
    expect(inViewer(find.byType(PreviewThumb)), findsNothing);
    await close(tester);
  }

  testWidgets('developed, then given another exposure: the preview at it opens, and the menu still opens the print', (tester) async {
    setScreen(tester, 390, 844);
    await start(tester, 'portra400');
    final s = h.c.selection;
    s.stepEv(roll(), name, 1 / 3);
    h.ui.touch();
    await settle(tester, rounds: 2);
    expect(tester.widget<PreviewThumb>(find.descendant(of: find.byType(EnlargerFrame), matching: find.byType(PreviewThumb))).ev, closeTo(1 / 3, .001));
    await opensPreviewAndMenuPrint(tester, 'portra400');
    s.stepEv(roll(), name, -1 / 3);
    h.ui.touch();
    await settle(tester, rounds: 2);
    await opensPrint(tester, 'portra400');
    // the whole roll's correction stays after developing, so it does not say that the print has another
    s.stepRollEv(roll(), 1);
    h.ui.touch();
    await settle(tester, rounds: 2);
    await opensPrint(tester, 'portra400');
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('developed only as another film: shown as its own, its preview opens', (tester) async {
    setScreen(tester, 390, 844);
    await start(tester, 'hp5');
    // the cards' print of it as the roll's own film, right in the roll's folder
    await tester.runAsync(() async {
      await File('${roll().dirPath}/$name.jpg').delete();
      await h.c.rescan();
    });
    h.c.setFilm(roll(), null);
    await settle(tester, rounds: 2);
    await opensPreviewAndMenuPrint(tester, 'hp5');
    await tester.pump(const Duration(seconds: 61));
  });

  testWidgets('a film the darkroom does not know has neither print nor preview: nothing opens', (tester) async {
    setScreen(tester, 390, 844);
    await start(tester, 'portra400');
    final r = h.rollNo(7)!;
    h.ui.phoneRoll = r.key;
    h.ui.setFocus(r.key, r.usable.first.name);
    await settle(tester, rounds: 2);
    await tapFrame(tester);
    expect(viewer, findsNothing);
    await tester.pump(const Duration(seconds: 61));
  });
}
