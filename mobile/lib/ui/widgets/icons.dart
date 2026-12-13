// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The redesign's own icons, drawn from the mock-ups' SVG: the sources in the SD card's style (a cream
// body, dark details and the logo's red circle with its hexagon as the lens: the card, the camera, the
// phone, a folder), the standard gear of the settings, ×, the magnifier and the tick.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'svg_path.dart';

const _cream = Color(0xFFE9E2D6);
const _creamBack = Color(0xFFC9BFB1);
const _dark = Color(0xFF1A1614);
const _red = Color(0xFFD63A26);

/// What a source is.
enum SourceKind { card, camera, phone, folder }

/// A source's icon (B2's tiles): [kind] drawn in its viewBox, scaled to [width] × [height].
class SourceIcon extends StatelessWidget {
  final SourceKind kind;
  final double size;
  const SourceIcon(this.kind, {super.key, this.size = 32});

  @override
  Widget build(BuildContext context) {
    // the card stands upright (20 × 29 in a 44 tile), the others lie (32 × 28)
    final card = kind == SourceKind.card;
    final w = card ? size * 20 / 32 : size, h = card ? size * 29 / 32 : size * 28 / 32;
    return SizedBox(width: w, height: h, child: CustomPaint(painter: _SourcePainter(kind)));
  }
}

/// The logo's lens: a dark ring, the red circle, the dark hexagon standing on a corner.
void paintLens(Canvas canvas, Offset c, double ring, double red) {
  canvas.drawCircle(c, ring, Paint()..color = _dark);
  canvas.drawCircle(c, red, Paint()..color = _red);
  final r = red * .455;
  final hex = Path();
  for (var k = 0; k < 6; k++) {
    final a = -math.pi / 2 + k * math.pi / 3;
    final p = Offset(c.dx + math.cos(a) * r, c.dy + math.sin(a) * r);
    k == 0 ? hex.moveTo(p.dx, p.dy) : hex.lineTo(p.dx, p.dy);
  }
  canvas.drawPath(hex..close(), Paint()..color = _dark);
}

/// The SD card's body (the start screen's card, in its 300 × 230 drawing).
final sdCardBody = svgPath('M112 20 H188 a8 8 0 0 1 8 8 V140 L178 158 H112 a8 8 0 0 1 -8 -8 V28 a8 8 0 0 1 8 -8 Z');

/// The card with its contacts and its lens, in the 300 × 230 drawing's numbers.
void paintSdCard(Canvas canvas) {
  canvas.drawPath(sdCardBody, Paint()..color = _cream);
  final dark = Paint()..color = _dark;
  for (final x in [116.0, 128.0, 140.0, 152.0, 164.0]) {
    canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 128, 7, 20), const Radius.circular(2)), dark);
  }
  paintLens(canvas, const Offset(150, 72), 30, 25);
}

class _SourcePainter extends CustomPainter {
  final SourceKind kind;
  _SourcePainter(this.kind);

  static final _camTop = svgPath('M12 10 L14 5.6 Q14.5 4.5 15.7 4.5 H20.3 Q21.5 4.5 22 5.6 L24 10 Z');
  static final _folderBack = svgPath('M1 7 Q1 4 4 4 H12 Q13 4 13.7 4.7 L16 7 H32 Q35 7 35 10 V13 H1 Z');

  @override
  void paint(Canvas canvas, Size size) {
    final cream = Paint()..color = _cream;
    final dark = Paint()..color = _dark;
    RRect rr(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));
    switch (kind) {
      case SourceKind.card:
        // viewBox 100 16 100 146
        canvas.scale(size.width / 100, size.height / 146);
        canvas.translate(-100, -16);
        paintSdCard(canvas);
      case SourceKind.camera:
        canvas.scale(size.width / 36, size.height / 32);
        canvas.drawPath(_camTop, cream);
        canvas.drawRRect(rr(26, 6.5, 5, 3.5, 1.2), cream);
        canvas.drawRRect(rr(1, 9, 34, 20, 4), cream);
        canvas.drawRRect(rr(4.5, 12, 5, 3, 1), dark);
        paintLens(canvas, const Offset(18, 19.5), 7.79, 6.25);
      case SourceKind.phone:
        canvas.scale(size.width / 36, size.height / 32);
        canvas.drawRRect(rr(9, 1, 18, 30, 3.5), cream);
        canvas.drawRRect(rr(11, 5, 14, 21, 1.2), dark);
        canvas.drawRRect(rr(15, 2.4, 6, 1.3, .65), dark);
        canvas.drawRRect(rr(15, 27.6, 6, 1.4, .7), dark);
        paintLens(canvas, const Offset(18, 15.5), 5.03, 5.03);
      case SourceKind.folder:
        canvas.scale(size.width / 36, size.height / 32);
        canvas.drawPath(_folderBack, Paint()..color = _creamBack);
        canvas.drawRRect(rr(1, 10, 34, 19, 3), cream);
        paintLens(canvas, const Offset(18, 19.5), 6.6, 5.3);
    }
  }

  @override
  bool shouldRepaint(_SourcePainter old) => old.kind != kind;
}

/// A line icon from a 24 × 24 (or [box]) SVG path, stroked.
class LineIcon extends StatelessWidget {
  final Path path;
  final double box;
  final double size;
  final Color color;
  final double stroke;
  final List<Offset> circles;
  final double circleR;
  const LineIcon(this.path,
      {super.key, this.box = 24, this.size = 20, required this.color, this.stroke = 1.7, this.circles = const [], this.circleR = 0});

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: size, height: size, child: CustomPaint(painter: _LinePainter(this)));
}

class _LinePainter extends CustomPainter {
  final LineIcon i;
  _LinePainter(this.i);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / i.box);
    final p = Paint()
      ..color = i.color
      ..style = PaintingStyle.stroke
      ..strokeWidth = i.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(i.path, p);
    for (final c in i.circles) {
      canvas.drawCircle(c, i.circleR, p);
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.i.path != i.path || old.i.color != i.color;
}

final _gear = svgPath('M10.29 4.59 L10.58 1.90 L13.42 1.90 L13.71 4.59 A7.6 7.6 0 0 1 16.03 5.55 L16.03 5.55 L18.14 3.85 '
    'L20.15 5.86 L18.45 7.97 A7.6 7.6 0 0 1 19.41 10.29 L19.41 10.29 L22.10 10.58 L22.10 13.42 L19.41 13.71 '
    'A7.6 7.6 0 0 1 18.45 16.03 L18.45 16.03 L20.15 18.14 L18.14 20.15 L16.03 18.45 A7.6 7.6 0 0 1 13.71 19.41 '
    'L13.71 19.41 L13.42 22.10 L10.58 22.10 L10.29 19.41 A7.6 7.6 0 0 1 7.97 18.45 L7.97 18.45 L5.86 20.15 '
    'L3.85 18.14 L5.55 16.03 A7.6 7.6 0 0 1 4.59 13.71 L4.59 13.71 L1.90 13.42 L1.90 10.58 L4.59 10.29 '
    'A7.6 7.6 0 0 1 5.55 7.97 L5.55 7.97 L3.85 5.86 L5.86 3.85 L7.97 5.55 A7.6 7.6 0 0 1 10.29 4.59Z');
final _close = svgPath('M2 2l10 10M12 2L2 12');
final _search = svgPath('M11 11l3.5 3.5');
final _tick = svgPath('M2 6.5l2.6 2.6L10 3.5');
final _back = svgPath('M15 5l-7 7 7 7');

/// The settings: the standard gear (not a sun).
Widget gearIcon({Color color = const Color(0xFFF2E2DC), double size = 20}) =>
    LineIcon(_gear, size: size, color: color, circles: const [Offset(12, 12)], circleR: 3.2);

/// ×
Widget closeIcon({Color color = const Color(0xFFF2E2DC), double size = 14}) =>
    LineIcon(_close, box: 14, size: size, color: color, stroke: 1.8);

/// The magnifier of the film search.
Widget searchIcon({Color color = const Color(0xFFB99D96), double size = 16}) =>
    LineIcon(_search, box: 16, size: size, color: color, stroke: 1.6, circles: const [Offset(7, 7)], circleR: 5);

/// ‹ back
Widget backIcon({Color color = const Color(0xFFF2E2DC), double size = 22}) => LineIcon(_back, size: size, color: color, stroke: 2);

/// The tick inside a chosen frame's box.
Widget tickIcon({Color color = const Color(0xFF1A0503), double size = 11}) => LineIcon(_tick, box: 12, size: size, color: color, stroke: 2);
