// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The contact sheet as a file (lib/ui/develop/contact_sheet.dart), made once the lamp is on: beside the prints of the
// roll, and one for the whole roll in its own folder when its frames have filters or papers of their own.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/enlarger_controller.dart';
import 'package:mfilm_enlarger/domain/look.dart';
import 'package:mfilm_enlarger/domain/models.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/l10n/app_localizations.dart';
import 'package:mfilm_enlarger/ui/develop/contact_sheet.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';

import 'harness.dart';

void main() {
  setUpAll(loadAppFonts);

  /// Develops all of a roll of eight frames of HP5 Plus after [choose]; the contact sheets there are then, by their
  /// paths in the library and how high each is.
  Future<Map<String, int>> sheets(WidgetTester tester, void Function(EnlargerController c, Roll r) choose) async {
    late Harness h;
    setScreen(tester, 390, 844);
    await tester.runAsync(() async => h = await Harness.create(settings: const EnlargerSettings(contactSheet: true), unrolled: 8));
    addTearDown(() => tester.runAsync(h.dispose));
    await tester.pumpWidget(app(h));
    await settle(tester, rounds: 2);
    final r = await loadedRoll(tester, h);
    choose(h.c, r);
    h.c.selection.clear();
    h.c.selection.selectFrames(h.c.manualRoll(r.number)!, all: true);
    h.ui.touch();
    await settle(tester, rounds: 1);
    expect(find.byType(EnlargerScreen), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('expose')));
    Iterable<File> made() =>
        Directory('${h.root.path}/lib').listSync(recursive: true).whereType<File>().where((f) => f.path.contains('/${r.dirName}') && f.path.contains('-contact.'));
    for (var i = 0; i < 60 && (made().isEmpty || !(h.ui.session?.lit ?? false)); i++) {
      await settle(tester, rounds: 1);
      await tester.pump(const Duration(milliseconds: 1300));
    }
    // any other would come by now
    await settle(tester, rounds: 10);
    expect(h.ui.session!.developed, 8);
    final out = {
      for (final f in made())
        f.path.substring('${h.root.path}/lib/'.length).replaceFirst(RegExp(r'\.(png|jpg)$'), '').replaceAll(r.dirName, 'ROLL'):
            ByteData.sublistView(f.readAsBytesSync()).getUint32(20), // a PNG here, without the phone's encoder: its height
    };
    await tester.pump(const Duration(seconds: 61));
    return out;
  }

  testWidgets('one choice for the roll: beside its prints', (tester) async {
    expect((await sheets(tester, (c, r) => c.setFilter(r, '25'))).keys, ['ROLL/ROLL-hp5__f25/ROLL-hp5__f25-contact']);
  });

  testWidgets('frame by frame: one for the roll, in its folder, of the prints in all the folders', (tester) async {
    final made = await sheets(tester, (c, r) {
      c.setLookMode(r, LookMode.frame);
      c.setFilter(r, '25', frame: r.frames[0].name);
      c.setPaper(r, 'kodak-ektalure', frame: r.frames[5].name);
    });
    expect(made.keys, ['ROLL/ROLL-contact']);
    expect(made.values.single, 110 + 2 * (240 + 44) + 24, reason: 'two strips: eight frames, not the six of one folder');
  });

  testWidgets('frame by frame: a print through another filter than the frame has now is not on it', (tester) async {
    late Harness h;
    setScreen(tester, 390, 844);
    await tester.runAsync(() async => h = await Harness.create(unrolled: 8));
    addTearDown(() => tester.runAsync(h.dispose));
    await tester.pumpWidget(app(h));
    await settle(tester, rounds: 2);
    final c = h.c, n = (await loadedRoll(tester, h)).number;
    Roll roll() => c.manualRoll(n)!;
    Future<void> develop(Iterable<Frame> frames) async {
      c.selection.clear();
      for (final f in frames) {
        c.selection.toggleFrame(roll(), f.name);
      }
      await tester.runAsync(() async {
        await c.developChosen()!.done;
        for (var i = 0; i < 100 && c.busy != null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
    }

    c.setFilter(roll(), '25');
    await develop(roll().frames);
    c.setFilter(roll(), null);
    c.setLookMode(roll(), LookMode.frame);
    c.setFilter(roll(), '8', frame: roll().frames[0].name);
    await develop(roll().frames.take(2));
    expect(roll().developedCount, 2);
    late String? path;
    await tester.runAsync(() async => path = await makeContactSheet(c, roll(), roll().dirName, lookupAppLocalizations(const Locale('en'))));
    expect(ByteData.sublistView(File(path!).readAsBytesSync()).getUint32(20), 110 + (240 + 44) + 24, reason: 'two frames, one strip');
    await tester.pump(const Duration(seconds: 61));
  });
}
