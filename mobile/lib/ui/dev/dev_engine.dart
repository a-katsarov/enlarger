// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// A stand-in DarkroomEngine until the native core (lib/engine/native_engine.dart) is wired: its "prints"
// are the JPEG each CR2 carries (or a small grey picture), made slowly enough to watch the darkroom.
// Nothing here is a real development; select the engine in lib/app/engine_provider.dart.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import '../../domain/cr2_header.dart';
import '../../engine/engine.dart';

class DevEngine implements DarkroomEngine {
  /// How long a "development" takes.
  final Duration frameTime;
  DevEngine({this.frameTime = const Duration(milliseconds: 2400)});

  @override
  Future<void> init(String dataDir) async {}

  @override
  Future<Uint8List?> embeddedJpeg(String rawPath) async {
    final f = File(rawPath);
    if (!await f.exists()) return null;
    final raf = await f.open();
    try {
      final head = await raf.read(Cr2Header.headBytes);
      final h = Cr2Header.parse(head);
      if (h == null || h.jpegLength <= 0) return null;
      await raf.setPosition(h.jpegOffset);
      final data = await raf.read(h.jpegLength);
      return Cr2Header.isJpeg(data) ? data : null;
    } finally {
      await raf.close();
    }
  }

  @override
  Future<Uint8List> preview(String rawPath, String filmKey, double ev, {int longEdge = 1200, Map<String, Object?> options = const {}}) async =>
      (await embeddedJpeg(rawPath)) ?? Uint8List.fromList(greyJpeg);

  @override
  PreviewPrefetch prefetchPreview(String rawPath, String filmKey, {int longEdge = 1200, Map<String, Object?> options = const {}}) =>
      PreviewPrefetch.none();

  @override
  Stream<DevelopProgress> develop(String rawPath, String outPath, DevelopOptions options) async* {
    const stages = ['raw', 'film', 'grain', 'jpeg'];
    final step = frameTime ~/ stages.length;
    for (var i = 0; i < stages.length; i++) {
      yield DevelopProgress(i / stages.length, stages[i]);
      await Future<void>.delayed(step);
    }
    final jpeg = await embeddedJpeg(rawPath);
    await File(outPath).writeAsBytes(jpeg ?? greyJpeg, flush: true);
    yield DevelopProgress(1, 'jpeg', outPath: outPath);
  }

  @override
  void setThreads(int threads) {}

  /// No core here: the print's size is not known.
  @override
  Future<FrameSize?> frameSize(String rawPath) async => null;

  /// No core here: no papers' tones.
  @override
  Future<Map<String, dynamic>> paperTones(String filmKey, {Map<String, Object?> options = const {}}) async => const {};

  @override
  Future<Map<String, dynamic>> lutCheck(String cubePath, String input) async => {'ok': true, 'size': 33, 'bytes': 0, 'kind': '3d'};
}

/// A 1 × 1 grey JPEG.
const greyJpeg = <int>[
  0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10, 0x4A, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01, 0x00, 0x00, //
  0xFF, 0xDB, 0x00, 0x43, 0x00, 0x08, 0x06, 0x06, 0x07, 0x06, 0x05, 0x08, 0x07, 0x07, 0x07, 0x09, 0x09, 0x08, 0x0A, 0x0C,
  0x14, 0x0D, 0x0C, 0x0B, 0x0B, 0x0C, 0x19, 0x12, 0x13, 0x0F, 0x14, 0x1D, 0x1A, 0x1F, 0x1E, 0x1D, 0x1A, 0x1C, 0x1C, 0x20,
  0x24, 0x2E, 0x27, 0x20, 0x22, 0x2C, 0x23, 0x1C, 0x1C, 0x28, 0x37, 0x29, 0x2C, 0x30, 0x31, 0x34, 0x34, 0x34, 0x1F, 0x27,
  0x39, 0x3D, 0x38, 0x32, 0x3C, 0x2E, 0x33, 0x34, 0x32, 0xFF, 0xC0, 0x00, 0x0B, 0x08, 0x00, 0x01, 0x00, 0x01, 0x01, 0x01,
  0x11, 0x00, 0xFF, 0xC4, 0x00, 0x14, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x09, 0xFF, 0xC4, 0x00, 0x14, 0x10, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
  0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xFF, 0xDA, 0x00, 0x08, 0x01, 0x01, 0x00, 0x00, 0x3F, 0x00, 0x2A, 0x9F,
  0xFF, 0xD9,
];
