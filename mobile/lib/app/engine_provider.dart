// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The one place the app picks its darkroom engine: the shared core (lib/engine/native_engine.dart, ../core).
// Set [useNativeEngine] to false to run the UI on DevEngine (lib/ui/dev), whose "prints" are the JPEG inside
// each RAW; the widget tests use test/support/fake_engine.dart.
import '../engine/darkroom_data.dart';
import '../engine/engine.dart';
import '../engine/native_engine.dart';
import '../ui/dev/dev_engine.dart';

const useNativeEngine = true;

/// The engine, initialised with the darkroom's data (films.json and the tables, unpacked from assets).
Future<DarkroomEngine> createEngine() async {
  if (useNativeEngine) {
    final engine = NativeDarkroomEngine();
    await engine.init(await DarkroomData.ensure());
    return engine;
  }
  return DevEngine();
}
