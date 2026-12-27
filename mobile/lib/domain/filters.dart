// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The colour filters a black-and-white film can be shot through: data/filters.json, the core's own. A filter goes before
// the film, as on the lens: a step of the core of its own, asked for by its key (the option "filter"), before the film and
// long before the paper. None is never asked for: the print is then the very same as without filters. A colour film and
// a slide have none, nor has a black-and-white film whose sensitivity to colours the file does not have: the same as the
// core's own list (mfdev_filters, core/src/filter.h).
import 'dart:convert';

import 'films.dart';

class ColourFilter {
  /// Its Wratten number ('25'), or 'collodion': no filter, but the plate of the wet collodion process.
  final String key;

  /// Its colour in English ('red'), as the core puts it in the EXIF; the UI has its own words by the [key].
  final String name;

  /// How many times less light the real one lets through in daylight; 1 when there is nothing to say.
  final double factor;
  const ColourFilter({required this.key, this.name = '', this.factor = 1});

  static final _digits = RegExp(r'^\d+$');

  /// The number on it; '' for the collodion.
  String get number => _digits.hasMatch(key) ? key : '';

  /// Null for an entry without a key.
  static ColourFilter? fromJson(Map<String, dynamic> j) {
    final key = j['key'], factor = j['factor'];
    if (key is! String || key.isEmpty) return null;
    return ColourFilter(key: key, name: '${j['name'] ?? ''}', factor: factor is num && factor > 0 ? factor.toDouble() : 1);
  }
}

class FilterCatalog {
  final List<ColourFilter> filters;

  /// The films they are worked out for (keys of films.json).
  final Set<String> films;
  const FilterCatalog(this.filters, this.films);

  /// No filters known: none is offered.
  static const empty = FilterCatalog([], {});

  factory FilterCatalog.parse(String filtersJson) {
    final data = jsonDecode(filtersJson) as Map<String, dynamic>;
    final groups = data['groups'] as List? ?? const [];
    return FilterCatalog([
      for (final f in (data['filters'] as List? ?? const [])) if (f is Map<String, dynamic>) ?ColourFilter.fromJson(f),
    ], {
      for (final e in (data['films'] as Map<String, dynamic>? ?? const {}).entries) if (groups.contains(e.value)) e.key,
    });
  }

  /// The filters [film] can be shot through, in the file's order; an own profile has those of its base.
  List<ColourFilter> forFilm(Film? film) =>
      film != null && film.mono && !film.slide && films.contains(film.raw['key'] ?? film.key) ? filters : const [];

  /// The filter [chosen] (its key) for [film]; null for none, for one not known, or for a film that has none.
  ColourFilter? of(Film? film, String? chosen) => forFilm(film).where((f) => f.key == chosen).firstOrNull;
}
