// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A photographic paper's box: upright, 8 × 10, one package of our own for every paper, laid out as the films' boxes are:
// “similar to”, the maker, the paper's name in two lines, the user's frame printed on that paper in its window, and a
// band with the kind of paper. Its colours recall the maker's; there is no maker's logo, lettering or arrangement. The
// same drawing as the desktop window's (gui/app.css .pp-box). Drawn on a canvas 100 wide and scaled, so it looks the
// same at any size; the phone's text size does not change what is printed on a box. And the words the app says of a paper.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/papers.dart';
import '../l10n.dart';
import '../theme.dart';
import 'similar_to.dart';

/// The bare white of a paper, without its tones from the core.
Color paperWhiteOf(Paper p) => switch (p.white) {
      'cream' => const Color(0xFFFAEFE0),
      'warm' => const Color(0xFFF7F2ED),
      _ => p.kind == PaperKind.colour ? const Color(0xFFEEEEEE) : const Color(0xFFF3F3F3),
    };

/// What the app says of a paper, in a few words ('' for one this version does not know).
String paperSays(AppLocalizations l, Paper p) => switch (p.key) {
      'ilford-multigrade-iv-rc' => l.saysMultigradeIvRc,
      'ilford-multigrade-fb-classic' => l.saysMultigradeFbClassic,
      'ilford-multigrade-fb-warmtone' => l.saysMultigradeFbWarmtone,
      'ilford-multigrade-rc-cooltone' => l.saysMultigradeRcCooltone,
      'kodak-polymax-fine-art' => l.saysPolymaxFineArt,
      'kodak-azo' => l.saysAzo,
      'kodak-ektalure' => l.saysEktalure,
      'agfa-multicontrast-classic' => l.saysMulticontrastClassic,
      'foma-fomabrom-variant' => l.saysFomabromVariant,
      'kodak-portra-endura' => l.saysPortraEndura,
      'kodak-supra-endura' => l.saysSupraEndura,
      'kodak-endura-premier' => l.saysEnduraPremier,
      'kodak-ektacolor-edge' => l.saysEktacolorEdge,
      'fujifilm-fujiflex' => l.saysFujiflex,
      _ => '',
    };

String paperSurface(AppLocalizations l, Paper p) => switch (p.surface) {
      'gloss' => l.surfaceGloss,
      'gloss_fibre' => l.surfaceGlossFibre,
      'lustre_fibre' => l.surfaceLustreFibre,
      'supergloss' => l.surfaceSupergloss,
      _ => '',
    };

String paperToneWord(AppLocalizations l, Paper p) => switch (p.tone) {
      'neutral' => l.toneNeutral,
      'warm' => l.toneWarm,
      'cool' => l.toneCool,
      'brown' => l.toneBrown,
      _ => '',
    };

String paperWhiteWord(AppLocalizations l, Paper p) => switch (p.white) {
      'white' => l.whitePure,
      'warm' => l.whiteWarm,
      'cream' => l.whiteCream,
      _ => '',
    };

class PaperBox extends StatelessWidget {
  final Paper paper;

  /// The frame printed on this paper, filling its window; null: the bare paper.
  final Widget? picture;

  /// The paper's white, when its tones are known.
  final Color? white;

  /// Drawn very small, beside words that say the same: without what could not be read (“similar to”, the mark).
  final bool small;
  const PaperBox(this.paper, {super.key, this.picture, this.white, this.small = false});

  /// The box's width to its height: the face 4:5 and the edge under it.
  static const w = 100.0, face = 125.0, edge = 7.0;
  static const aspect = w / (face + edge);

  @override
  Widget build(BuildContext context) {
    final ground = Color(paper.box.ground);
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: AspectRatio(
          aspectRatio: aspect,
          child: FittedBox(
            child: SizedBox(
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
                          decoration: BoxDecoration(color: ground),
                          child: Stack(fit: StackFit.expand, children: [
                            ..._face(context.l10n),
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
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Color.lerp(const Color(0xFF000000), ground, .72)),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The face, in units of a hundredth of the box's width.
  List<Widget> _face(AppLocalizations l) {
    final b = paper.box;
    final ink = Color(b.ink);
    TextStyle style(String family, double size, {double spacing = 0, FontWeight weight = FontWeight.w800, Color? color}) => TextStyle(
        fontFamily: family,
        fontWeight: weight,
        fontSize: size,
        height: 1,
        leadingDistribution: TextLeadingDistribution.even,
        letterSpacing: spacing * size,
        color: color ?? ink);
    // a long name is written smaller, on one line
    Widget line(String s, TextStyle st, {required double top, required double height, double right = 5}) => Positioned(
          left: 7,
          right: right,
          top: top,
          height: height,
          child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(s, maxLines: 1, softWrap: false, style: st)),
        );
    final two = b.line2.isEmpty ? paper.name.toUpperCase() : b.line2;
    return [
      if (!small)
        Positioned(
          left: 7,
          top: 5.6,
          child: SimilarTo(size: 6.8, color: ink.withValues(alpha: .85), padding: EdgeInsets.zero),
        ),
      line(paper.brand.toUpperCase(), style(F.sans, 6.4, spacing: .18), top: 14, height: 7.4, right: small ? 5 : 30),
      if (!small && b.mark.isNotEmpty)
        Positioned(
          right: 6,
          top: 6.5,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 3.4, vertical: 1.5),
            decoration: BoxDecoration(border: Border.all(color: ink, width: .9), borderRadius: BorderRadius.circular(99)),
            child: Text(b.mark, maxLines: 1, softWrap: false, style: style(F.mono, 6.2, weight: FontWeight.w700)),
          ),
        ),
      if (b.line1.isNotEmpty) line(b.line1, style(F.cond, 9.6, spacing: .02), top: 24, height: 10.4),
      line(two, style(F.cond, 18.5), top: 34, height: 18.5),
      // the frame printed on this paper, with a rim of its white
      Positioned(
        left: 7,
        right: 7,
        top: 55.5,
        height: 47,
        child: DecoratedBox(
          decoration: BoxDecoration(
              color: white ?? paperWhiteOf(paper), boxShadow: [BoxShadow(color: white ?? paperWhiteOf(paper), spreadRadius: 1.3)]),
          child: ClipRect(child: picture ?? const SizedBox.expand()),
        ),
      ),
      Positioned(
        left: 0,
        right: 0,
        top: face - 17,
        height: 12.5,
        child: Container(
          color: Color(b.band),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.centerLeft,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text((paper.kind == PaperKind.mono ? l.paperBandMono : l.paperBandColour).toUpperCase(),
                maxLines: 1, softWrap: false, style: style(F.cond, 6.9, spacing: .05, color: Color(b.bandInk))),
          ),
        ),
      ),
    ];
  }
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
