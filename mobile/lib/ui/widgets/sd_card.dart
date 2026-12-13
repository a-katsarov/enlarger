// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The start screen's card (SdCard.dc.html): the SD card in the icon's colours going into its slot, again
// and again while the app waits for a card; [inside] holds it in the slot (the card is being read).
import 'package:material_ui/material_ui.dart';

import 'icons.dart';

class SdCard extends StatefulWidget {
  final double width;
  final bool inside;

  /// What a screen reader says about it.
  final String label;
  const SdCard({super.key, this.width = 240, this.inside = false, this.label = ''});

  @override
  State<SdCard> createState() => _SdCardState();
}

class _SdCardState extends State<SdCard> with SingleTickerProviderStateMixin {
  late final AnimationController _a = AnimationController(vsync: this, duration: const Duration(milliseconds: 3200));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SdCard old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = widget.inside || (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    if (still) {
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

  /// @keyframes sdCardIn: from 14 above, in by 55 %, held to 80 %, then fading out in the slot.
  static (double, double) _at(double t) {
    final c = const Cubic(.45, 0, .25, 1).transform(t);
    double lerp(double a, double b, double k) => a + (b - a) * k;
    if (c < .15) return (lerp(-14, 22, c / .55), c / .15);
    if (c < .55) return (lerp(-14, 22, c / .55), 1);
    if (c < .8) return (22, 1);
    return (22, 1 - (c - .8) / .2);
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width, h = w * 230 / 300;
    return Semantics(
      image: true,
      label: widget.label,
      child: SizedBox(
        width: w,
        height: h,
        child: AnimatedBuilder(
          animation: _a,
          builder: (context, _) {
            final (dy, o) = widget.inside || !_a.isAnimating ? (22.0, 1.0) : _at(_a.value);
            return CustomPaint(painter: _SdPainter(dy, o.clamp(0, 1)));
          },
        ),
      ),
    );
  }
}

class _SdPainter extends CustomPainter {
  final double dy;
  final double opacity;
  _SdPainter(this.dy, this.opacity);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 300);
    // the shadow under it all (drop-shadow 0 30px 40px)
    canvas.drawOval(const Rect.fromLTWH(50, 200, 200, 12), Paint()..color = const Color(0x73000000));
    canvas.save();
    canvas.clipRect(const Rect.fromLTWH(0, 0, 300, 175));
    canvas.translate(0, dy);
    if (opacity < 1) canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, opacity));
    paintSdCard(canvas);
    if (opacity < 1) canvas.restore();
    canvas.restore();
    final slot = RRect.fromRectAndRadius(const Rect.fromLTWH(70, 168, 160, 14), const Radius.circular(7));
    canvas.drawRRect(slot, Paint()..color = const Color(0xFF1A1614));
    canvas.drawRRect(
        slot,
        Paint()
          ..color = const Color(0xFF3A3430)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
    canvas.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(96, 173, 108, 4), const Radius.circular(2)), Paint()..color = Colors.black);
  }

  @override
  bool shouldRepaint(_SdPainter old) => old.dy != dy || old.opacity != opacity;
}
