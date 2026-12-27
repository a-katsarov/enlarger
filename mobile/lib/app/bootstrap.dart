// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Starting the app: the films the darkroom knows (assets/data/films.json, and TABLES.txt for where each
// colour table comes from), the engine, and the controller wired for Android.
import 'package:flutter/services.dart';

import '../domain/enlarger_controller.dart';
import '../domain/films.dart';
import '../domain/filters.dart';
import '../ui/platform/system.dart';
import 'engine_provider.dart';

Future<FilmCatalog> loadFilms({AssetBundle? bundle}) async {
  final b = bundle ?? rootBundle;
  try {
    final films = await b.loadString('assets/data/films.json');
    String? tables;
    try {
      tables = await b.loadString('assets/data/tables/TABLES.txt');
    } catch (_) {
      tables = null;
    }
    String? papers;
    try {
      papers = await b.loadString('assets/data/papers.json');
    } catch (_) {
      papers = null;
    }
    String? filters;
    try {
      filters = await b.loadString('assets/data/filters.json');
      FilterCatalog.parse(filters);
    } catch (_) {
      // not there, or damaged: the films without filters
      filters = null;
    }
    return FilmCatalog.parse(films, tablesTxt: tables, papersJson: papers, filtersJson: filters);
  } catch (_) {
    // no data bundled: every roll's film shows as unknown
    return FilmCatalog.empty;
  }
}

Future<EnlargerController> createController() async {
  final films = await loadFilms();
  final engine = await createEngine();
  final c = await EnlargerController.android(engine: engine, films: films);
  // an own LUT is weighed against the memory free (ActivityManager.MemoryInfo)
  c.freeMemory = SystemBridge.availableMemory;
  await c.start();
  return c;
}
