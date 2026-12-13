// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The app's language on screen: the phone's (Bulgarian or English), a choice in the settings over it, and
// the settings' switch, which changes the language at once and keeps it.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/domain/settings.dart';
import 'package:mfilm_enlarger/ui/phone/enlarger_screen.dart';

import 'harness.dart';

Future<Harness> _start(WidgetTester tester, {EnlargerSettings? settings}) async {
  late Harness h;
  await tester.runAsync(() async => h = await Harness.create(settings: settings));
  addTearDown(() => tester.runAsync(h.dispose));
  await tester.pumpWidget(app(h));
  await settle(tester, rounds: 2);
  return h;
}

String _lang(WidgetTester tester) => Localizations.localeOf(tester.element(find.byType(EnlargerScreen, skipOffstage: false))).languageCode;

void main() {
  setUpAll(loadAppFonts);

  for (final (device, settings, want) in [
    (const [Locale('bg', 'BG')], 'system', 'bg'),
    (const [Locale('de', 'DE')], 'system', 'en'),
    (const [Locale('en', 'GB')], 'system', 'en'),
    (const [Locale('fr'), Locale('bg')], 'system', 'en'),
    (const [Locale('bg', 'BG')], 'en', 'en'),
    (const [Locale('en', 'US')], 'bg', 'bg'),
  ]) {
    testWidgets('a phone in ${device.join(', ')}, the settings $settings: $want', (tester) async {
      setScreen(tester, 412, 915);
      setDeviceLocales(tester, device);
      await _start(tester, settings: EnlargerSettings(language: settings));
      expect(_lang(tester), want);
      expect(find.text(want == 'bg' ? 'Размер, темпо, добавки' : 'Size, pace, extras'), findsOneWidget);
      await tester.pump(const Duration(seconds: 61));
    });
  }

  testWidgets('the settings switch the language at once and keep it', (tester) async {
    setScreen(tester, 412, 915);
    final h = await _start(tester);
    expect(_lang(tester), 'en');
    await tester.tap(find.byTooltip('Settings'));
    await tester.pumpAndSettle();
    expect(find.text('LANGUAGE'), findsOneWidget);
    final language = find.byKey(const ValueKey('language'));
    await tester.ensureVisible(language);
    await tester.pumpAndSettle();
    expect(find.descendant(of: language, matching: find.text('System')), findsOneWidget);

    // Bulgarian, named in Bulgarian: the settings and the screen under them change at once
    await tester.tap(find.descendant(of: language, matching: find.text('Български')));
    await tester.pumpAndSettle();
    expect(h.c.settings.language, 'bg');
    expect(_lang(tester), 'bg');
    expect(find.text('ЕЗИК'), findsOneWidget);
    expect(find.descendant(of: language, matching: find.text('Системен')), findsOneWidget);
    expect(find.descendant(of: language, matching: find.text('English')), findsOneWidget);
    // and kept (the file is written with real I/O)
    await settle(tester, rounds: 2);
    await tester.runAsync(() async => expect((await h.c.settingsStore.load()).language, 'bg'));

    // back to the phone's language
    await tester.tap(find.descendant(of: language, matching: find.text('Системен')));
    await tester.pumpAndSettle();
    expect((h.c.settings.language, _lang(tester)), ('system', 'en'));
    await settle(tester, rounds: 2);
    await tester.runAsync(() async => expect((await h.c.settingsStore.load()).language, 'system'));
    await tester.pump(const Duration(seconds: 61));
  });
}
