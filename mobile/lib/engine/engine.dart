// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Contract between the app (domain/UI) and the developing core.
// The core is C++ (LibRaw + the darkroom, shared with the desktop app) behind dart:ffi: see ../core and native_engine.dart.
// Paths are local files: the storage layer copies a RAW from the card (SAF) to a local file first.
import 'dart:typed_data';

class DevelopOptions {
  final String filmKey;      // key in films.json (the roll's film, or another one)
  final double ev;           // brighter/darker than the scanner judges, in stops (develop.py --ev)
  final bool half;           // half size each way (develop.py --half)
  final int quality;         // JPEG quality (develop.py --quality, default 95)
  final bool dust;           // --dust
  final bool border;         // --border
  final bool date;           // --date (stamp from the RAW's capture time)
  final String demosaic;     // AHD, DHT, AAHD, VNG, PPG, LINEAR (default AHD)
  final String filmNote;     // text for the EXIF description, as develop.py writes it
  // Added for the native core (optional, backward compatible):
  final String? frameName;   // the RAW's own file name (IMG_8893.CR2) when rawPath is a staged copy
                             // under another name: the grain's seed is darkroom.frame_seed(name, size)
  final String? when;        // the date to stamp with [date] ("YYYY-MM-DD HH:MM:SS", the roll log's
                             // time as develop.py uses it); null = the RAW's DateTimeOriginal
  const DevelopOptions({
    required this.filmKey, this.ev = 0, this.half = false, this.quality = 95,
    this.dust = false, this.border = false, this.date = false, this.demosaic = 'AHD',
    this.filmNote = '', this.frameName, this.when,
  });
}

class DevelopProgress {
  final double fraction;     // 0..1
  final String stage;        // short id of the step, e.g. 'raw', 'grain', 'jpeg'
  final String? outPath;     // set when done
  final String? error;       // set on failure
  const DevelopProgress(this.fraction, this.stage, {this.outPath, this.error});
}

abstract class DarkroomEngine {
  /// dataDir holds films.json and tables/ (unpacked from the app's assets).
  Future<void> init(String dataDir);

  /// The JPEG the camera embedded in the RAW (gui_api.embedded_jpeg), or null.
  Future<Uint8List?> embeddedJpeg(String rawPath);

  /// A quick small print for the enlarger view (gui_api.preview): film look at reduced size.
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200});

  /// Full develop of one frame to outPath (JPEG with EXIF), same output as darkroom.develop.
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options);
}
