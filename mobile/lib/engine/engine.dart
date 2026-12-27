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
  final String? lut;         // an own LUT (.cube, a local file) in place of the film's colour table
  final String? lutInput;    // its input: logc3, slog3, slog3sg3, cineon, rec709, srgb, linear (mfdev_lut_inputs)
  /// More keys for the core's JSON: an own profile's (grain_size, grain_amount, halation, softness,
  /// no_grain, kelvin), film_wb for other makes' RAWs, filter (a key of filters.json: a colour filter before a
  /// black-and-white film), paper (a key of papers.json: another paper than the film's usual one), lut_max_size
  /// (core/include/mfdev.h).
  final Map<String, Object?> extra;
  const DevelopOptions({
    required this.filmKey, this.ev = 0, this.half = false, this.quality = 95,
    this.dust = false, this.border = false, this.date = false, this.demosaic = 'AHD',
    this.filmNote = '', this.frameName, this.when, this.lut, this.lutInput, this.extra = const {},
  });
}

class DevelopProgress {
  final double fraction;     // 0..1
  final String stage;        // short id of the step, e.g. 'raw', 'grain', 'jpeg'
  final String? outPath;     // set when done
  final String? error;       // set on failure
  const DevelopProgress(this.fraction, this.stage, {this.outPath, this.error});
}

/// A frame being read ahead for its preview ([DarkroomEngine.prefetchPreview]).
class PreviewPrefetch {
  PreviewPrefetch(this.done, this._cancel);

  /// A prefetch that does nothing (an engine or a core without it).
  PreviewPrefetch.none() : done = Future.value(false), _cancel = _nothing;

  /// true when the frame was read and kept; false when kept already, cancelled or failed.
  final Future<bool> done;
  final void Function() _cancel;

  /// Stops the read (the core stops once the RAW is unpacked).
  void cancel() => _cancel();

  static void _nothing() {}
}

/// The print a RAW gives (the core's mfdev_frame_size, from the RAW's tags): the frame as it is developed before the
/// border and the half size, an upright one upright ([w] x [h]), and the film border's width on each side.
class FrameSize {
  final int w, h, border;
  const FrameSize(this.w, this.h, this.border);

  @override
  bool operator ==(Object other) => other is FrameSize && other.w == w && other.h == h && other.border == border;

  @override
  int get hashCode => Object.hash(w, h, border);

  @override
  String toString() => 'FrameSize($w x $h, border $border)';
}

abstract class DarkroomEngine {
  /// dataDir holds films.json and tables/ (unpacked from the app's assets).
  Future<void> init(String dataDir);

  /// The JPEG the camera embedded in the RAW (gui_api.embedded_jpeg), or null.
  Future<Uint8List?> embeddedJpeg(String rawPath);

  /// A quick small print for the enlarger view (gui_api.preview): film look at reduced size. [options]: more
  /// keys for the core (an own profile's, lut, lut_input, lut_max_size, film_wb).
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}});

  /// The frame read small and kept for its [preview] with the same [filmKey], [longEdge] and [options] (the
  /// white balance comes from them), without developing it: its preview then takes only the developing.
  PreviewPrefetch prefetchPreview(String rawPath, String filmKey, {int longEdge = 1200, Map<String, Object?> options = const {}});

  /// The print [rawPath] gives, from its tags (mfdev_frame_size: the RAW is not unpacked, and one just read for its
  /// preview is not opened again); null when it cannot be told.
  Future<FrameSize?> frameSize(String rawPath);

  /// How a finished print on the paper of [filmKey]'s own table looks on every paper of its kind (mfdev_papers):
  /// paper's key -> [R, G, B], each 256 tones; {} for a slide, or with a core that knows no papers. [options]: an own
  /// profile's (its LUT).
  Future<Map<String, dynamic>> paperTones(String filmKey, {Map<String, Object?> options = const {}});

  /// Checks an own LUT (.cube) for [input]: {"ok": true, "size", "bytes", "kind", ...} or {"ok": false,
  /// "error": CODE, "line": N, "detail": the core's words}.
  Future<Map<String, dynamic>> lutCheck(String cubePath, String input);

  /// Full develop of one frame to outPath (JPEG with EXIF), same output as darkroom.develop.
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options);

  /// How many threads the core may use for a frame (the speed setting); 0: as many as there are cores.
  void setThreads(int threads);
}
