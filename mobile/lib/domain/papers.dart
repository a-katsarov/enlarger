// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The photographic papers a film can be printed on: data/papers.json, the core's own (core/src/paper.h). A film's
// colour table is already the print on one paper, the reference of its kind (Multigrade IV RC for black and white,
// Portra Endura for a colour negative); another one is a step of the core after the table, asked for by its key
// (the option "paper"). The reference is never asked for: the print is then the very same as without papers.
// A slide has none: the film itself is the picture.
import 'dart:convert';
import 'dart:typed_data';

import 'films.dart';

/// For black-and-white film, or for a colour negative.
enum PaperKind { mono, colour }

/// How a paper's box looks. One package of our own for all of them, as the films have theirs: two lines of the name,
/// a mark (RC or FB, the base; RA-4, the process), and four colours (ARGB) that recall the maker's.
class PaperBoxLook {
  final String line1, line2, mark;
  final int ground, ink, band, bandInk;
  const PaperBoxLook(
      {this.line1 = '', this.line2 = '', this.mark = '', this.ground = 0xFFE9E2D6, this.ink = 0xFF1A1614, this.band = 0xFF1A1614, this.bandInk = 0xFFFFFFFF});

  static int _colour(Object? v, int def) {
    var s = '$v'.replaceFirst('#', '');
    if (s.length == 3) s = [for (final c in s.split('')) '$c$c'].join();
    final n = s.length == 6 ? int.tryParse(s, radix: 16) : null;
    return n == null ? def : 0xFF000000 | n;
  }

  factory PaperBoxLook.fromJson(Map<String, dynamic> j) {
    const d = PaperBoxLook();
    return PaperBoxLook(
      line1: '${j['line1'] ?? ''}',
      line2: '${j['line2'] ?? ''}',
      mark: '${j['mark'] ?? ''}',
      ground: _colour(j['ground'], d.ground),
      ink: _colour(j['ink'], d.ink),
      band: _colour(j['band'], d.band),
      bandInk: _colour(j['band_ink'], d.bandInk),
    );
  }
}

class Paper {
  final String key;
  final PaperKind kind;
  final String brand;
  final String name;

  /// The paper the films of its kind are printed on when none is chosen.
  final bool reference;

  /// How contrasty it is and how deep its black, 1..5.
  final int contrast, black;

  /// The colour of its greys (neutral, warm, cool, brown), of its white (white, warm, cream), its surface (gloss,
  /// gloss_fibre, lustre_fibre, supergloss): the UI puts them in words. '' when there is nothing to say.
  final String tone, white, surface;
  final PaperBoxLook box;

  const Paper({
    required this.key,
    required this.kind,
    required this.brand,
    required this.name,
    this.reference = false,
    this.contrast = 3,
    this.black = 3,
    this.tone = '',
    this.white = '',
    this.surface = '',
    this.box = const PaperBoxLook(),
  });

  /// "Kodak Ektalure"
  String get displayTitle => brand.isEmpty ? name : '${brand[0]}${brand.substring(1).toLowerCase()} $name';

  /// The papers [film] can be printed on; null for a slide.
  static PaperKind? kindFor(Film film) => film.slide ? null : (film.mono ? PaperKind.mono : PaperKind.colour);

  /// Null for an entry without a key or of an unknown kind.
  static Paper? fromJson(Map<String, dynamic> j) {
    final key = j['key'];
    final kind = switch (j['kind']) { 'bw' => PaperKind.mono, 'colour' => PaperKind.colour, _ => null };
    if (key is! String || key.isEmpty || kind == null) return null;
    int step(Object? v) => v is num ? v.round().clamp(1, 5) : 3;
    return Paper(
      key: key,
      kind: kind,
      brand: '${j['brand'] ?? ''}',
      name: '${j['name'] ?? key}',
      reference: j['reference'] == true,
      contrast: step(j['contrast']),
      black: step(j['black']),
      tone: '${j['tone'] ?? ''}',
      white: '${j['white'] ?? ''}',
      surface: '${j['surface'] ?? ''}',
      box: j['box'] is Map<String, dynamic> ? PaperBoxLook.fromJson(j['box'] as Map<String, dynamic>) : const PaperBoxLook(),
    );
  }
}

class PaperCatalog {
  final List<Paper> papers;
  const PaperCatalog(this.papers);

  /// No papers known: every film is printed on the paper of its own table, and nothing is offered.
  static const empty = PaperCatalog([]);

  factory PaperCatalog.parse(String papersJson) {
    final data = jsonDecode(papersJson) as Map<String, dynamic>;
    return PaperCatalog([
      for (final p in (data['papers'] as List? ?? const [])) if (p is Map<String, dynamic>) ?Paper.fromJson(p),
    ]);
  }

  Paper? operator [](String key) => papers.where((p) => p.key == key).firstOrNull;

  /// The papers of [film]'s kind, in the file's order (the reference first); none for a slide, for a film not known,
  /// or when the reference of its kind is missing.
  List<Paper> forFilm(Film? film) {
    final kind = film == null ? null : Paper.kindFor(film);
    final list = [for (final p in papers) if (kind != null && p.kind == kind) p];
    return list.any((p) => p.reference) ? list : const [];
  }

  /// The paper [film] is printed on when [chosen] is the key chosen for it (null: none chosen): it, when it is of
  /// the film's kind, else the reference; null when the film has no papers.
  Paper? of(Film? film, [String? chosen]) {
    final list = forFilm(film);
    return list.where((p) => p.key == chosen).firstOrNull ?? list.where((p) => p.reference).firstOrNull;
  }

  /// [chosen] as the core and the prints' folders are to have it: null for the reference, for a paper of the other
  /// kind, or for none.
  Paper? other(Film? film, String? chosen) {
    final p = chosen == null ? null : of(film, chosen);
    return p == null || p.reference ? null : p;
  }
}

/// How a finished print on the reference paper looks on another one, colour by colour: 256 tones each
/// (the core's mfdev_papers).
class PaperTones {
  final Uint8List r, g, b;
  const PaperTones(this.r, this.g, this.b);

  /// Null unless [v] is three rows of 256 numbers.
  static PaperTones? fromJson(Object? v) {
    if (v is! List || v.length != 3) return null;
    final rows = <Uint8List>[];
    for (final row in v) {
      if (row is! List || row.length != 256 || row.any((x) => x is! num)) return null;
      rows.add(Uint8List.fromList([for (final x in row) (x as num).round().clamp(0, 255)]));
    }
    return PaperTones(rows[0], rows[1], rows[2]);
  }

  /// The colour [rgb] (0xRRGGBB) of a print on the reference paper, on this one (ARGB).
  int colour(int rgb) => 0xFF000000 | r[(rgb >> 16) & 255] << 16 | g[(rgb >> 8) & 255] << 8 | b[rgb & 255];

  /// The pixels [rgba] of a print on the reference paper, on this one.
  Uint8List apply(Uint8List rgba) {
    final out = Uint8List(rgba.length);
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      out[i] = r[rgba[i]];
      out[i + 1] = g[rgba[i + 1]];
      out[i + 2] = b[rgba[i + 2]];
      out[i + 3] = rgba[i + 3];
    }
    return out;
  }
}
