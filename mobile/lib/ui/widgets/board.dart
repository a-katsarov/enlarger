// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The printed cardboard the papers' boxes and the filters' sleeves are made of (paper_box.dart, filter_box.dart): an
// upright face, 4:5, with the light from the top left and a fine grain, and its bottom edge under it, darker. Drawn on a
// canvas 100 wide, to be scaled.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// What is printed on the cardboard, [size] in hundredths of its width; [spacing]: of the letters, in their size.
TextStyle boardText(String family, double size, Color color, {double spacing = 0, FontWeight weight = FontWeight.w800}) => TextStyle(
    fontFamily: family,
    fontWeight: weight,
    fontSize: size,
    height: 1,
    leadingDistribution: TextLeadingDistribution.even,
    letterSpacing: spacing * size,
    color: color);

class Board extends StatelessWidget {
  final Color color;

  /// What is on the face, in a [Stack] of [w] by [face].
  final List<Widget> children;
  const Board({super.key, required this.color, required this.children});

  static const w = 100.0, face = 125.0, edge = 7.0;

  @override
  Widget build(BuildContext context) => SizedBox(
        width: w,
        height: face + edge,
        child: DecoratedBox(
          decoration: const BoxDecoration(boxShadow: [BoxShadow(color: Color(0x80000000), offset: Offset(0, 3), blurRadius: 6)]),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(1.6),
            child: Stack(children: [
              // the face: light from the top left, a thin bright edge
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                height: face,
                child: ClipRect(
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: color),
                    child: Stack(fit: StackFit.expand, children: [
                      ...children,
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment(-.42, -1),
                            end: Alignment(.42, 1),
                            colors: [Color(0x2BFFFFFF), Color(0x00FFFFFF), Color(0x00000000), Color(0x21000000)],
                            stops: [0, .4, .4, 1],
                          ),
                          border: Border.fromBorderSide(BorderSide(color: Color(0x1AFFFFFF), width: .6)),
                        ),
                      ),
                      const RepaintBoundary(child: CustomPaint(painter: _BoardGrain())),
                    ]),
                  ),
                ),
              ),
              // the bottom edge, darker
              Positioned(
                left: 0,
                right: 0,
                top: face,
                height: edge,
                child: DecoratedBox(decoration: BoxDecoration(color: Color.lerp(const Color(0xFF000000), color, .72))),
              ),
            ]),
          ),
        ),
      );
}

/// A fine grain of cardboard over the box: the same specks every time, faint.
class _BoardGrain extends CustomPainter {
  const _BoardGrain();

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(11);
    final light = Paint()..color = const Color(0x12FFFFFF);
    final dark = Paint()..color = const Color(0x14000000);
    final n = (size.width * size.height / 5).round();
    for (var i = 0; i < n; i++) {
      canvas.drawRect(Rect.fromLTWH(r.nextDouble() * size.width, r.nextDouble() * size.height, .6, .6), r.nextBool() ? light : dark);
    }
  }

  @override
  bool shouldRepaint(_BoardGrain oldDelegate) => false;
}
