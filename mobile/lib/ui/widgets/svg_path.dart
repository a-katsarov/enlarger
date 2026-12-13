// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The few SVG path commands the mock-ups' icons use (M L H V Q A Z, absolute and relative), read into a
// Flutter Path, so the icons are drawn from the very same numbers as in the mock-ups.
import 'dart:ui';

/// [d] (an SVG path's `d`) as a [Path].
Path svgPath(String d) {
  final path = Path();
  final tokens = RegExp(r'[MmLlHhVvQqAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?').allMatches(d).map((m) => m.group(0)!).toList();
  var i = 0;
  var cmd = 'M';
  var x = 0.0, y = 0.0, sx = 0.0, sy = 0.0;
  bool isCmd(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double n() => double.parse(tokens[i++]);
  while (i < tokens.length) {
    if (isCmd(tokens[i])) cmd = tokens[i++];
    final rel = cmd == cmd.toLowerCase();
    switch (cmd.toUpperCase()) {
      case 'M':
        final nx = n(), ny = n();
        x = rel ? x + nx : nx;
        y = rel ? y + ny : ny;
        sx = x;
        sy = y;
        path.moveTo(x, y);
        // further pairs are lines
        cmd = rel ? 'l' : 'L';
      case 'L':
        final nx = n(), ny = n();
        x = rel ? x + nx : nx;
        y = rel ? y + ny : ny;
        path.lineTo(x, y);
      case 'H':
        final nx = n();
        x = rel ? x + nx : nx;
        path.lineTo(x, y);
      case 'V':
        final ny = n();
        y = rel ? y + ny : ny;
        path.lineTo(x, y);
      case 'Q':
        var cx = n(), cy = n(), nx = n(), ny = n();
        if (rel) {
          cx += x;
          cy += y;
          nx += x;
          ny += y;
        }
        path.quadraticBezierTo(cx, cy, nx, ny);
        x = nx;
        y = ny;
      case 'A':
        final rx = n(), ry = n(), rot = n(), large = n() != 0, sweep = n() != 0;
        var nx = n(), ny = n();
        if (rel) {
          nx += x;
          ny += y;
        }
        path.arcToPoint(Offset(nx, ny), radius: Radius.elliptical(rx, ry), rotation: rot, largeArc: large, clockwise: sweep);
        x = nx;
        y = ny;
      case 'Z':
        path.close();
        x = sx;
        y = sy;
      default:
        i++;
    }
  }
  return path;
}
