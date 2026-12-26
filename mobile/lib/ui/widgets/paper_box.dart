// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A photographic paper's box: upright, 8 × 10, with its own maker's arrangement, the user's frame printed on that
// paper in its window, and a sticker that folds over the bottom edge. The same drawing as the desktop window's
// (gui/app.css .bx), in the spirit of the makers' packages: words and colours only, no maker's logo or lettering.
// Drawn on a canvas 100 wide and scaled, so it looks the same at any size; the phone's text size does not change
// what is printed on a box. And the words the app says of a paper.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/papers.dart';
import '../l10n.dart';
import '../theme.dart';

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
  const PaperBox(this.paper, {super.key, this.picture, this.white});

  /// The box's width to its height: the face 4:5 and the edge under it.
  static const w = 100.0, face = 125.0, edge = 7.0;
  static const aspect = w / (face + edge);

  @override
  Widget build(BuildContext context) {
    final look = _Look(paper, white ?? paperWhiteOf(paper), picture);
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
                    // the face: the maker's arrangement, light from the top left, a thin bright edge
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 0,
                      height: face,
                      child: ClipRect(
                        child: DecoratedBox(
                          decoration: BoxDecoration(color: ground),
                          child: Stack(fit: StackFit.expand, children: [
                            ...look.face(),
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
                    // the bottom edge, darker, with the sticker folded over it
                    Positioned(
                      left: 0,
                      right: 0,
                      top: face,
                      height: edge,
                      child: DecoratedBox(
                        decoration: BoxDecoration(color: Color.lerp(const Color(0xFF000000), ground, .72)),
                        child: ClipRect(child: Stack(children: look.edge())),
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
}

/// The makers' arrangements, in units of a hundredth of the box's width.
class _Look {
  final Paper p;
  final Color white;
  final Widget? picture;
  _Look(this.p, this.white, this.picture);

  Color get ink => Color(p.box.ink);
  Color get ca => Color(p.box.a);
  Color get cb => Color(p.box.b);
  static const _black = Color(0xFF111111), _paper = Color(0xFFFFFFFF);

  static TextStyle _style(double size, Color color, {double spacing = 0, FontWeight weight = FontWeight.w800, double height = 1}) => TextStyle(
      fontFamily: F.cond,
      fontWeight: weight,
      fontSize: size,
      height: height,
      leadingDistribution: TextLeadingDistribution.even,
      letterSpacing: spacing * size,
      color: color);

  Widget _text(String s, double size, Color color, {double spacing = 0}) =>
      Text(s, maxLines: 1, softWrap: false, overflow: TextOverflow.visible, style: _style(size, color, spacing: spacing));

  Widget _t(String s, double size, {double? left, double? right, double? top, double? bottom, Color? color, double spacing = 0}) =>
      Positioned(left: left, right: right, top: top, bottom: bottom, child: _text(s, size, color ?? ink, spacing: spacing));

  Widget _bar(Color color, {double left = 0, double? right, required double top, double? width, required double height}) =>
      Positioned(left: left, right: width == null ? right ?? 0 : right, top: top, width: width, height: height, child: ColoredBox(color: color));

  /// The picture in the box's window, on the paper's white, with a rim of [rim] of it and a [frame] around.
  Widget _im({required double left, double? right, required double top, double? width, required double height, double rim = 0, double frame = 0, Color frameColor = _black, double turn = 0}) {
    Widget w = DecoratedBox(
      decoration: BoxDecoration(color: white, boxShadow: [
        if (turn != 0) const BoxShadow(color: Color(0x4D000000), offset: Offset(0, 4), blurRadius: 6, spreadRadius: 3),
        if (frame > 0) BoxShadow(color: frameColor, spreadRadius: frame),
        if (rim > 0) BoxShadow(color: white, spreadRadius: rim),
      ]),
      child: ClipRect(clipBehavior: turn == 0 ? Clip.hardEdge : Clip.antiAlias, child: picture ?? const SizedBox.expand()),
    );
    if (turn != 0) w = Transform.rotate(angle: turn * math.pi / 180, child: w);
    return Positioned(left: left, right: right, top: top, width: width, height: height, child: w);
  }

  /// Three thin lines of print, as the small print of a box.
  Widget _fine({required double left, required double right, required double top}) => Positioned(
        left: left,
        right: right,
        top: top,
        height: 5,
        child: Column(mainAxisAlignment: MainAxisAlignment.spaceBetween, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < 3; i++) SizedBox(height: .7, child: ColoredBox(color: ink.withValues(alpha: .38))),
        ]),
      );

  /// Cyan, magenta and yellow: a colour paper.
  Widget _cmy({double? left, double? right, required double bottom}) => Positioned(
        left: left,
        right: right,
        bottom: bottom,
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (i, c) in const [Color(0xFF1FA3C4), Color(0xFFC8348A), Color(0xFFEFC92F)].indexed)
            Container(
              width: 6.4,
              height: 6.4,
              margin: EdgeInsets.only(left: i == 0 ? 0 : 1.6),
              decoration: BoxDecoration(color: c, shape: BoxShape.circle, boxShadow: const [BoxShadow(color: Color(0x8CFFFFFF), spreadRadius: .7)]),
            ),
        ]),
      );

  /// The sticker: [parts] beside each other, each its share, colour and (on the face) its words.
  Widget _label({double? left, double? right, required double width, double? height, required List<(double, Color, Widget?)> parts, bool folded = false}) =>
      Positioned(
        left: left,
        right: right,
        bottom: folded ? null : 0,
        top: folded ? 0 : null,
        width: width,
        height: folded ? PaperBox.edge : height,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (final (share, color, words) in parts)
            Expanded(
              flex: (share * 100).round(),
              child: ColoredBox(
                color: folded ? Color.lerp(const Color(0xFF000000), color, .78)! : color,
                child: folded || words == null
                    ? null
                    : Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: words),
                      ),
              ),
            ),
        ]),
      );

  Widget _lines(List<(String, double, Color)> l) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (i, (s, size, c)) in l.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 1.2), child: _text(s, size, c)),
      ]);

  /// The words of a sticker across the whole box (the yellow Kodak boxes).
  String get _use => p.key == 'kodak-azo' ? 'CONTACT PRINTING' : 'WARM TONE';

  List<Widget> _stickers({required bool folded}) => switch (p.box.layout) {
        'ilf' => [
            _label(left: 15, width: 70, height: 24, folded: folded, parts: [
              (1.9, ca, _lines([(p.box.line1, 6, _paper), (p.box.line2, 9.6, _paper)])),
              (1, cb, null),
            ]),
          ],
        'ksq' => [
            _label(left: 0, width: 100, height: 11, folded: folded, parts: [
              (1, _black, Padding(padding: const EdgeInsets.only(left: 5), child: _text(_use, 6.6, Color(p.box.ground), spacing: .05))),
            ]),
          ],
        'kbk' => [
            _label(right: 0, width: 30, height: 13, folded: folded, parts: [(1, _paper, null), (1, ca, null)]),
          ],
        'agf' => [
            _label(right: 8, width: 50, height: 13, folded: folded, parts: [
              (.5, _black, null),
              (.5, const Color(0xFF8B8B8B), null),
              (2.4, _paper, _text(p.box.line2, 6.6, _black)),
            ]),
          ],
        'fom' => [
            _label(left: 28, width: 72, height: 22, folded: folded, parts: [
              (8, cb, null),
              (64, const Color(0xFFF4F2EE), _lines([(p.box.line1, 9.4, const Color(0xFF1B1A18)), (p.box.line2, 6.4, const Color(0xFF1B1A18))])),
            ]),
          ],
        _ => const [],
      };

  List<Widget> edge() => _stickers(folded: true);

  List<Widget> face() => [
        ...switch (p.box.layout) {
          // Ilford: the maker's name across the whole head, a picture in a black frame
          'ilf' => [
              Positioned(
                left: 7,
                right: 7,
                top: 6,
                height: 28,
                child: FittedBox(fit: BoxFit.fill, child: _text('ILFORD', 28, ink, spacing: -.01)),
              ),
              _fine(left: 7, right: 7, top: 33),
              _im(left: 21, right: 21, top: 44, height: 44, rim: 1.6, frame: 3.6),
            ],
          // Kodak, the yellow box with its square: the print in the square, the name big below
          'ksq' => [
              _t('Kodak', 11, left: 9, top: 8, color: ca),
              _bar(ca, left: 9, top: 23, width: 66, height: 58),
              _im(left: 14, top: 28, width: 56, height: 40, rim: 1.2),
              _t('PAPER', 6.4, left: 14, top: 72.5, color: _paper, spacing: .04),
              _t(p.box.line1, 21, left: 9, top: 86.5, spacing: -.01),
              _t(p.box.line2, 20, right: 8, top: 87, color: ca),
            ],
          // Polymax and Ektacolor: a dark head with the maker, a line, the picture almost edge to edge
          'kbk' => [
              _bar(ca, top: 0, height: 32),
              _t('Kodak', 13, left: 8, top: 6.5, color: cb),
              _t('PROFESSIONAL', 6.4, left: 8, top: 21, color: Color(p.box.ground), spacing: .17),
              _bar(ca, top: 34, height: 1.6),
              _im(left: 8, right: 8, top: 41, height: 50, rim: 1.4),
              _t(p.box.line1, 16, left: 8, top: 97),
              _t(p.box.line2, 8, left: 8, top: 113, spacing: .1),
            ],
          // Agfa: red, a white head, the print thrown on it at an angle
          'agf' => [
              _bar(_paper, top: 0, height: 24),
              _t('AGFA', 20, left: 7, top: 3, color: _black, spacing: .03),
              _t(p.box.line1, 14.5, left: 7, top: 29, spacing: .01),
              _im(left: 17, top: 53, width: 66, height: 45, rim: 1.4, frame: 4, frameColor: const Color(0xFF161412), turn: -7),
            ],
          // Foma: dark blue, everything on the middle line, two thin lines
          'fom' => [
              Positioned(left: 0, right: 0, top: 9, child: Center(child: _text('FOMA', 25, ink, spacing: .05))),
              _fine(left: 26, right: 26, top: 37),
              _bar(_paper, top: 46, height: .85),
              _bar(ca, top: 47.7, height: .9),
              _im(left: 22, right: 22, top: 55, height: 38, rim: 1.5),
            ],
          // Kodak Endura: golden, the picture large, a slanted band in the paper's own colour
          'ken' => [
              _t('Kodak', 12, left: 7, top: 7, color: const Color(0xFFC8102E)),
              _t('Professional', 9.6, left: 42, top: 8.6, color: ink.withValues(alpha: .72)),
              _im(left: 0, right: 0, top: 24, height: 66),
              Positioned(
                left: -4,
                right: -4,
                top: 80,
                height: 31,
                child: Transform.rotate(
                  angle: -7 * math.pi / 180,
                  child: ColoredBox(
                    color: ca,
                    child: Padding(
                      padding: const EdgeInsets.only(left: 11),
                      child: Align(alignment: Alignment.centerLeft, child: _text(p.box.line1, 21, _paper)),
                    ),
                  ),
                ),
              ),
              _t(p.box.line2, 8.6, right: 7, bottom: 5, spacing: .1),
              _cmy(left: 7, bottom: 5.5),
            ],
          // Fujifilm: white with a green pillar, the name running up it
          'fuj' => [
              _bar(ca, top: 0, width: 27, height: PaperBox.face),
              Positioned(left: 0, width: 27, bottom: 8, child: Center(child: RotatedBox(quarterTurns: 3, child: _text('FUJIFILM', 17, _paper, spacing: .02)))),
              _im(left: 34, right: 6, top: 9, height: 62),
              _t(p.box.line1, 15.5, left: 34, top: 79),
              Positioned(left: 34, width: 50, top: 97, child: Text(p.box.line2, style: _style(8.2, ink, height: 1.15))),
              _cmy(right: 6, bottom: 6),
            ],
          // a paper of a maker this version has no arrangement for
          _ => [
              _t(p.brand, 13, left: 8, top: 8),
              _im(left: 8, right: 8, top: 28, height: 58, rim: 1.4),
              Positioned(left: 8, right: 8, top: 94, child: Text(p.name, maxLines: 2, style: _style(12, ink))),
            ],
        },
        ..._stickers(folded: false),
      ];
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
