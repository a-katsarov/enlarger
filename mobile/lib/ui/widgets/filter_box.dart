// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A colour filter's sleeve, of the same family as the films' and the papers' boxes: cardboard in the filter's colour, its
// name and its Wratten number, how many times less light it lets through in the pill, and the band. A round window cut
// through it shows the frame on the enlarger through the gelatin, and the gelatin sheet stands out of the top. No maker's
// name or arrangement: a number is not a likeness. The wet collodion is a glass plate, and only “similar to”; no filter is
// an empty sleeve. The same drawing as the desktop window's (gui/app.css .flt), on a canvas 100 wide. And the words the
// app says of a filter.
import 'package:material_ui/material_ui.dart';

import '../../domain/filters.dart';
import '../l10n.dart';
import '../theme.dart';
import 'board.dart';
import 'similar_to.dart';

const _collodion = 'collodion';

/// The filter's colour: the cardboard's and the gelatin's (null: no filter).
Color filterColour(ColourFilter? f) => switch (f?.key) {
      null => const Color(0xFFE4DED2),
      '8' => const Color(0xFFE5BE22),
      '15' => const Color(0xFFDD9A14),
      '21' => const Color(0xFFDA6C18),
      '25' => const Color(0xFFAC2A22),
      '11' => const Color(0xFF93AC2E),
      '58' => const Color(0xFF1D6540),
      '47' => const Color(0xFF2B4C9C),
      _collodion => const Color(0xFF58536C),
      _ => const Color(0xFF8A8178),
    };

/// Its name alone: “red”; the core's own word for one this version does not know.
String filterColourName(AppLocalizations l, ColourFilter? f) => switch (f?.key) {
      null => l.filterNone,
      '8' => l.filterYellow,
      '15' => l.filterDeepYellow,
      '21' => l.filterOrange,
      '25' => l.filterRed,
      '11' => l.filterYellowGreen,
      '58' => l.filterGreen,
      '47' => l.filterBlue,
      _collodion => l.filterCollodion,
      _ => f!.name,
    };

/// “red 25”, “no filter”, “like wet collodion”.
String filterTitle(AppLocalizations l, ColourFilter? f) => [filterColourName(l, f), f?.number ?? ''].where((s) => s.isNotEmpty).join(' ');

/// In a sentence: “red filter”.
String filterWords(AppLocalizations l, ColourFilter? f) =>
    f == null || f.number.isEmpty ? filterColourName(l, f) : l.filterNamed(filterColourName(l, f));

/// What it does, in a few words ('' for one this version does not know).
String filterSays(AppLocalizations l, ColourFilter? f) => switch (f?.key) {
      null => l.saysFilterNone,
      '8' => l.saysFilterYellow,
      '15' => l.saysFilterDeepYellow,
      '21' => l.saysFilterOrange,
      '25' => l.saysFilterRed,
      '11' => l.saysFilterYellowGreen,
      '58' => l.saysFilterGreen,
      '47' => l.saysFilterBlue,
      _collodion => l.saysFilterCollodion,
      _ => '',
    };

class FilterBox extends StatelessWidget {
  /// Null: no filter.
  final ColourFilter? filter;

  /// The frame shot through this filter, filling the window; null: the gelatin alone.
  final Widget? picture;

  /// Drawn very small, beside words that say the same: only the number and a larger window.
  final bool small;
  const FilterBox(this.filter, {super.key, this.picture, this.small = false});

  /// How far the gelatin sheet stands out of the sleeve.
  static const _out = 7.0;

  /// The sleeve's width to its height, with the sheet.
  static const aspect = Board.w / (_out + Board.face + Board.edge);

  @override
  Widget build(BuildContext context) {
    final f = filter, l = context.l10n;
    final plate = f?.key == _collodion;
    final colour = filterColour(f);
    Color mixed(double part, Color other) => Color.lerp(other, colour, part)!;
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: AspectRatio(
          aspectRatio: aspect,
          child: FittedBox(
            child: SizedBox(
              width: Board.w,
              height: _out + Board.face + Board.edge,
              child: Stack(children: [
                if (f != null)
                  Positioned(
                    left: 14,
                    right: 14,
                    top: 0,
                    height: 16,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: plate ? const Color(0x6BB0BEC4) : colour.withValues(alpha: .62),
                        border: Border(
                            top: plate
                                ? const BorderSide(color: Color(0xFFB9C6CC), width: 1.8)
                                : BorderSide(color: mixed(.55, const Color(0xFFFFFFFF)), width: .9)),
                      ),
                    ),
                  ),
                Positioned(left: 0, right: 0, top: _out, child: Board(color: colour, children: _face(l, plate, mixed(.55, const Color(0xFF000000))))),
              ]),
            ),
          ),
        ),
      ),
    );
  }

  /// The face, in hundredths of the sleeve's width.
  List<Widget> _face(AppLocalizations l, bool plate, Color notch) {
    final f = filter;
    final ink = const {null, '8', '15', '21', '11'}.contains(f?.key) ? const Color(0xFF17100F) : const Color(0xFFFBF4EA);
    TextStyle style(String family, double size, {double spacing = 0, FontWeight weight = FontWeight.w800, Color? color}) =>
        boardText(family, size, color ?? ink, spacing: spacing, weight: weight);
    // a long name is written smaller, on one line
    Widget line(String s, TextStyle st, {required double top, required double height, double side = 7, Alignment at = Alignment.centerLeft}) =>
        Positioned(
          left: side,
          right: side,
          top: top,
          height: height,
          child: FittedBox(fit: BoxFit.scaleDown, alignment: at, child: Text(s.toUpperCase(), maxLines: 1, softWrap: false, style: st)),
        );
    final (first, large) = f == null
        ? (l.filterBoxNone1, l.filterBoxNone2)
        : plate
            ? (l.filterBoxCollodion1, l.filterBoxCollodion2)
            : (filterColourName(l, f), f.number);
    return [
      // the thumb's notch, where the sheet is taken by
      if (f != null)
        Positioned(
          left: 39,
          top: -7,
          width: 22,
          height: 13,
          child: DecoratedBox(decoration: ShapeDecoration(color: notch, shape: const OvalBorder())),
        ),
      if (small)
        line(large, style(F.cond, f == null || f.number.isEmpty ? 20 : 36, spacing: .02), top: 12, height: 34, side: 4, at: Alignment.center)
      else ...[
        if (plate)
          Positioned(left: 7, top: 8, child: SimilarTo(size: 6.8, color: ink.withValues(alpha: .85), padding: EdgeInsets.zero))
        else if (f != null)
          Positioned(left: 7, top: 9, child: Text(l.filterBoxTop.toUpperCase(), maxLines: 1, softWrap: false, style: style(F.sans, 6.2, spacing: .12))),
        if (f != null && f.factor != 1)
          Positioned(
            right: 6,
            top: 7,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 3.4, vertical: 1.3),
              decoration: BoxDecoration(border: Border.all(color: ink, width: .9), borderRadius: BorderRadius.circular(99)),
              child: Text('${f.factor % 1 == 0 ? f.factor.round() : '${f.factor}'.replaceFirst('.', l.decimalMark)}×',
                  maxLines: 1, softWrap: false, style: style(F.mono, 6, weight: FontWeight.w700)),
            ),
          ),
        line(first, style(F.cond, 13, spacing: .02), top: 19, height: 13),
        line(large, style(F.cond, 25, spacing: .02), top: 31, height: 22),
      ],
      Positioned(
        left: small ? 17 : 25,
        top: small ? 50 : 54.5,
        width: small ? 66 : 50,
        height: small ? 66 : 50,
        child: _Window(picture, f == null ? null : filterColour(f).withValues(alpha: plate ? .8 : 1)),
      ),
      Positioned(
        left: 0,
        right: 0,
        bottom: 4.5,
        height: small ? 10 : 12.5,
        child: Container(
          color: const Color(0xFF141110),
          padding: const EdgeInsets.symmetric(horizontal: 7),
          alignment: Alignment.centerLeft,
          child: small
              ? null
              : FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(l.filterBoxBand.toUpperCase(),
                      maxLines: 1, softWrap: false, style: style(F.cond, 6.9, spacing: .05, color: const Color(0xFFF3F1EC))),
                ),
        ),
      ),
    ];
  }
}

/// The round window: the picture through the gelatin, which gives it its hue and leaves its light and dark.
class _Window extends StatelessWidget {
  final Widget? picture;
  final Color? gelatin;
  const _Window(this.picture, this.gelatin);

  // brightness 1.12, then contrast 1.06: the light behind the sleeve
  static const _lit = ColorFilter.matrix([1.187, 0, 0, 0, -7.65, 0, 1.187, 0, 0, -7.65, 0, 0, 1.187, 0, -7.65, 0, 0, 0, 1, 0]);

  @override
  Widget build(BuildContext context) {
    final g = gelatin;
    Widget pic = Stack(fit: StackFit.expand, children: [const ColoredBox(color: Color(0xFF6E6A66)), ?picture]);
    if (g != null) pic = ColorFiltered(colorFilter: ColorFilter.mode(g, BlendMode.color), child: ColorFiltered(colorFilter: _lit, child: pic));
    return DecoratedBox(
      decoration: const BoxDecoration(
        shape: BoxShape.circle,
        boxShadow: [BoxShadow(color: Color(0x47000000), spreadRadius: 2.9), BoxShadow(color: Color(0xFFF4F0E8), spreadRadius: 2.2)],
      ),
      child: ClipOval(
        child: Stack(fit: StackFit.expand, children: [
          pic,
          // the sleeve's own shadow on the gelatin, and a gleam
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: RadialGradient(center: Alignment(0, .07), radius: .54, colors: [Color(0x00000000), Color(0x66000000)], stops: [.9, 1]),
            ),
          ),
          const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0x29FFFFFF), Color(0x00FFFFFF)], stops: [0, .42]),
            ),
          ),
        ]),
      ),
    );
  }
}
