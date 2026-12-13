// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A 35 mm canister for a film stock, drawn from its colours (gui/canister.js): no maker's artwork, only its
// name.
import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../theme.dart';

// body, band (label stripe), ink on the band, ink of the number
final _looks = <(RegExp, List<int>)>[
  (RegExp(r'^portra'), [0xece6da, 0xe7a032, 0x1d1a16, 0x1d1a16]),
  (RegExp(r'^ektar'), [0x8f1d2b, 0xf2b533, 0x1d1a16, 0xf8e9c9]),
  (RegExp(r'^gold'), [0xf2b533, 0xc3272b, 0xfff4dc, 0x1d1a16]),
  (RegExp(r'^(tmax|trix)'), [0xf2b533, 0x1b1a18, 0xf2b533, 0x1b1a18]),
  (RegExp(r'^kodachrome'), [0xf2b533, 0xc3272b, 0xfff4dc, 0x1b1a18]),
  (RegExp(r'^(e100|elitechrome|extracolor)'), [0x1e3f7c, 0xf2b533, 0x1b1a18, 0xf8e9c9]),
  (RegExp(r'^elite'), [0xd79b2a, 0xa8231f, 0xfff4dc, 0x1b1a18]),
  (RegExp(r'^bw400cn'), [0x24221f, 0xf2b533, 0x1b1a18, 0xf2b533]),
  (RegExp(r'^hie'), [0x5e1a1a, 0x1b1a18, 0xe9d3c9, 0xf3e3da]),
  (RegExp(r'^(superia|xtra)'), [0x1e7a46, 0xf4f1ea, 0x1e7a46, 0xf4f1ea]),
  (RegExp(r'^velvia'), [0x4d2d7a, 0xf4f1ea, 0x4d2d7a, 0xf4f1ea]),
  (RegExp(r'^provia'), [0x245aa8, 0xf4f1ea, 0x245aa8, 0xf4f1ea]),
  (RegExp(r'^astia'), [0xb8507f, 0xf4f1ea, 0xb8507f, 0xf4f1ea]),
  (RegExp(r'^sensia'), [0xd1532a, 0xf4f1ea, 0xd1532a, 0xf4f1ea]),
  (RegExp(r'^pro\d'), [0xe9ece6, 0x1e7a46, 0xf4f1ea, 0x1e7a46]),
  (RegExp(r'^reala'), [0x2b6bb3, 0xf4f1ea, 0x2b6bb3, 0xf4f1ea]),
  (RegExp(r'^acros'), [0x2a2927, 0x1e7a46, 0xf4f1ea, 0xe9e5dc]),
  (RegExp(r'^neopan'), [0x2a2927, 0x8a1f3a, 0xf4f1ea, 0xe9e5dc]),
  (RegExp(r'^cinestill800'), [0x2b1c1a, 0xd93c2a, 0xfff1e8, 0xf3e3da]),
  (RegExp(r'^cinestill400'), [0x1c2626, 0x2a8a8a, 0xeefcfa, 0xe3f0ee]),
  (RegExp(r'^xp2'), [0xe8e3d8, 0xc3272b, 0xf4f1ea, 0x1b1a18]),
  (RegExp(r'^(hp5|hps|fp4|panf|delta)'), [0xf4f1ea, 0x1b1a18, 0xf4f1ea, 0x1b1a18]),
  (RegExp(r'^apx'), [0x1b3f8a, 0xf4f1ea, 0x1b3f8a, 0xf4f1ea]),
  (RegExp(r'^(vista|ultra|precisa)'), [0xc8202e, 0xf4f1ea, 0xc8202e, 0xf4f1ea]),
  (RegExp(r'^(retro|ortho|ir400)'), [0x1b2a3b, 0xc62828, 0xf4f1ea, 0xe7edf3]),
  (RegExp(r'^redscale'), [0x7d1717, 0xe2463a, 0xfff1e8, 0xf8e0d8]),
  (RegExp(r'^(xproslide|superia200xpro|elite100xpro)'), [0xe2463a, 0x1b1a18, 0xf4f1ea, 0xfff1e8]),
];

/// A film's colours on its canister: body, band, ink on the band, ink of the number.
List<Color> canisterColors(String key) => _look(key);

List<Color> _look(String key) {
  for (final (re, c) in _looks) {
    if (re.hasMatch(key)) return [for (final v in c) Color(0xFF000000 | v)];
  }
  return const [Color(0xFF8A8178), Color(0xFF1B1A18), Color(0xFFEFE9E1), Color(0xFF1B1A18)];
}

/// The word on the band: the film's name without its speed.
String _word(String name) {
  var w = name.replaceAll(RegExp(r'\b\d{2,4}\b'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (w.isEmpty) w = name;
  if (w.length > 9) w = w.split(' ').first;
  w = w.toUpperCase();
  return w.length > 10 ? w.substring(0, 10) : w;
}

/// What a canister shows: the film if known, else the key from the roll's log.
class CanisterLook {
  final String key;
  final String brand;
  final String name;
  final String iso;
  const CanisterLook(this.key, this.brand, this.name, this.iso);

  factory CanisterLook.of(Film? f, String fallbackKey) =>
      f == null ? CanisterLook(fallbackKey, '', fallbackKey, '?') : CanisterLook(f.key, f.brand, f.name, '${f.iso}');
}

class Canister extends StatelessWidget {
  final CanisterLook look;
  final bool leader;
  final double height;
  const Canister(this.look, {super.key, this.leader = true, this.height = 120});

  @override
  Widget build(BuildContext context) {
    final w = height * (leader ? 84 : 66) / 104;
    return SizedBox(
      width: w,
      height: height,
      child: CustomPaint(painter: _CanisterPainter(look, leader)),
    );
  }
}

class _CanisterPainter extends CustomPainter {
  final CanisterLook look;
  final bool leader;
  _CanisterPainter(this.look, this.leader);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.height / 104;
    canvas.save();
    canvas.scale(s);
    // the drop shadow under it (filter: drop-shadow)
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(9, 22, 46, 76), const Radius.circular(6)),
      Paint()
        ..color = Colors.black.withValues(alpha: .5)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    final c = _look(look.key);
    final body = c[0], band = c[1], bandInk = c[2], numInk = c[3];
    final metal = const LinearGradient(colors: [Color(0xFF5D5A56), Color(0xFFD9D6D1), Color(0xFF9C9893), Color(0xFF3E3C39)], stops: [0, .3, .55, 1]);
    Paint metalPaint(Rect r) => Paint()..shader = metal.createShader(r);
    RRect rr(double x, double y, double w, double h, double r) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, w, h), Radius.circular(r));

    if (leader) {
      canvas.drawRRect(rr(56, 46, 24, 22, 1.5), Paint()..color = const Color(0xFF3A2A1E));
      final hole = Paint()..color = const Color(0xFF120C08);
      for (var i = 0; i < 4; i++) {
        canvas.drawRRect(rr(58 + i * 5.5, 48, 3, 3, .6), hole);
        canvas.drawRRect(rr(58 + i * 5.5, 63, 3, 3, .6), hole);
      }
    }
    final knob = const Rect.fromLTWH(24, 2, 14, 7);
    canvas.drawRRect(RRect.fromRectAndRadius(knob, const Radius.circular(2)), metalPaint(knob));
    final cap = const Rect.fromLTWH(5, 8, 52, 8);
    canvas.drawRRect(RRect.fromRectAndRadius(cap, const Radius.circular(3)), metalPaint(cap));
    final bodyR = rr(7, 15, 48, 76, 3);
    canvas.drawRRect(bodyR, Paint()..color = body);
    canvas.save();
    canvas.clipRRect(bodyR);
    canvas.drawRect(const Rect.fromLTWH(7, 34, 48, 15), Paint()..color = band);
    canvas.restore();

    void text(String t, double y, double fs, Color color, {double opacity = 1, double spacing = 0}) {
      if (t.isEmpty) return;
      final tp = TextPainter(
        text: TextSpan(
          text: t,
          style: TextStyle(
              fontFamily: F.sans, fontWeight: FontWeight.w700, fontSize: fs, letterSpacing: spacing, color: color.withValues(alpha: opacity)),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 1,
      )..layout();
      final base = tp.computeDistanceToActualBaseline(TextBaseline.alphabetic);
      // keep wide words inside the body
      final scale = tp.width > 46 ? 46 / tp.width : 1.0;
      canvas.save();
      canvas.translate(31, y);
      canvas.scale(scale, 1);
      tp.paint(canvas, Offset(-tp.width / 2, -base));
      canvas.restore();
    }

    final w = _word(look.name);
    text(look.brand, 27, 4.6, numInk, opacity: .85, spacing: .6);
    text(w, 44.6, w.length > 7 ? 7 : 8.5, bandInk, spacing: .5);
    text(look.iso, 72, look.iso.length > 3 ? 15 : 19, numInk);

    // the light on the round body
    canvas.drawRRect(
      bodyR,
      Paint()
        ..shader = const LinearGradient(colors: [
          Color(0x61000000),
          Color(0x38FFFFFF),
          Color(0x00FFFFFF),
          Color(0x2E000000),
          Color(0x73000000),
        ], stops: [0, .22, .45, .85, 1])
            .createShader(const Rect.fromLTWH(7, 15, 48, 76)),
    );
    final bottom = const Rect.fromLTWH(5, 89, 52, 8);
    canvas.drawRRect(RRect.fromRectAndRadius(bottom, const Radius.circular(3)), metalPaint(bottom));
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CanisterPainter old) => old.look.key != look.key || old.look.name != look.name || old.leader != leader;
}
