// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Small painters: dashed outlines (CSS border-style: dashed) and a film strip's sprocket holes.
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

class OutlinePainter extends CustomPainter {
  final Color color;
  final double radius;
  final bool dashed;
  final Color? fill;
  final double width;
  const OutlinePainter({required this.color, this.radius = 6, this.dashed = false, this.fill, this.width = 1});

  @override
  void paint(Canvas canvas, Size size) {
    final rr = RRect.fromRectAndRadius((Offset.zero & size).deflate(width / 2), Radius.circular(radius));
    if (fill != null) canvas.drawRRect(rr, Paint()..color = fill!);
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = width;
    if (!dashed) {
      canvas.drawRRect(rr, p);
      return;
    }
    final path = Path()..addRRect(rr);
    for (final m in path.computeMetrics()) {
      var d = 0.0;
      while (d < m.length) {
        canvas.drawPath(m.extractPath(d, d + 4), p);
        d += 7;
      }
    }
  }

  @override
  bool shouldRepaint(OutlinePainter old) => old.color != color || old.dashed != dashed || old.radius != radius || old.fill != fill;
}

/// The two rows of sprocket holes along a strip (.strip::before/::after).
class SprocketPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = const Color(0xFFD8D2C8).withValues(alpha: .85);
    final h = size.height < 30 ? 3.0 : 4.0;
    for (var x = 0.0; x < size.width; x += 12) {
      canvas.drawRect(Rect.fromLTWH(x, 3, 6, h), p);
      canvas.drawRect(Rect.fromLTWH(x, size.height - 3 - h, 6, h), p);
    }
  }

  @override
  bool shouldRepaint(SprocketPainter old) => false;
}

/// A blur behind a floating bar (backdrop-filter).
Widget frosted({required Widget child, required BorderRadius radius, double sigma = 10}) => ClipRRect(
      borderRadius: radius,
      child: BackdropFilter(filter: ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma), child: child),
    );
