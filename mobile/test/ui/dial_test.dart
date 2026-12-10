// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The darkroom timer's dial turns evenly, every frame, and never backwards while a frame is in the developer,
// though the engine reports only now and then and its estimates jump both ways.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mfilm_enlarger/ui/develop/darkroom_screen.dart';

void main() {
  late DateTime t0, now;
  late DialReading reading;
  late DialClock c;
  late List<double> shown;

  void frames(int n) {
    for (var i = 0; i < n; i++) {
      now = now.add(const Duration(microseconds: 8333)); // 120 Hz
      c.tick(now.difference(t0));
      shown.add(c.shown);
    }
  }

  void expectNeverBack(List<double> s, String why) {
    for (var i = 1; i < s.length; i++) {
      expect(s[i], lessThanOrEqualTo(s[i - 1] + 1e-9), reason: '$why: frame $i went back (${s[i - 1]} -> ${s[i]})');
    }
  }

  setUp(() {
    t0 = DateTime(2026, 12, 6, 12);
    now = t0;
    reading = (frame: null, frameLeft: 0.0, at: t0, after: 0.0);
    c = DialClock(() => reading, now: () => now);
    shown = [];
  });

  test('a new frame winds the dial up, then it runs down a second each second, every frame', () {
    reading = (frame: 'a', frameLeft: 10.0, at: now, after: 20.0);
    frames(1);
    shown.clear();
    frames(72); // the wind-up, 0.6 s: up only, to the frame's time
    for (var i = 1; i < shown.length; i++) {
      expect(shown[i], greaterThanOrEqualTo(shown[i - 1]));
    }
    expect(c.shown, closeTo(10, .05));
    shown.clear();
    var repaints = 0;
    c.addListener(() => repaints++);
    frames(480); // 4 s, the reports keep up with it
    expect(repaints, greaterThanOrEqualTo(478), reason: 'it moves on every frame');
    expectNeverBack(shown, 'running down');
    for (var i = 1; i < shown.length; i++) {
      expect(shown[i - 1] - shown[i], lessThan(.02), reason: 'no step at frame $i');
    }
    expect(c.shown, closeTo(10 - 4.6, .3));
  });

  test('within a frame it never goes back, whatever the reports say', () {
    final rnd = math.Random(7);
    reading = (frame: 'a', frameLeft: 17.0, at: now, after: 0.0);
    frames(80); // wound up
    shown.clear();
    // noisy reports a few times a second: fraction resetting between stages, the copy jumping ahead, the
    // estimate going up as well as down
    var left = 17.0;
    for (var k = 0; k < 40; k++) {
      left = math.max(.2, left - .3 + (rnd.nextDouble() - .45) * 3);
      if (k == 10) left += 6; // a stage starts over at 0 %
      if (k == 20) left -= 5; // the copy is done at once
      reading = (frame: 'a', frameLeft: left, at: now, after: 0.0);
      frames(18 + rnd.nextInt(30));
    }
    expectNeverBack(shown, 'noisy');
    // when the estimates only go up, the hand stands still rather than going back
    shown.clear();
    for (var k = 0; k < 20; k++) {
      reading = (frame: 'a', frameLeft: c.shown + 1 + k * .5, at: now, after: 0.0);
      frames(20);
    }
    expectNeverBack(shown, 'rising');
    // a step slower than all the estimates: it waits before 0 while the frame is still in the developer
    reading = (frame: 'a', frameLeft: 1.0, at: now, after: 0.0);
    shown.clear();
    frames(1200);
    expectNeverBack(shown, 'slow step');
    expect(c.shown, greaterThan(.3));
  });

  test('only a new frame winds it up; when nothing is in the developer it goes to 0 and rests', () {
    reading = (frame: 'a', frameLeft: 3.0, at: now, after: 9.0);
    frames(400);
    final before = c.shown;
    reading = (frame: 'b', frameLeft: 9.0, at: now, after: 0.0);
    shown.clear();
    frames(80);
    expect(shown.last, greaterThan(before + 5), reason: 'wound up for the next frame');
    reading = (frame: null, frameLeft: 0.0, at: now, after: 0.0);
    shown.clear();
    frames(600);
    expectNeverBack(shown, 'going to 0');
    expect(c.shown, 0);
    expect(c.left.value, '0:00');
    var repaints = 0;
    c.addListener(() => repaints++);
    frames(30);
    expect(repaints, 0);
  });
}
