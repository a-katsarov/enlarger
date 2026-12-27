// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The date in the corner (the settings' “Date stamp”) in the previews: the frame on the enlarger, full screen and the
// papers' pictures show it as soon as it is switched on, and nothing is developed again when it is off.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/ui/media/paper_prints.dart';
import 'package:mfilm_enlarger/ui/media/thumb.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';
import 'package:mfilm_enlarger/ui/phone/paper_sheet.dart';

import 'harness.dart';

void main() {
  setUpAll(loadAppFonts);

  testWidgets('switched on, the preview is asked for with the date of the roll\'s log; off again, the one before is there', (tester) async {
    late Harness h;
    setScreen(tester, 390, 844);
    await tester.runAsync(() async => h = await Harness.create());
    addTearDown(() => tester.runAsync(h.dispose));
    await tester.pumpWidget(app(h));
    final Roll roll = h.rollNo(12)!;
    final frame = roll.frames.firstWhere((f) => f.name == 'IMG_1201');
    h.ui.phoneRoll = roll.key;
    h.ui.setFocus(roll.key, frame.name);

    /// The preview on the enlarger is made, and nothing waits behind it.
    Future<void> made() async {
      for (var i = 0; i < 40; i++) {
        await settle(tester, rounds: 1);
        if (i > 0 && find.byKey(const ValueKey('preview-pending')).evaluate().isEmpty) return;
      }
      fail('still developing the preview');
    }

    await made();
    final asked = h.engine.previewOptions;
    expect(asked, isNotEmpty);
    expect(asked.every((o) => !o.containsKey('date') && !o.containsKey('when')), isTrue);
    PreviewThumb onEasel() => tester.widget(find.descendant(of: find.byType(EnlargerFrame), matching: find.byType(PreviewThumb)));
    expect(onEasel().date, isFalse);

    Future<void> set(bool date) async {
      asked.clear();
      await tester.runAsync(() => h.c.updateSettings(h.c.settings.copyWith(date: date)));
      await made();
    }

    await set(true);
    expect(frame.when, isNotEmpty);
    expect(asked, [
      {'date': true, 'when': frame.when}
    ], reason: 'once, for the enlarger and the box of its paper');
    expect(onEasel().date, isTrue);
    expect(tester.widget<PreviewPicture>(find.byType(PreviewPicture)).date, isTrue);

    await set(false);
    expect(asked, isEmpty, reason: 'made already');
    expect(onEasel().date, isFalse);
    await set(true);
    expect(asked, isEmpty, reason: 'made already too');
  });

  for (final date in [true, false]) {
    testWidgets('the choice of paper ${date ? 'with the date develops the frame on the paper looked at' : 'without the date develops nothing more'}', (tester) async {
      late Harness h;
      setScreen(tester, 390, 844);
      await tester.runAsync(() async => h = await Harness.create());
      addTearDown(() => tester.runAsync(h.dispose));
      await tester.pumpWidget(app(h));
      List<List<int>> to(int black) => [for (var c = 0; c < 3; c++) [for (var i = 0; i < 256; i++) black + i * (255 - black) ~/ 255]];
      h.engine.tonesOf = (_) => {'ilford-multigrade-iv-rc': to(0), 'kodak-ektalure': to(40), 'kodak-azo': to(80)};
      final Roll roll = h.rollNo(12)!;
      final frame = roll.frames.firstWhere((f) => f.name == 'IMG_1201');
      h.ui.phoneRoll = roll.key;
      h.ui.setFocus(roll.key, frame.name);
      h.c.setFilm(roll, 'hp5');
      await tester.runAsync(() => h.c.updateSettings(h.c.settings.copyWith(date: date)));
      await settle(tester, rounds: 6);
      final card = find.byKey(const ValueKey('paper-card'));
      await tester.ensureVisible(card);
      await tester.tap(card);
      await tester.pumpAndSettle();
      await settle(tester, rounds: 6);
      expect(find.byType(PaperSheet), findsOneWidget);
      final asked = h.engine.previewOptions..clear();

      /// How dark the darkest of the large picture is: on the made-up papers no less than their black.
      Future<int> black() async {
        final img = tester.widget<RawImage>(find.descendant(of: find.byKey(const ValueKey('paper-print')), matching: find.byType(RawImage))).image!;
        final px = await tester.runAsync(() async => (await img.toByteData())!.buffer.asUint8List());
        var least = 255;
        for (var i = 0; i < px!.length; i += 4) {
          for (var c = 0; c < 3; c++) {
            if (px[i + c] < least) least = px[i + c];
          }
        }
        return least;
      }

      Future<void> look(String paper) async {
        final box = find.byKey(ValueKey('paper-$paper'));
        await tester.ensureVisible(box);
        await tester.pumpAndSettle();
        await tester.tap(box);
        await tester.pump();
        await settle(tester, rounds: 6);
      }

      Map<String, Object?> on(String paper) => {'paper': paper, 'date': true, 'when': frame.when};
      await look('kodak-ektalure');
      expect(asked, date ? [on('kodak-ektalure')] : isEmpty);
      expect(await black(), date ? lessThan(30) : greaterThanOrEqualTo(40), reason: 'the engine\'s own picture, or the usual one by the tones');
      await look('kodak-azo');
      await look('ilford-multigrade-iv-rc');
      await look('kodak-ektalure');
      expect(asked, date ? [on('kodak-ektalure'), on('kodak-azo')] : isEmpty, reason: 'each paper once, the usual one not at all');
      await tester.pumpWidget(const SizedBox());
      await settle(tester, rounds: 2);
    });
  }

  test('a preview with the date is another picture than the one without', () {
    const raw = LocalFile('/x/IMG_0001.CR2');
    const f = Frame(no: 1, name: 'IMG_0001', read: raw, source: raw, when: '2026-12-06 10:00:00', fstop: '', state: FrameState.ok,
        jpgPath: '/x/IMG_0001.jpg', developed: false, kept: false);
    final plain = PreviewThumb.keyFor(f, 'hp5', 0, 1296);
    expect(plain, '/x/IMG_0001.CR2|hp5|0.00|1296', reason: 'as before when the date is off');
    expect(PreviewThumb.keyFor(f, 'hp5', 0, 1296, date: true), isNot(plain));
  });
}
