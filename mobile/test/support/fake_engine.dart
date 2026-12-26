// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A DarkroomEngine for tests: "develops" by writing a small file naming the RAW and the options, and
// remembers every call.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:mfilm_enlarger/engine/engine.dart';

class FakeEngine implements DarkroomEngine {
  final List<(String raw, String out, DevelopOptions opts)> developed = [];
  final List<String> embedded = [];
  final List<(String raw, String film, double ev, int longEdge)> previews = [];

  /// Frames (by name, e.g. 'IMG_0001') that fail.
  final Set<String> failing = {};

  /// Each develop waits this long (for cancelling tests).
  Duration delay = Duration.zero;

  /// Called when a develop starts (tests can stop the run there).
  void Function(String raw)? onDevelop;

  @override
  Future<void> init(String dataDir) async {}

  @override
  Future<Uint8List?> embeddedJpeg(String rawPath) async {
    embedded.add(rawPath);
    return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...rawPath.codeUnits.take(8), 0xFF, 0xD9]);
  }

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}}) async {
    previews.add((rawPath, filmKey, ev, longEdge));
    previewOptions.add(options);
    return Uint8List.fromList([0xFF, 0xD8, ...'$filmKey $ev'.codeUnits, 0xFF, 0xD9]);
  }

  /// Each prefetch asked for: the RAW, the film, the long edge, and whether it was cancelled (so far).
  final List<({String raw, String film, int longEdge, Map<String, Object?> options, bool Function() cancelled})>
      prefetches = [];

  /// Prefetches end only when cancelled or completed by the test ([finishPrefetches]).
  final List<Completer<bool>> _prefetching = [];

  @override
  PreviewPrefetch prefetchPreview(String rawPath, String filmKey, {int longEdge = 1200, Map<String, Object?> options = const {}}) {
    final c = Completer<bool>();
    var cancelled = false;
    _prefetching.add(c);
    prefetches.add((raw: rawPath, film: filmKey, longEdge: longEdge, options: options, cancelled: () => cancelled));
    return PreviewPrefetch(c.future, () {
      cancelled = true;
      if (!c.isCompleted) c.complete(false);
    });
  }

  /// The prefetches still reading end, as read.
  void finishPrefetches() {
    for (final c in _prefetching) {
      if (!c.isCompleted) c.complete(true);
    }
  }

  @override
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options) async* {
    developed.add((rawPath, outPath, options));
    onDevelop?.call(rawPath);
    if (!await File(rawPath).exists()) {
      yield DevelopProgress(1, 'raw', error: 'no RAW at $rawPath');
      return;
    }
    yield const DevelopProgress(0.1, 'raw');
    if (delay > Duration.zero) await Future<void>.delayed(delay);
    yield const DevelopProgress(0.6, 'grain');
    if (failing.any((n) => outPath.split('/').last.contains(n))) {
      yield const DevelopProgress(1, 'jpeg', error: 'LibRaw: corrupt data');
      return;
    }
    await File(outPath).writeAsString('JPEG of $rawPath as ${options.filmKey} ev ${options.ev} q ${options.quality} '
        'half ${options.half} note ${options.filmNote}');
    yield DevelopProgress(1, 'jpeg', outPath: outPath);
  }

  /// Each preview's extra options (an own profile's, film_wb).
  final List<Map<String, Object?>> previewOptions = [];

  /// What lutCheck answers (tests set it).
  Map<String, dynamic> lutInfo = {'ok': true, 'kind': '3d', 'size': 33, 'bytes': 1000000};

  /// What paperTones answers for a film (tests set it), and each film asked for with its options.
  Map<String, dynamic> Function(String filmKey) tonesOf = (_) => const {};
  final List<(String film, Map<String, Object?> options)> tonesAsked = [];

  @override
  Future<Map<String, dynamic>> paperTones(String filmKey, {Map<String, Object?> options = const {}}) async {
    tonesAsked.add((filmKey, options));
    return tonesOf(filmKey);
  }

  @override
  Future<Map<String, dynamic>> lutCheck(String cubePath, String input) async => lutInfo;

  /// What frameSize answers for a RAW (tests set it; by default the size is not known). Each RAW asked for is in
  /// [sizesAsked].
  FrameSize? Function(String rawPath) sizeOf = (_) => null;
  final List<String> sizesAsked = [];

  @override
  Future<FrameSize?> frameSize(String rawPath) async {
    sizesAsked.add(rawPath);
    return sizeOf(rawPath);
  }

  /// The threads asked for last (the speed setting).
  int? threads;

  @override
  void setThreads(int threads) => this.threads = threads;
}
