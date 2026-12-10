// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The two layouts (tablet = the desktop window, phone = list → roll → sheet), the ⋮ menus that stand
// for the window's right-click menus, the confirmations, and developing through the darkroom; each in
// English (the phone's language in the tests) and in Bulgarian (chosen in the settings), which is longer:
// every overflow fails the test.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/card_ops.dart';
import 'package:mfilm_enlarger/domain/cr2_header.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/format.dart';
import 'package:mfilm_enlarger/ui/media/thumb.dart';
import 'package:mfilm_enlarger/ui/rolls/frame_caption.dart';
import 'package:mfilm_enlarger/ui/rolls/roll_parts.dart';
import 'package:mfilm_enlarger/ui/rolls/rolls_phone.dart';
import 'package:mfilm_enlarger/ui/rolls/rolls_tablet.dart';

import 'harness.dart';

/// The app in [lang]: 'en' as the phone's language (the settings say 'system'), 'bg' chosen in the settings.
Future<Harness> _start(WidgetTester tester, String lang, {bool card = true}) async {
  late Harness h;
  await tester.runAsync(() async => h = await Harness.create(card: card, settings: lang == 'en' ? null : EnlargerSettings(language: lang)));
  addTearDown(() => tester.runAsync(h.dispose));
  await tester.pumpWidget(app(h));
  await settle(tester, rounds: 2);
  return h;
}

/// The ⋮ of the roll card that shows [title].
Finder _moreOf(String label) => find.descendant(
      of: find.ancestor(of: find.textContaining(label), matching: find.byType(Container)).first,
      matching: find.byIcon(Icons.more_vert),
    );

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
  String roll(String n) => l.roll(n).toUpperCase();
  testWidgets('[$lang] the app speaks it', (tester) async {
    setScreen(tester, 412, 915);
    final h = await _start(tester, lang);
    expect(Localizations.localeOf(tester.element(find.byType(RollsPhone))).languageCode, lang);
    expect(h.c.settings.language, lang == 'en' ? 'system' : lang);
    await _end(tester);
  });

  testWidgets('[$lang] phone: list, roll screen, ⋮ menu as a bottom sheet', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, lang);
    expect(find.byType(RollsPhone), findsOneWidget);
    expect(find.byType(RollsTablet), findsNothing);
    expect(find.text(l.rolls), findsOneWidget);
    // the card's dot and the filters
    expect(find.byKey(const ValueKey('card-dot')), findsOneWidget);
    expect(find.text(l.toDevelop), findsOneWidget);
    expect(find.text(l.onThePhone), findsWidgets); // the place switch: rolls only on the phone exist

    await scrollTo(tester, find.textContaining(roll('009')));
    await tester.tap(_moreOf(roll('009')));
    await tester.pumpAndSettle();
    for (final item in [l.developAgain, l.openFolder, l.keepRawMenu, l.deleteFromPhone, l.deleteFromCard]) {
      expect(find.text(item), findsOneWidget, reason: item);
    }
    expect(find.text(l.rewindRoll), findsNothing);
    Navigator.of(tester.element(find.text(l.openFolder))).pop();
    await tester.pumpAndSettle();

    // the roll's own screen with its tray
    await tester.tap(find.text('Kodak Ektar 100'));
    await tester.pumpAndSettle();
    expect(find.text(l.roll('009')), findsOneWidget);
    expect(find.text(l.notDeveloped), findsOneWidget);
    expect(find.byType(FrameTile), findsNWidgets(3));

    // a developed frame: its menu by long press
    await tester.longPress(find.byType(FrameTile).first);
    await tester.pumpAndSettle();
    expect(find.text(l.showPhoto), findsOneWidget);
    expect(find.text(l.developAgain), findsOneWidget);
    await tester.tap(find.text(l.developAgain));
    await tester.pumpAndSettle();
    expect(find.text(l.selectedOf(3, 3)), findsOneWidget);

    // back to the list
    await tester.tap(find.byTooltip(l.rollsBack));
    await tester.pumpAndSettle();
    expect(find.byType(FrameTile), findsNothing);
    await _end(tester);
  });

  testWidgets('[$lang] focus and EV: a tap on the photo focuses it, only the check chooses, EV is per frame', (tester) async {
    setScreen(tester, 412, 915);
    final h = await _start(tester, lang);
    await scrollTo(tester, find.text('Kodak Ektar 100'));
    await tester.tap(find.text('Kodak Ektar 100'));
    await settle(tester, rounds: 4);
    final r = h.c.roll(9)!;
    final sel = h.c.selection;
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});
    // no frame focused: the stepper is off
    expect(find.text(l.evOff), findsOneWidget);
    await tester.tap(find.text('+'));
    await tester.pump();
    expect(sel.ev, isEmpty);

    // a tap on the photo of frame 03 focuses it and leaves the choice alone
    final tile3 = find.byType(FrameTile).at(2);
    await tester.tap(tile3);
    await tester.pump();
    expect(h.ui.focus, (roll: 9, name: 'IMG_0903'));
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});
    expect(find.text(l.evFrame('03', '0.0')), findsOneWidget);
    // the focused frame shows its film print even at 0 EV (prints are compared with prints)
    expect(find.byType(PreviewThumb), findsOneWidget);
    expect(find.text('0 EV'), findsNothing);

    // + corrects frame 03 only; nothing is chosen or unchosen
    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.tap(find.text('+'));
    await tester.pump();
    expect(find.text(l.evFrame('03', '+0.6')), findsOneWidget);
    expect((sel.frameEv(r, 'IMG_0903'), sel.frameEv(r, 'IMG_0902')), (0.6, 0.0));
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});
    expect(find.text('+0.6 EV'), findsOneWidget);
    // its preview is being made: a spinner over the old picture
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    for (var i = 0; i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await settle(tester, rounds: 2);
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(CircularProgressIndicator), findsNothing, reason: 'the preview arrived');

    // focusing frame 02 moves the stepper to it; frame 03 keeps its EV and its tag
    await tester.tap(find.byType(FrameTile).at(1));
    await tester.pump();
    expect(find.text(l.evFrame('02', '0.0')), findsOneWidget);
    expect(find.text('+0.6 EV'), findsOneWidget);
    await tester.tap(find.text('−'));
    await tester.pump();
    expect(sel.frameEv(r, 'IMG_0902'), -0.3);
    for (var i = 0; i < 30 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
      await settle(tester, rounds: 2);
    }
    // back to 0 on frame 02, then focus elsewhere: its print at 0 EV is made already and stays shown
    await tester.tap(find.text('+'));
    await tester.pump();
    expect(sel.frameEv(r, 'IMG_0902'), 0);
    await tester.tap(find.byType(FrameTile).at(2));
    await tester.pump();
    expect(find.byType(PreviewThumb), findsNWidgets(2), reason: 'frame 03 focused + frame 02 cached at 0 EV');
    await tester.tap(find.byType(FrameTile).at(1));
    await tester.pump();
    await tester.tap(find.text('−'));
    await tester.pump();

    // only the check in the corner chooses
    await tester.tap(find.byKey(const ValueKey('check-9-IMG_0903')));
    await tester.pump();
    expect(sel.of(r), {'IMG_0902'});
    expect(h.ui.focus, (roll: 9, name: 'IMG_0902'), reason: 'the check does not move the focus');
    expect(find.byType(PreviewThumb), findsNWidgets(2), reason: 'a corrected frame shows its preview, chosen or not');
    await tester.tap(find.byKey(const ValueKey('check-9-IMG_0903')));
    await tester.pump();
    expect(sel.of(r), {'IMG_0902', 'IMG_0903'});

    // the develop sheet tells the corrections; each frame takes its own EV into the job
    final jobs = sel.takeJobs(h.c.scan!.rolls);
    final j = jobs.firstWhere((j) => j.roll.number == 9);
    expect((j.evOf('IMG_0902'), j.evOf('IMG_0903')), (-0.3, 0.6));
    await _end(tester);
  });

  for (final (name, w, hgt) in [('phone', 412.0, 915.0), ('tablet', 1280.0, 800.0)]) {
    testWidgets('[$lang] $name: the caption with shutter speed and ISO fits the prints at every size', (tester) async {
      setScreen(tester, w, hgt);
      final h = await _start(tester, lang);
      // the longest a caption gets
      for (final r in h.c.scan!.rolls) {
        for (final f in r.frames) {
          h.ui.shots.request(f.read.path, () async => const ShotInfo(exposure: (1, 4000), iso: 12800));
        }
      }
      if (name == 'phone') {
        await scrollTo(tester, find.textContaining(roll('009')));
        await tester.tap(find.text('Kodak Ektar 100'));
      } else {
        await tester.tap(find.text(l.frames).first);
      }
      await tester.pumpAndSettle();
      for (final (size, label) in [('s', l.sizeSmall), ('m', l.sizeMedium), ('l', l.sizeLarge)]) {
        await tester.tap(find.text(label).hitTestable().first);
        await tester.pumpAndSettle();
        expect(h.c.settings.thumbSize, size);
        expect(name == 'phone' ? h.ui.phoneRoll != null : h.ui.open.isNotEmpty, isTrue, reason: 'a size change closes nothing');
        final captions = find.byType(FrameCaption);
        expect(captions, findsWidgets, reason: size);
        final texts = [
          for (final e in find.descendant(of: captions, matching: find.byType(Text)).evaluate()) (e.widget as Text).data!,
        ];
        // every caption fits (an overflow fails the test); the large prints have room for all of it
        if (size == 'l') expect(texts.where((t) => t.contains('1/4000') && t.contains('ISO 12800')), isNotEmpty);
        expect(texts.every((t) => t.isNotEmpty), isTrue);
      }
      await _end(tester);
    });
  }

  testWidgets('[$lang] phone: the roll still in the camera offers rewinding, with the confirmation', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, lang);
    await scrollTo(tester, find.textContaining(roll('010')));
    await tester.tap(_moreOf(roll('010')));
    await tester.pumpAndSettle();
    expect(find.text(l.rewindRoll), findsOneWidget);
    expect(find.text(l.deleteFromCard), findsNothing);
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

  testWidgets('[$lang] tablet: the desktop arrangement, Frames opens the tray, ⋮ menu as a popup', (tester) async {
    setScreen(tester, 1280, 800);
    final h = await _start(tester, lang);
    expect(find.byType(RollsTablet), findsOneWidget);
    expect(find.text(l.otherSource), findsOneWidget);
    expect(find.text(l.photosGoTo.toUpperCase()), findsOneWidget);
    expect(find.text(l.frames), findsWidgets);
    expect(find.byType(FrameTile), findsNothing);

    await tester.tap(find.text(l.frames).first);
    await tester.pumpAndSettle();
    expect(h.ui.open, hasLength(1));
    expect(find.byType(FrameTile), findsWidgets);
    expect(find.text(l.none), findsOneWidget);

    await tester.tap(find.byIcon(Icons.more_vert).first);
    await tester.pumpAndSettle();
    expect(find.byType(PopupMenuItem<dynamic>).evaluate().isNotEmpty || find.text(l.deleteFromCard).evaluate().isNotEmpty, isTrue);
    await tester.tapAt(const Offset(5, 790));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] tablet: deleting from the card shows what goes and needs “I understand” for undeveloped frames', (tester) async {
    setScreen(tester, 1280, 800);
    final h = await _start(tester, lang);
    // the trash of a rewound roll
    final trash = find.byTooltip(l.deleteFromCardTip);
    expect(trash, findsWidgets);
    await tester.tap(trash.first);
    await settle(tester, rounds: 40);
    await tester.pumpAndSettle();
    // the first trash's roll, by the dialog's title
    final r = h.c.scan!.rolls.where((r) => find.text(l.deleteTitle(r.label)).evaluate().isNotEmpty).single;
    late final DeletePlan plan;
    await tester.runAsync(() async => plan = await h.c.deletePlan(r));
    expect(find.text(l.deleteTotal(plan.files.length, kb(plan.bytes))), findsOneWidget);
    final go = find.widgetWithText(InkWell, l.deleteFromCard);
    expect(go, findsOneWidget);
    expect(tester.widget<InkWell>(go).onTap, isNull, reason: 'disabled until “I understand”');
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    expect(tester.widget<InkWell>(find.widgetWithText(InkWell, l.deleteFromCard)).onTap, isNotNull);
    await tester.tap(find.text(l.cancel));
    await tester.pumpAndSettle();
    await _end(tester);
  });

  testWidgets('[$lang] no card: explains and offers the folder picker', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, lang, card: false);
    expect(find.text(l.insertCard), findsOneWidget);
    expect(find.text(l.chooseCard), findsOneWidget);
    await _end(tester);
  });

  testWidgets('[$lang] rotation: a phone stays a phone, a tablet in portrait stays a tablet', (tester) async {
    setScreen(tester, 412, 915);
    await _start(tester, lang);
    expect(find.byType(RollsPhone), findsOneWidget);
    setScreen(tester, 915, 412);
    await tester.pumpAndSettle();
    expect(find.byType(RollsPhone), findsOneWidget);
    setScreen(tester, 800, 1280);
    await tester.pumpAndSettle();
    expect(find.byType(RollsTablet), findsOneWidget);
    setScreen(tester, 1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(RollsTablet), findsOneWidget);
    await _end(tester);
  });

  testWidgets('[$lang] developing: the sheet, the darkroom, lights on', (tester) async {
    setScreen(tester, 412, 915);
    final screenOn = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/screen'), (call) async {
      screenOn.add(call.arguments);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mfilm/screen'), null));
    final h = await _start(tester, lang);
    expect(find.text(l.developEllipsis), findsOneWidget);
    await tester.tap(find.text(l.developEllipsis));
    await tester.pumpAndSettle();
    expect(find.text(l.developTitle), findsOneWidget);
    expect(find.text(l.jpegQuality), findsOneWidget);
    expect(find.text(l.dust), findsOneWidget);
    h.engine.failing.add('010-'); // roll 010's frames fail: their reasons must show
    await tester.tap(find.text(l.startDeveloping));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text(l.developerLabel), findsOneWidget);
    expect(find.text(l.stop), findsOneWidget);
    expect(screenOn, [true]); // kept on while the darkroom works
    for (var i = 0; i < 40 && !(h.ui.session?.lit ?? false); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    await tester.pump(const Duration(seconds: 2));
    expect(find.text(l.lightsOn), findsOneWidget);
    expect(screenOn, [true, false]); // and let go when it is over
    expect(find.byKey(const ValueKey('failed-list')), findsOneWidget);
    expect(find.textContaining('LibRaw: corrupt data'), findsWidgets);
    expect(find.textContaining(l.failedCount(h.ui.session!.failed)), findsOneWidget);
    expect(h.engine.developed, isNotEmpty);
    await tester.tap(find.text(l.developMore));
    await tester.pumpAndSettle();
    expect(find.byType(RollsPhone), findsOneWidget);
    await _end(tester);
  });
}
