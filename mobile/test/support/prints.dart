// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 Anton Katsarov <anton@katsarov.org>
//
// Prints for the tests, as the core writes them: a JPEG (no picture) whose EXIF names the film ([desc], the
// description) and when its frame was shot ([when], "YYYY:MM:DD HH:MM:SS").
import 'dart:convert';
import 'dart:typed_data';

Uint8List printJpeg({String desc = '', String when = ''}) {
  final d = [...utf8.encode(desc), 0], w = [...ascii.encode(when), 0];
  final b = BytesBuilder();
  void u16(int v) => b.add([v & 0xFF, v >> 8]);
  void u32(int v) => b.add([v & 0xFF, (v >> 8) & 0xFF, (v >> 16) & 0xFF, v >> 24]);
  void entry(int tag, int type, int count, int value) {
    u16(tag);
    u16(type);
    u32(count);
    u32(value);
  }

  // a text of 4 bytes or less would sit in its entry: the tests' are longer
  final n = (desc.isEmpty ? 0 : 1) + (when.isEmpty ? 0 : 1);
  final after = 8 + 2 + 12 * n + 4;
  b.add('II'.codeUnits);
  u16(42);
  u32(8);
  u16(n);
  if (desc.isNotEmpty) entry(0x010E, 2, d.length, after);
  final sub = after + (desc.isEmpty ? 0 : d.length);
  if (when.isNotEmpty) entry(0x8769, 4, 1, sub);
  u32(0);
  if (desc.isNotEmpty) b.add(d);
  if (when.isNotEmpty) {
    // the Exif IFD: DateTimeOriginal
    u16(1);
    entry(0x9003, 2, w.length, sub + 2 + 12 + 4);
    u32(0);
    b.add(w);
  }
  final app1 = [...'Exif'.codeUnits, 0, 0, ...b.toBytes()];
  return Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE1, (app1.length + 2) >> 8, (app1.length + 2) & 0xFF, ...app1, 0xFF, 0xD9]);
}
