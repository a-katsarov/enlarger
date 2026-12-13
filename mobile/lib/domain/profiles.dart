// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Own profiles (the owner's decisions of 12.12.2026): the stock films are never changed. A profile has a name,
// a base (a stock film: its grain from the scans, halation, softness, white balance), optionally an own LUT
// (.cube with its input encoding) in place of the base's colour table, its box's colours, and how it differs
// from the base: grain size and strength, halation, softness (as multiples of the base's), the white balance
// in kelvin or the base's, or no grain at all. ISO has no slider (the core measures each frame's noise); the
// box shows the base's. Developed, previewed and on the contact sheet through the core's profile keys
// (core/include/mfdev.h). Kept in profiles.json in the app's files, the .cube files beside it.
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'films.dart';

class FilmProfile {
  final String id;
  final String name;

  /// The stock film it is built on (a key of films.json).
  final String base;

  /// An own LUT (a local copy of the .cube), its input encoding, its size (points a side) and the memory
  /// developing with it takes (the core's mfdev_lut_check "bytes").
  final String? lut;
  final String lutInput;
  final int? lutSize;
  final int? lutBytes;

  /// The box's colours (ARGB): lid, ink on it, band, ink on the band.
  final int lid, ink, band, bandInk;

  /// Multiples of the base's: 1 is the base as it is.
  final double grainSize, grainAmount, halation, softness;

  /// The white balance in K; null: the base film's.
  final int? kelvin;
  final bool noGrain;

  const FilmProfile({
    required this.id,
    required this.name,
    required this.base,
    this.lut,
    this.lutInput = 'srgb',
    this.lutSize,
    this.lutBytes,
    this.lid = 0xFF2B2B2E,
    this.ink = 0xFFF2E2DC,
    this.band = 0xFFE0402F,
    this.bandInk = 0xFFFFFFFF,
    this.grainSize = 1,
    this.grainAmount = 1,
    this.halation = 1,
    this.softness = 1,
    this.kelvin,
    this.noGrain = false,
  });

  /// The key it goes by wherever a film's key does (a roll's film, the film choice).
  String get key => '$prefix$id';
  static const prefix = 'profile:';
  static bool isProfile(String key) => key.startsWith(prefix);

  /// The ranges of the core's profile keys (mfdev_profile_limits).
  static const sizeRange = (0.25, 4.0), amountRange = (0.0, 4.0), halationRange = (0.0, 4.0), softnessRange = (0.0, 4.0);
  static const kelvinRange = (2000, 12000);
  static const lutInputs = ['logc3', 'slog3', 'slog3sg3', 'cineon', 'rec709', 'srgb', 'linear'];

  /// The core's keys for this profile; [lutMaxSize]: the biggest 3D LUT the phone's memory takes now.
  Map<String, Object?> coreOptions({int? lutMaxSize}) => {
        if (grainSize != 1) 'grain_size': grainSize,
        if (grainAmount != 1) 'grain_amount': grainAmount,
        if (halation != 1) 'halation': halation,
        if (softness != 1) 'softness': softness,
        if (noGrain) 'no_grain': true,
        'kelvin': ?kelvin,
        if (lut != null) ...{'lut': lut, 'lut_input': lutInput, 'lut_max_size': ?lutMaxSize},
      };

  /// As a film for the screens: its name, the base's kind, process and speed (only a label on the box).
  Film asFilm(Film base) => Film(
        index: -1,
        key: key,
        brand: '',
        name: name,
        shortname: name,
        process: base.process,
        iso: base.iso,
        slide: base.slide,
        mono: base.mono,
        raw: base.raw,
      );

  FilmProfile copyWith({
    String? name,
    String? base,
    String? lut,
    bool clearLut = false,
    String? lutInput,
    int? lutSize,
    int? lutBytes,
    int? lid,
    int? ink,
    int? band,
    int? bandInk,
    double? grainSize,
    double? grainAmount,
    double? halation,
    double? softness,
    int? kelvin,
    bool clearKelvin = false,
    bool? noGrain,
  }) =>
      FilmProfile(
        id: id,
        name: name ?? this.name,
        base: base ?? this.base,
        lut: clearLut ? null : (lut ?? this.lut),
        lutInput: lutInput ?? this.lutInput,
        lutSize: clearLut ? null : (lutSize ?? this.lutSize),
        lutBytes: clearLut ? null : (lutBytes ?? this.lutBytes),
        lid: lid ?? this.lid,
        ink: ink ?? this.ink,
        band: band ?? this.band,
        bandInk: bandInk ?? this.bandInk,
        grainSize: grainSize ?? this.grainSize,
        grainAmount: grainAmount ?? this.grainAmount,
        halation: halation ?? this.halation,
        softness: softness ?? this.softness,
        kelvin: clearKelvin ? null : (kelvin ?? this.kelvin),
        noGrain: noGrain ?? this.noGrain,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'base': base,
        'lut': ?lut,
        'lutInput': lutInput,
        'lutSize': ?lutSize,
        'lutBytes': ?lutBytes,
        'colors': [lid, ink, band, bandInk],
        'grainSize': grainSize,
        'grainAmount': grainAmount,
        'halation': halation,
        'softness': softness,
        'kelvin': ?kelvin,
        'noGrain': noGrain,
      };

  static double _in(Object? v, (double, double) r, double def) => v is num ? v.toDouble().clamp(r.$1, r.$2) : def;

  /// Null for an entry without an id, a name or a base.
  static FilmProfile? fromJson(Map<String, dynamic> j) {
    final id = j['id'], name = j['name'], base = j['base'];
    if (id is! String || name is! String || base is! String || id.isEmpty || base.isEmpty) return null;
    final c = j['colors'] is List && (j['colors'] as List).length == 4 && (j['colors'] as List).every((x) => x is int)
        ? (j['colors'] as List).cast<int>()
        : null;
    final k = j['kelvin'];
    return FilmProfile(
      id: id,
      name: name,
      base: base,
      lut: j['lut'] is String ? j['lut'] as String : null,
      lutInput: lutInputs.contains(j['lutInput']) ? j['lutInput'] as String : 'srgb',
      lutSize: j['lutSize'] is int ? j['lutSize'] as int : null,
      lutBytes: j['lutBytes'] is int ? j['lutBytes'] as int : null,
      lid: c?[0] ?? 0xFF2B2B2E,
      ink: c?[1] ?? 0xFFF2E2DC,
      band: c?[2] ?? 0xFFE0402F,
      bandInk: c?[3] ?? 0xFFFFFFFF,
      grainSize: _in(j['grainSize'], sizeRange, 1),
      grainAmount: _in(j['grainAmount'], amountRange, 1),
      halation: _in(j['halation'], halationRange, 1),
      softness: _in(j['softness'], softnessRange, 1),
      kelvin: k is num ? k.round().clamp(kelvinRange.$1, kelvinRange.$2) : null,
      noGrain: j['noGrain'] == true,
    );
  }
}

/// How much of the phone's free memory an own LUT may take: above [warnShare] a warning, above [refuseShare]
/// it is refused (the owner's decision: on a phone large .cube files are taken with care).
const lutWarnShare = .35, lutRefuseShare = .7;

enum LutFit { fits, tight, tooBig }

/// Whether a LUT taking [bytes] fits [free] bytes of memory (null: unknown, taken as fitting).
LutFit lutFit(int bytes, int? free) {
  if (free == null || free <= 0) return LutFit.fits;
  if (bytes > free * lutRefuseShare) return LutFit.tooBig;
  if (bytes > free * lutWarnShare) return LutFit.tight;
  return LutFit.fits;
}

/// The biggest 3D LUT (points a side, 2..256) that [free] bytes take, by what a LUT of [size] took
/// ([bytes]: the table grows with size³); 256 when unknown.
int lutMaxSize(int? size, int? bytes, int? free) {
  if (size == null || bytes == null || bytes <= 0 || free == null || free <= 0) return 256;
  final perPoint = bytes / (size * size * size);
  final n = math.pow(free * lutRefuseShare / perPoint, 1 / 3).floor();
  return n.clamp(2, 256);
}

/// The profiles, kept in a JSON file; their .cube files in [luts].
class ProfileStore {
  final File file;
  final Directory luts;
  ProfileStore(this.file, this.luts);

  Future<List<FilmProfile>> load() async {
    try {
      final j = jsonDecode(await file.readAsString());
      if (j is List) return [for (final e in j) if (e is Map<String, dynamic>) ?FilmProfile.fromJson(e)];
    } catch (_) {
      // none yet, or unreadable
    }
    return const [];
  }

  Future<void> save(List<FilmProfile> profiles) async {
    await file.parent.create(recursive: true);
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(const JsonEncoder.withIndent('  ').convert([for (final p in profiles) p.toJson()]));
    await tmp.rename(file.path);
  }

  /// A copy of [cube] among the profiles' LUTs, named for profile [id].
  Future<String> keepLut(String id, String cube) async {
    await luts.create(recursive: true);
    final dst = File('${luts.path}/$id.cube');
    await File(cube).copy(dst.path);
    return dst.path;
  }

  Future<void> dropLut(String? path) async {
    if (path == null || !path.startsWith(luts.path)) return;
    try {
      await File(path).delete();
    } on FileSystemException {
      // gone already
    }
  }
}
