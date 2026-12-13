// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// The print's format and size under the frame on the enlarger: „КАДЪР 12 · 3:2 · 5184 × 3456“, as the desktop's
// caption under the easel (desktop/gui/print_format.js has the same rule). The format is the frame's own (without
// the film border); the size is the whole file's as it will come out: the frame as the core develops it
// (mfdev_frame_size), with the film border and at half size as the paper is set. A print without its RAW: its
// JPEG's own.
import 'package:flutter/foundation.dart';

import '../engine/engine.dart' show FrameSize;
import 'models.dart';

export '../engine/engine.dart' show FrameSize;

/// The print as it will come out: with the border it is 2 x border wider and taller, at half size each side is
/// halved, rounded up (as the core's develop bins 2 x 2).
(int, int) printSize(FrameSize f, {bool half = false, bool border = false}) {
  var w = f.w, h = f.h;
  if (border && f.border > 0) {
    w += 2 * f.border;
    h += 2 * f.border;
  }
  if (half) {
    w = (w + 1) ~/ 2;
    h = (h + 1) ~/ 2;
  }
  return (w, h);
}

/// The common formats a print's long side to its short one is named by when it is close to one of them.
const printRatios = [(1, 1), (5, 4), (7, 6), (4, 3), (3, 2), (16, 9), (65, 24)];

/// A reduced ratio whose long side is at most this is shown as it is (3:2, 16:9, 7:5).
const ratioSmall = 16;

/// A common ratio this close (relative) stands for the print's.
const ratioNear = 0.01;

/// The print's long side to its short one: the reduced ratio when it is small, else a common one within 1 %
/// (65:24 for a panorama), else the decimal with [decimal] as its sign: 1.48:1.
String printRatio(int w, int h, {String decimal = '.'}) {
  final long = w > h ? w : h, short = w > h ? h : w;
  if (short <= 0) return '';
  final g = long.gcd(short);
  if (long ~/ g <= ratioSmall) return '${long ~/ g}:${short ~/ g}';
  final r = long / short;
  (int, int)? best;
  var bestD = double.infinity;
  for (final (a, b) in printRatios) {
    final d = (r - a / b).abs() / (a / b);
    if (d <= ratioNear && d < bestD) {
      best = (a, b);
      bestD = d;
    }
  }
  if (best != null) return '${best.$1}:${best.$2}';
  return '${r.toStringAsFixed(2).replaceAll('.', decimal)}:1';
}

/// A JPEG's width and height from its first bytes (its SOF segment, after the EXIF); null if they are not there.
(int, int)? jpegPixelSize(Uint8List head) {
  if (head.length < 4 || head[0] != 0xFF || head[1] != 0xD8) return null;
  var p = 2;
  while (p + 4 <= head.length) {
    if (head[p] != 0xFF) return null;
    final marker = head[p + 1];
    if (marker == 0xFF) {
      p++; // fill byte
      continue;
    }
    if (marker == 0xD8 || (marker >= 0xD0 && marker <= 0xD7) || marker == 0x01) {
      p += 2; // markers without a length
      continue;
    }
    if (marker == 0xDA || marker == 0xD9) return null;
    final len = (head[p + 2] << 8) | head[p + 3];
    // SOF0..SOF15, not DHT (C4), JPG (C8) or DAC (CC): precision, height, width
    final sof = marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
    if (sof) {
      if (p + 9 > head.length) return null;
      final h = (head[p + 5] << 8) | head[p + 6], w = (head[p + 7] << 8) | head[p + 8];
      return w > 0 && h > 0 ? (w, h) : null;
    }
    p += 2 + len;
  }
  return null;
}

/// The print sizes learnt so far (EnlargerController.learnPrintSize), for the caption under the frame on the
/// enlarger: a RAW's frame by the path read ([Frame.read]), a print without its RAW by its JPEG. Only the caption
/// listens.
class PrintSizes extends ChangeNotifier {
  final Map<String, FrameSize> _frames = {};
  final Map<String, (int, int)> _prints = {};
  final Set<String> _asking = {};

  static String _key(Frame f) => f.usable ? 'raw:${f.read.path}' : 'jpg:${f.jpgPath}';

  /// The RAW's frame, once the core told it.
  FrameSize? frame(Frame f) => _frames[f.read.path];

  /// [f]'s print as it will come out with the paper's [half] size and [border]; a print without its RAW, its JPEG's
  /// own; null until it is known.
  (int, int)? sizeOf(Frame f, {bool half = false, bool border = false}) {
    if (!f.usable) return f.developed ? _prints[f.jpgPath] : null;
    final s = _frames[f.read.path];
    return s == null ? null : printSize(s, half: half, border: border);
  }

  /// The caption's format and size for [f]: the format the frame's own (the picture, without the film border), the
  /// size the whole file's as it will come out ([sizeOf]); a print without its RAW, its JPEG's. null until known.
  ({String format, String size})? labelOf(Frame f, {bool half = false, bool border = false, String decimal = '.'}) {
    final size = sizeOf(f, half: half, border: border);
    if (size == null) return null;
    final (w, h) = f.usable ? (_frames[f.read.path]!.w, _frames[f.read.path]!.h) : size;
    return (format: printRatio(w, h, decimal: decimal), size: '${size.$1} × ${size.$2}');
  }

  /// true when [f]'s size is to be learnt now: not known, and not being learnt already.
  bool ask(Frame f) {
    final k = _key(f);
    if (_asking.contains(k)) return false;
    if (f.usable ? _frames.containsKey(f.read.path) : _prints.containsKey(f.jpgPath)) return false;
    _asking.add(k);
    return true;
  }

  /// [f]'s size is no longer being learnt (known now, or not to be told now).
  void asked(Frame f) => _asking.remove(_key(f));

  void setFrame(Frame f, FrameSize s) {
    if (_frames[f.read.path] == s) return;
    _frames[f.read.path] = s;
    notifyListeners();
  }

  void setPrint(String jpgPath, (int, int)? s) {
    if (s == null || _prints[jpgPath] == s) return;
    _prints[jpgPath] = s;
    notifyListeners();
  }
}
