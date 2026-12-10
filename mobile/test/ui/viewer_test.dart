// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The print viewer: pages turn with a swipe, a double tap zooms and then the swipe pans instead.
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mfilm_enlarger/ui/viewer/print_viewer.dart';

import 'harness.dart';

void main() {
  testWidgets('swipe turns the page; the title bar stays at the top', (tester) async {
    setScreen(tester, 1280, 800);
    final files = ['test/ui/fixtures/photo00.jpg', 'test/ui/fixtures/photo01.jpg', 'test/ui/fixtures/photo02.jpg'];
    await tester.pumpWidget(localized(PrintViewer(files: files)));
    await tester.pump();
    expect(find.text('1 / 3'), findsOneWidget);
    // the counter sits in the title bar, not in the middle of the screen
    expect(tester.getCenter(find.text('1 / 3')).dy, lessThan(100));
    await tester.fling(find.byType(PageView), const Offset(-600, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    // zoomed in with a double tap: a swipe pans the print, the page stays
    await tester.tapAt(const Offset(640, 400));
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(const Offset(640, 400));
    await tester.pumpAndSettle();
    await tester.fling(find.byType(PageView), const Offset(-300, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('2 / 3'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
  });

  testWidgets('in Bulgarian', (tester) async {
    setScreen(tester, 1280, 800);
    await tester.pumpWidget(localized(const PrintViewer(files: ['test/ui/fixtures/photo00.jpg']), locale: const Locale('bg')));
    await tester.pump();
    expect(find.byTooltip('Назад'), findsOneWidget);
  });

  testWidgets('a quick flick turns the page too (its first move passes both slops at once)', (tester) async {
    setScreen(tester, 1280, 800);
    final files = ['test/ui/fixtures/photo00.jpg', 'test/ui/fixtures/photo01.jpg'];
    await tester.pumpWidget(localized(PrintViewer(files: files)));
    await tester.pump();
    final g = await tester.startGesture(const Offset(900, 400));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(-70, 0), timeStamp: Duration(milliseconds: 16 * (i + 1)));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });
}
