// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Where Canon put the big JPEG in a CR2 (IFD0's StripOffsets / StripByteCounts) and the frame's orientation,
// read from the first bytes of the file without reading the RAW itself (gui_api.embedded_jpeg). A CR2 is a
// TIFF: 'II' or 'MM', 42, then the offset of IFD0.
import 'dart:typed_data';

class Cr2Header {
  final int jpegOffset;
  final int jpegLength;

  /// EXIF orientation: 1 upright, 3 upside down, 6 turn 90° clockwise to view, 8 turn 90° counter-clockwise.
  final int orientation;

  const Cr2Header(this.jpegOffset, this.jpegLength, this.orientation);

  /// How many bytes from the start are enough to parse (IFD0 is near the start of a CR2).
  static const headBytes = 64 * 1024;

  /// Parses the start of a CR2 (or another TIFF-based RAW); null if it is not one or has no JPEG in IFD0.
  static Cr2Header? parse(Uint8List head) {
    if (head.length < 16) return null;
    final bd = ByteData.sublistView(head);
    final Endian e;
    if (head[0] == 0x49 && head[1] == 0x49) {
      e = Endian.little;
    } else if (head[0] == 0x4D && head[1] == 0x4D) {
      e = Endian.big;
    } else {
      return null;
    }
    if (bd.getUint16(2, e) != 42) return null;
    final ifd = bd.getUint32(4, e);
    if (ifd + 2 > head.length) return null;
    final n = bd.getUint16(ifd, e);
    int? off, len;
    var orient = 1;
    for (var i = 0; i < n; i++) {
      final p = ifd + 2 + i * 12;
      if (p + 12 > head.length) break;
      final tag = bd.getUint16(p, e), type = bd.getUint16(p + 2, e), count = bd.getUint32(p + 4, e);
      int? first() {
        // the first value of the entry (Python's tuple[0]): SHORT or LONG, inline or at an offset
        final size = type == 3 ? 2 : (type == 4 ? 4 : 0);
        if (size == 0 || count == 0) return null;
        var at = p + 8;
        if (size * count > 4) {
          at = bd.getUint32(p + 8, e);
          if (at + size > head.length) return null;
        }
        return size == 2 ? bd.getUint16(at, e) : bd.getUint32(at, e);
      }

      switch (tag) {
        case 0x0111:
          off = first();
        case 0x0117:
          len = first();
        case 0x0112:
          orient = first() ?? 1;
      }
    }
    if (off == null || len == null || off == 0 || len == 0) return null;
    return Cr2Header(off, len, orient);
  }

  /// A JPEG starts with FF D8.
  static bool isJpeg(Uint8List b) => b.length > 2 && b[0] == 0xFF && b[1] == 0xD8;

  /// The shutter speed and ISO from the EXIF IFD (IFD0's 0x8769), which Canon puts within the first KB;
  /// null if [head] is not a TIFF or has neither.
  static ShotInfo? shot(Uint8List head) {
    if (head.length < 16) return null;
    final bd = ByteData.sublistView(head);
    final Endian e;
    if (head[0] == 0x49 && head[1] == 0x49) {
      e = Endian.little;
    } else if (head[0] == 0x4D && head[1] == 0x4D) {
      e = Endian.big;
    } else {
      return null;
    }
    if (bd.getUint16(2, e) != 42) return null;

    // tag -> (type, count, the entry's value field position)
    Map<int, (int, int, int)> entries(int ifd) {
      final out = <int, (int, int, int)>{};
      if (ifd <= 0 || ifd + 2 > head.length) return out;
      final n = bd.getUint16(ifd, e);
      for (var i = 0; i < n; i++) {
        final p = ifd + 2 + i * 12;
        if (p + 12 > head.length) break;
        out[bd.getUint16(p, e)] = (bd.getUint16(p + 2, e), bd.getUint32(p + 4, e), p + 8);
      }
      return out;
    }

    int? integer((int, int, int)? x) {
      if (x == null || x.$2 == 0) return null;
      final (type, count, at) = x;
      final size = type == 3 ? 2 : (type == 4 ? 4 : 0);
      if (size == 0) return null;
      final pos = size * count > 4 ? bd.getUint32(at, e) : at;
      if (pos + size > head.length) return null;
      return size == 2 ? bd.getUint16(pos, e) : bd.getUint32(pos, e);
    }

    final exif = integer(entries(bd.getUint32(4, e))[0x8769]);
    if (exif == null) return null;
    final x = entries(exif);
    int? num, den;
    final t = x[0x829A];
    if (t != null && t.$1 == 5 && t.$2 >= 1) {
      // RATIONAL: always at an offset
      final pos = bd.getUint32(t.$3, e);
      if (pos + 8 <= head.length) {
        num = bd.getUint32(pos, e);
        den = bd.getUint32(pos + 4, e);
        if (num == 0 || den == 0) num = den = null;
      }
    }
    var iso = integer(x[0x8827]);
    if (iso == 0) iso = null;
    if (num == null && iso == null) return null;
    return ShotInfo(exposure: num == null ? null : (num, den!), iso: iso);
  }
}

/// How a frame was taken, beyond the roll's log (which has the f-stop and the time): its shutter speed and ISO.
class ShotInfo {
  /// Exposure time in seconds as a fraction (EXIF ExposureTime): (1, 60).
  final (int, int)? exposure;
  final int? iso;
  const ShotInfo({this.exposure, this.iso});

  /// As the camera shows it: 1/60, 1/4000; 0.3", 0.5", 1.3", 2", 30" from a third of a second up.
  String? get shutter {
    final x = exposure;
    if (x == null) return null;
    final t = x.$1 / x.$2;
    if (t < .3) return x.$1 == 1 ? '1/${x.$2}' : '1/${(1 / t).round()}';
    final r = (t * 10).round() / 10;
    return r == r.roundToDouble() ? '${r.round()}"' : '${r.toStringAsFixed(1)}"';
  }

  /// 'ISO 800'
  String? get isoLabel => iso == null ? null : 'ISO $iso';

  Map<String, dynamic> toJson() => {if (exposure != null) 't': [exposure!.$1, exposure!.$2], if (iso != null) 'iso': iso};

  static ShotInfo? fromJson(Object? j) {
    if (j is! Map) return null;
    final t = j['t'];
    final iso = j['iso'];
    final exp = t is List && t.length == 2 && t[0] is int && t[1] is int && t[1] != 0 ? (t[0] as int, t[1] as int) : null;
    if (exp == null && iso is! int) return null;
    return ShotInfo(exposure: exp, iso: iso is int ? iso : null);
  }
}
