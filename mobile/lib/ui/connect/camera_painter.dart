// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The card going into its slot, in the icon's colours, with its aperture on the label (app.js CAMERA): it
// slides in over and over while the app waits, and stays in while the card is read.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

class CameraSlot extends StatefulWidget {
  /// The card is in (being read): no animation.
  final bool cardIn;
  final double width;
  const CameraSlot({super.key, this.cardIn = false, this.width = 300});

  @override
  State<CameraSlot> createState() => _CameraSlotState();
}

class _CameraSlotState extends State<CameraSlot> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(CameraSlot old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    if (widget.cardIn || (MediaQuery.maybeDisableAnimationsOf(context) ?? false)) {
      _a.stop();
    } else if (!_a.isAnimating) {
      _a.repeat();
    }
  }

  @override
  void dispose() {
    _a.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.width,
      height: widget.width * 230 / 300,
      child: AnimatedBuilder(
        animation: _a,
        builder: (context, _) => CustomPaint(painter: _CameraPainter(widget.cardIn ? null : _a.value)),
      ),
    );
  }
}

class _CameraPainter extends CustomPainter {
  /// Where the card is in its loop (null: in the slot).
  final double? t;
  _CameraPainter(this.t);

  // keyframes card-in: 0% y-14 op0, 15% op1, 55-80% y22 op1, 100% y22 op0; cubic-bezier(.45,0,.25,1)
  (double, double) _pose() {
    final v = t;
    if (v == null) return (22, 1);
    double ease(double x) => const Cubic(.45, 0, .25, 1).transform(x.clamp(0, 1));
    double y, op;
    if (v < .55) {
      y = -14 + 36 * ease(v / .55);
    } else {
      y = 22;
    }
    if (v < .15) {
      op = ease(v / .15);
    } else if (v < .8) {
      op = 1;
    } else {
      op = 1 - ease((v - .8) / .2);
    }
    return (y, op);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 300;
    canvas.scale(s);
    final (dy, op) = _pose();
    const ink = Color(0xFF1A1614);

    // the card, clipped above the slot
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 300, 175));
    canvas.translate(0, dy);
    canvas.saveLayer(const Rect.fromLTWH(0, -60, 300, 300), Paint()..color = Color.fromRGBO(0, 0, 0, op));
    final card = Path()
      ..moveTo(112, 20)
      ..lineTo(188, 20)
      ..arcToPoint(const Offset(196, 28), radius: const Radius.circular(8))
      ..lineTo(196, 140)
      ..lineTo(178, 158)
      ..lineTo(112, 158)
      ..arcToPoint(const Offset(104, 150), radius: const Radius.circular(8))
      ..lineTo(104, 28)
      ..arcToPoint(const Offset(112, 20), radius: const Radius.circular(8))
      ..close();
    canvas.drawPath(card, Paint()..color = const Color(0xFFE9E2D6));
    final contacts = Paint()..color = ink;
    for (var i = 0; i < 5; i++) {
      canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(116.0 + i * 12, 128, 7, 20), const Radius.circular(2)), contacts);
    }
    // the aperture on the label
    canvas.save();
    canvas.translate(0, -36);
    const c = Offset(150, 108);
    canvas.drawCircle(c, 30, Paint()..color = ink);
    canvas.drawCircle(c, 25, Paint()..color = const Color(0xFFD63A26));
    canvas.save();
    canvas.clipPath(Path()..addOval(Rect.fromCircle(center: c, radius: 25)));
    final blade = Paint()
      ..color = ink
      ..strokeWidth = 2.2;
    const lines = [
      [150.0, 97.0, 196.4, 123.8],
      [159.5, 102.5, 159.5, 156.1],
      [159.5, 113.5, 113.1, 140.3],
      [150.0, 119.0, 103.6, 92.2],
      [140.5, 113.5, 140.5, 59.9],
      [140.5, 102.5, 186.9, 75.7],
    ];
    for (final l in lines) {
      canvas.drawLine(Offset(l[0], l[1]), Offset(l[2], l[3]), blade);
    }
    canvas.restore();
    final hex = Path();
    for (var i = 0; i < 6; i++) {
      final a = -math.pi / 2 + i * math.pi / 3;
      final p = Offset(150 + 11 * math.cos(a), 108 + 11 * math.sin(a));
      i == 0 ? hex.moveTo(p.dx, p.dy) : hex.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(hex..close(), Paint()..color = ink);
    canvas.restore();
    canvas.restore(); // layer
    canvas.restore(); // clip

    // the slot
    final slot = RRect.fromRectAndRadius(const Rect.fromLTWH(70, 168, 160, 14), const Radius.circular(7));
    canvas.drawRRect(slot, Paint()..color = ink);
    canvas.drawRRect(
        slot,
        Paint()
          ..color = const Color(0xFF3A3430)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(96, 173, 108, 4), const Radius.circular(2)), Paint()..color = Colors.black);
    canvas.drawOval(
        Rect.fromCenter(center: const Offset(150, 206), width: 200, height: 12),
        Paint()
          ..color = Colors.black.withValues(alpha: .45)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
  }

  @override
  bool shouldRepaint(_CameraPainter old) => old.t != t;
}
