// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The film stocks the darkroom knows: data/films.json (and data/tables/TABLES.txt for where each colour
// table comes from), as gui_api.scan hands them to the window.
import 'dart:convert';

import 'filters.dart';
import 'look.dart';
import 'papers.dart';
import 'print_exif.dart';

/// B&W, a slide cross-processed (X-PRO), a slide, or a colour negative.
enum FilmKind { mono, cross, slide, negative }

class Film {
  final int index;
  final String key;
  final String brand;
  final String name;
  final String shortname;
  final String process;
  final int iso;
  final bool slide;
  final bool mono;

  /// Where the colour table comes from (lut, spektrafilm, look), from TABLES.txt; '' if unknown.
  final String table;

  /// The whole films.json entry (grain, halation, … for anyone who needs more).
  final Map<String, dynamic> raw;

  const Film({
    required this.index,
    required this.key,
    required this.brand,
    required this.name,
    this.shortname = '',
    this.process = '',
    this.iso = 0,
    this.slide = false,
    this.mono = false,
    this.table = '',
    this.raw = const {},
  });

  /// A film of the stock list, looking like the one it names; an own profile has no maker.
  bool get stock => brand.isNotEmpty;

  /// "KODAK Portra 400" (darkroom.Film.title)
  String get title => stock ? '$brand $name' : name;

  /// What goes into the JPEG's EXIF description: "Enlarger, like KODAK Portra 400", as the core writes it too; an own
  /// profile's name (the desktop writes the name of its base film).
  String get exifTitle => stock ? 'Enlarger, like $title' : name;

  /// "Kodak Portra 400": the title the window shows (app.js filmTitle).
  String get displayTitle =>
      brand.isEmpty ? name : '${brand[0]}${brand.substring(1).toLowerCase()} $name';

  /// The kind of film, as the window shows it (app.js kind); the UI names it.
  FilmKind get kind {
    if (mono) return FilmKind.mono;
    if (slide) return process == 'X-PRO' ? FilmKind.cross : FilmKind.slide;
    return FilmKind.negative;
  }

  factory Film.fromJson(Map<String, dynamic> j, {String table = ''}) {
    bool flag(Object? v) => v == true || (v is num && v != 0);
    return Film(
      index: (j['index'] as num?)?.toInt() ?? 0,
      key: '${j['key'] ?? ''}',
      brand: '${j['brand'] ?? ''}',
      name: '${j['name'] ?? ''}',
      shortname: '${j['shortname'] ?? ''}',
      process: '${j['process'] ?? ''}',
      iso: (j['iso'] as num?)?.toInt() ?? 0,
      slide: flag(j['slide']),
      mono: flag(j['mono']),
      table: table,
      raw: j,
    );
  }
}

class FilmCatalog {
  final String mfilmVersion;
  final List<Film> films;
  final Map<String, Film> byKey;

  /// The papers they can be printed on (papers.json).
  final PaperCatalog papers;

  /// The colour filters they can be shot through (filters.json).
  final FilterCatalog filters;

  FilmCatalog(this.mfilmVersion, this.films, {this.papers = PaperCatalog.empty, this.filters = FilterCatalog.empty}) : byKey = {for (final f in films) f.key: f};

  /// Own profiles as films (key 'profile:…'), beside the stock films; [films] stays the stock list.
  final Map<String, Film> own = {};

  /// An empty catalog: every roll's film is then unknown.
  static final empty = FilmCatalog('?', const []);

  Film? operator [](String key) => byKey[key] ?? own[key];

  /// The stock film a print's EXIF description ([title]) names, or null (develop.film_by_title): "Enlarger, like ILFORD
  /// HP5 Plus", through a filter and on another paper than the usual one "… through a red filter on a paper like KODAK
  /// Ektalure"; prints made before 0.4.0 say only "ILFORD HP5 Plus".
  Film? byTitle(String title) {
    String norm(String s) => s.trim().split(RegExp(r'\s+')).join(' ').toLowerCase();
    var t = norm(title);
    if (t.startsWith(_like)) {
      t = filmPartOf(t.substring(_like.length));
    } else {
      for (final p in papers.papers) {
        final on = norm(' on ${p.brand} ${p.name}');
        if (t.endsWith(' $on')) t = t.substring(0, t.length - on.length - 1);
      }
    }
    return t.isEmpty ? null : films.where((f) => norm(f.title) == t).firstOrNull;
  }

  static const _like = 'enlarger, like ';

  bool knows(String key) => byKey.containsKey(key) || own.containsKey(key);

  /// What frame [name] of a roll developed as [film] is shot through and printed on, by the [look] chosen for it; null:
  /// no filter, the usual paper. Without a name: the roll's own choice. What is for the other kind of film (a filter on a
  /// colour film, a colour paper on a black-and-white one) is not used, as in the desktop window (app.js lookFor).
  ({ColourFilter? filter, Paper? paper}) chosen(Film? film, RollLook look, [String? name]) {
    String key(LookPart part) => (name == null ? null : look.ownOf(name, part)) ?? look.roll[part];
    return (filter: filters.of(film, key(LookPart.filter)), paper: papers.other(film, key(LookPart.paper)));
  }

  /// From films.json's text, and those of TABLES.txt (gui_api.tables_source), papers.json and filters.json if there are
  /// such.
  factory FilmCatalog.parse(String filmsJson, {String? tablesTxt, String? papersJson, String? filtersJson}) {
    final src = <String, String>{};
    if (tablesTxt != null) {
      for (final line in const LineSplitter().convert(tablesTxt)) {
        if (line.startsWith('#') || line.trim().isEmpty) continue;
        final t = line.trim().split(RegExp(r'\s+'));
        if (t.length >= 3) src[t[1]] = t[2];
      }
    }
    final data = jsonDecode(filmsJson) as Map<String, dynamic>;
    final films = [
      for (final f in (data['films'] as List? ?? const []))
        Film.fromJson(f as Map<String, dynamic>, table: src['${(f)['key']}'] ?? ''),
    ];
    return FilmCatalog('${data['mfilm_version'] ?? '?'}', films,
        papers: papersJson == null ? PaperCatalog.empty : PaperCatalog.parse(papersJson),
        filters: filtersJson == null ? FilterCatalog.empty : FilterCatalog.parse(filtersJson));
  }
}
