// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The lid of a film's box (style A2 of “Rolls: proposals”, R1b-box-band.dc.html): the maker, the film's
// short name, its speed large, and a band across it with the kind of film · 135-N · ISO n/n°. Drawn in
// the box's colours, with no maker's logo or lettering. Wherever there is a roll or a film: the roll on
// the enlarger, the list of rolls, the choice of film.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../domain/films.dart';
import '../../domain/profiles.dart';
import '../l10n.dart';
import '../theme.dart';
import '../ui_state.dart';
import 'canister.dart';

/// A box's colours: lid, ink on the lid, band, ink on the band.
class BoxColors {
  final Color lid;
  final Color ink;
  final Color band;
  final Color bandInk;
  const BoxColors(this.lid, this.ink, this.band, this.bandInk);
}

// the mock-ups' boxes (B4, R1b); other films take their canister's colours
final _boxes = <(RegExp, BoxColors)>[
  (RegExp(r'^portra'), const BoxColors(Color(0xFFE9B949), Color(0xFF1A1410), Color(0xFFC8102E), Color(0xFFFFF4E8))),
  (RegExp(r'^ektar'), const BoxColors(Color(0xFFB3262A), Color(0xFFFFF4E8), Color(0xFFE9B949), Color(0xFF1A1410))),
  (RegExp(r'^gold'), const BoxColors(Color(0xFFF2B233), Color(0xFF1A1410), Color(0xFFB3262A), Color(0xFFFFF4E8))),
  (RegExp(r'^superia'), const BoxColors(Color(0xFF1E7A46), Color(0xFFF4FFF6), Color(0xFFD7263D), Color(0xFFFFFFFF))),
  (RegExp(r'^cinestill'), const BoxColors(Color(0xFF1C1A1A), Color(0xFFF5E9DA), Color(0xFFE23B2E), Color(0xFFFFFFFF))),
  (RegExp(r'^velvia'), const BoxColors(Color(0xFF123B2A), Color(0xFFE9F6EE), Color(0xFF7FC69A), Color(0xFF0E2A1E))),
  (RegExp(r'^hp5'), const BoxColors(Color(0xFFEEEAE2), Color(0xFF111111), Color(0xFF111111), Color(0xFFEEEAE2))),
  (RegExp(r'^tmax'), const BoxColors(Color(0xFFF2C230), Color(0xFF111111), Color(0xFF111111), Color(0xFFF2C230))),
  (RegExp(r'^e100'), const BoxColors(Color(0xFF2B4E9B), Color(0xFFF2F6FF), Color(0xFFE9B949), Color(0xFF14213D))),
];

/// The colours of [key]'s box, an own profile's too (the colours it was given).
BoxColors boxColorsIn(BuildContext context, String key) {
  if (FilmProfile.isProfile(key)) {
    final p = Ui.maybeOf(context)?.c.profile(key);
    if (p != null) return BoxColors(Color(p.lid), Color(p.ink), Color(p.band), Color(p.bandInk));
  }
  return boxColors(key);
}

/// The colours of a stock film's box.
BoxColors boxColors(String key) {
  for (final (re, c) in _boxes) {
    if (re.hasMatch(key)) return c;
  }
  final c = canisterColors(key);
  return BoxColors(c[0], c[3], c[1], c[2]);
}

/// Boxes to give an own profile: the mock-ups' and a few more.
List<BoxColors> get boxPalette => [
      for (final (_, c) in _boxes) c,
      const BoxColors(Color(0xFF2B2B2E), Color(0xFFF2E2DC), Color(0xFFE0402F), Color(0xFFFFFFFF)),
      const BoxColors(Color(0xFFEEEAE2), Color(0xFF1A1410), Color(0xFF2B4E9B), Color(0xFFFFFFFF)),
      const BoxColors(Color(0xFF5E1A1A), Color(0xFFF3E3DA), Color(0xFF1B1A18), Color(0xFFE9D3C9)),
      const BoxColors(Color(0xFF4D2D7A), Color(0xFFF4F1EA), Color(0xFFF2B533), Color(0xFF1B1A18)),
    ];

/// A film for the film choice's sections; own: the own profiles.
enum FilmGroup { all, colour, slide, mono, cinema, own }

/// The films of [g] (cinema: CineStill's motion picture stocks, which are colour negatives too).
bool inGroup(Film f, FilmGroup g) => switch (g) {
      FilmGroup.all => true,
      FilmGroup.colour => f.kind == FilmKind.negative,
      FilmGroup.slide => f.kind == FilmKind.slide || f.kind == FilmKind.cross,
      FilmGroup.mono => f.kind == FilmKind.mono,
      FilmGroup.cinema => isCinema(f),
      FilmGroup.own => FilmProfile.isProfile(f.key),
    };

bool isCinema(Film f) => f.brand.toUpperCase() == 'CINESTILL';

/// The film's name on the lid: without its speed ('Portra 400' -> 'PORTRA', 'T-MAX P3200' -> 'T-MAX P').
String boxName(Film f) {
  final iso = '${f.iso}';
  final words = <String>[];
  for (final w in f.name.split(RegExp(r'\s+'))) {
    if (w == iso) continue;
    words.add(w.length > iso.length && w.endsWith(iso) && iso != '0' ? w.substring(0, w.length - iso.length) : w);
  }
  final out = words.where((w) => w.isNotEmpty).join(' ');
  return (out.isEmpty ? f.name : out).toUpperCase();
}

/// DIN degrees of an ISO speed (ISO 400/27°).
int din(int iso) => iso <= 0 ? 0 : (10 * math.log(iso) / math.ln10 + 1).round();

/// The kind of film on the band (an own profile: “own · its base's kind”).
String boxKind(AppLocalizations l, Film f) {
  if (FilmProfile.isProfile(f.key)) return '${l.boxKindOwn} · ${_stockKind(l, f)}';
  return _stockKind(l, f);
}

String _stockKind(AppLocalizations l, Film f) {
  if (isCinema(f)) return l.boxKindCinema;
  return switch (f.kind) {
    FilmKind.mono => l.boxKindMono,
    FilmKind.cross => l.boxKindCross,
    FilmKind.slide => l.boxKindSlide,
    FilmKind.negative => l.boxKindNegative,
  };
}

/// The process on the chip: C-41, E-6, K-14, X-PRO, B&W.
String boxProcess(AppLocalizations l, Film f) => f.process == 'B&W' ? l.kindMono : f.process;

/// The band's text: kind · 135-N · ISO n/n° (no 135-N in the choice of film).
String bandText(AppLocalizations l, Film f, {int? exposures}) => [
      boxKind(l, f),
      if (exposures != null && exposures > 0) '135-$exposures',
      if (f.iso > 0) 'ISO ${f.iso}/${din(f.iso)}°',
    ].join(' · ');

/// The lid: [film] (or, for a film the darkroom does not know, the key from the roll's log). [top] is the
/// maker's line on the left; [tags] go on the right of it (“in the camera”, the process, “3 rolls ▾”).
class FilmBox extends StatelessWidget {
  final Film? film;
  final String filmKey;
  final String top;
  final List<Widget> tags;
  final int? exposures;
  final double height;

  /// A thin red ring around it: the film chosen.
  final bool chosen;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final String? semanticLabel;

  /// Colours of its own (an own profile being made).
  final BoxColors? colors;
  const FilmBox({
    super.key,
    required this.film,
    required this.filmKey,
    required this.top,
    this.tags = const [],
    this.exposures,
    this.height = 106,
    this.chosen = false,
    this.onTap,
    this.onLongPress,
    this.semanticLabel,
    this.colors,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final f = film;
    final c = colors ?? boxColorsIn(context, f?.key ?? filmKey);
    const cond = TextStyle(fontFamily: F.cond, fontWeight: FontWeight.w800, height: 1);
    final name = f != null ? boxName(f) : filmKey.toUpperCase();
    final iso = f != null && f.iso > 0 ? '${f.iso}' : '?';
    final band = f != null ? bandText(l, f, exposures: exposures) : l.unknownFilm.toUpperCase();
    // printed cardboard (variant Б): nearly square corners, light from the top left, a fine paper grain, a thin edge
    final radius = BorderRadius.circular(3);
    Widget box = Container(
      height: height,
      decoration: BoxDecoration(
        color: c.lid,
        borderRadius: radius,
        boxShadow: const [BoxShadow(color: Color(0x8C000000), offset: Offset(0, 3), blurRadius: 6)],
      ),
      foregroundDecoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: const Color(0x4D000000)),
        gradient: const LinearGradient(
          begin: Alignment(-.36, -1),
          end: Alignment(.36, 1),
          colors: [Color(0x33FFFFFF), Color(0x00FFFFFF), Color(0x00000000), Color(0x3D000000)],
          stops: [0, .38, .60, 1],
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 9, 12, 0),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 18,
              child: Row(children: [
                Expanded(
                  child: Text(top,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w800, fontSize: 10, letterSpacing: 2, color: c.ink)),
                ),
                for (final t in tags) Padding(padding: const EdgeInsets.only(left: 6), child: t),
              ]),
            ),
            const SizedBox(height: 2),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 3),
                  child: Text(name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: cond.copyWith(fontSize: 22, letterSpacing: .44, color: c.ink)),
                ),
              ),
              Text(iso, style: cond.copyWith(fontSize: 30, color: c.ink)),
            ]),
          ]),
        ),
        // the band stands as far from the lid's edge as its corners are round
        Positioned(
          left: 0,
          right: 0,
          bottom: 14,
          height: 26,
          child: Container(
            color: c.band,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.centerLeft,
            child: Text(band.toUpperCase(),
                maxLines: 1,
                overflow: TextOverflow.clip,
                softWrap: false,
                style: cond.copyWith(fontSize: 13, letterSpacing: .65, color: c.bandInk)),
          ),
        ),
        const Positioned.fill(child: IgnorePointer(child: RepaintBoundary(child: CustomPaint(painter: _PaperGrain())))),
      ]),
    );
    if (chosen) {
      box = Container(
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(borderRadius: BorderRadius.circular(6), border: Border.all(color: C.accent, width: 2)),
        child: box,
      );
    }
    return Semantics(
      button: onTap != null,
      selected: chosen,
      label: semanticLabel,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(borderRadius: radius, onTap: onTap, onLongPress: onLongPress, child: box),
      ),
    );
  }
}

/// A chip on the lid: outlined in the lid's ink (the process), or filled with it (“in the camera”).
class BoxChip extends StatelessWidget {
  final String text;
  final String filmKey;
  final bool filled;
  const BoxChip(this.text, {super.key, required this.filmKey, this.filled = false});

  @override
  Widget build(BuildContext context) {
    final c = boxColorsIn(context, filmKey);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: filled ? 8 : 6),
      decoration: BoxDecoration(
        color: filled ? c.ink : null,
        borderRadius: BorderRadius.circular(999),
        border: filled ? null : Border.all(color: c.ink, width: 1.5),
      ),
      child: Text(text,
          style: filled
              ? TextStyle(fontFamily: F.sans, fontWeight: FontWeight.w800, fontSize: 11, height: 1.6, color: c.lid)
              : TextStyle(fontFamily: F.mono, fontWeight: FontWeight.w700, fontSize: 10, height: 1.5, color: c.ink)),
    );
  }
}

/// A fine paper grain over the lid: the same specks every time (a fixed seed), light and dark, faint.
class _PaperGrain extends CustomPainter {
  const _PaperGrain();

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.Random(7);
    final light = Paint()..color = const Color(0x14FFFFFF);
    final dark = Paint()..color = const Color(0x1A000000);
    final n = (size.width * size.height / 9).round();
    for (var i = 0; i < n; i++) {
      final p = Offset(r.nextDouble() * size.width, r.nextDouble() * size.height);
      canvas.drawRect(Rect.fromLTWH(p.dx, p.dy, 1, 1), r.nextBool() ? light : dark);
    }
  }

  @override
  bool shouldRepaint(_PaperGrain oldDelegate) => false;
}
